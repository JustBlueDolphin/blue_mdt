<script>
    // A record's tags in their own box. It also puts the record's History and Access in the rail at the right.
    //   <RecordTools type="report" id={report.id} bind:tags={report.tags} canEdit={report.can.tags} />
    import { getContext, untrack } from 'svelte'
    import { call, errorText } from '../api.js'
    import { forgetRefs } from '../refs.js'
    import { setTools } from '../router.svelte.js'
    import { toast } from '../ui.svelte.js'
    import Card from './Card.svelte'
    import TagPicker from './TagPicker.svelte'

    let { type, id, tags = $bindable([]), canEdit = false, history = true, access = true } = $props()

    const tab = getContext('tab')

    $effect(() => {
        const key = tab().key
        const tools = { type, id: String(id), history, access }
        untrack(() => setTools(key, tools))
        return () => untrack(() => setTools(key, null))
    })

    async function saveTags(next) {
        try {
            tags = await call('records.setTags', { type, id: String(id), tags: next })
            forgetRefs()
        } catch (err) {
            toast(errorText(err), 'error')
        }
    }
</script>

<Card title="Tags" count={tags.length} open={canEdit || tags.length > 0}>
    <TagPicker value={tags} label={null} disabled={!canEdit} onchange={saveTags} />
</Card>
