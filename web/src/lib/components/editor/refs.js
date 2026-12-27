// The reference chip node (@ person, # record) and the two suggestion triggers that insert it.
// Stored as <span data-ref-type data-ref-id></span>: the title is never stored, it is resolved per viewer.
import { Extension, Node, mergeAttributes } from '@tiptap/core'
import { PluginKey } from '@tiptap/pm/state'
import Suggestion from '@tiptap/suggestion'
import { mount, unmount } from 'svelte'
import { call } from '../../api.js'
import RefChip from '../RefChip.svelte'

export const RefNode = Node.create({
    name: 'mdtRef',
    group: 'inline',
    inline: true,
    atom: true,
    selectable: true,

    addAttributes() {
        return {
            type: { default: null, parseHTML: (el) => el.getAttribute('data-ref-type'), renderHTML: (a) => ({ 'data-ref-type': a.type }) },
            id: { default: null, parseHTML: (el) => el.getAttribute('data-ref-id'), renderHTML: (a) => ({ 'data-ref-id': a.id }) },
        }
    },

    parseHTML: () => [{ tag: 'span[data-ref-type]' }],

    renderHTML({ HTMLAttributes }) {
        return ['span', mergeAttributes(HTMLAttributes)]
    },

    renderText: ({ node }) => `${node.attrs.type === 'person' || node.attrs.type === 'officer' ? '@' : '#'}${node.attrs.id}`,

    addNodeView() {
        return ({ node }) => {
            const dom = document.createElement('span')
            dom.contentEditable = 'false'
            const chip = mount(RefChip, { target: dom, props: { type: node.attrs.type, id: node.attrs.id } })
            return { dom, destroy: () => unmount(chip) }
        }
    },
})

/**
 * The @ and # triggers. `state` is a reactive object the Editor renders the popup from:
 * { open, items, index, rect, prefix, loading, pick(item) }.
 */
export function refSuggestions(state) {
    const trigger = (char) => ({
        char,
        pluginKey: new PluginKey(`mdtRef${char === '@' ? 'At' : 'Hash'}`),
        allowSpaces: true,
        debounce: 150,
        items: async ({ query }) => {
            const q = query.trim()
            if (!q) return []
            return (await call('refs.search', { query: q.slice(0, 64), prefix: char, limit: 10 }).catch(() => [])) ?? []
        },
        command: ({ editor, range, props }) => {
            editor
                .chain()
                .focus()
                .insertContentAt(range, [
                    { type: 'mdtRef', attrs: { type: props.type, id: String(props.id) } },
                    { type: 'text', text: ' ' },
                ])
                .run()
        },
        render: () => {
            const sync = (props) => {
                state.open = true
                state.prefix = char
                state.items = props.items
                state.loading = props.loading
                state.rect = props.clientRect?.() ?? null
                state.pick = (item) => props.command(item)
                if (state.index >= props.items.length) state.index = 0
            }
            return {
                onStart: (props) => {
                    state.index = 0
                    sync(props)
                },
                onUpdate: sync,
                onExit: () => {
                    state.open = false
                    state.items = []
                },
                onKeyDown: ({ event }) => {
                    if (!state.open || !state.items.length) return false
                    if (event.key === 'ArrowDown') state.index = (state.index + 1) % state.items.length
                    else if (event.key === 'ArrowUp') state.index = (state.index - 1 + state.items.length) % state.items.length
                    else if (event.key === 'Enter' || event.key === 'Tab') state.pick(state.items[state.index])
                    else if (event.key === 'Escape') state.open = false
                    else return false
                    return true
                },
            }
        },
    })

    return Extension.create({
        name: 'mdtRefSuggestions',
        addProseMirrorPlugins() {
            return [Suggestion({ editor: this.editor, ...trigger('@') }), Suggestion({ editor: this.editor, ...trigger('#') })]
        },
    })
}
