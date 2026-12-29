<script>
    // A table whose rows come from the server a page at a time.
    //   <DataTable {columns} load={({ page, perPage }) => call('roster.list', { page, perPage, query })} key={query}>
    //       {#snippet cell(row, column)}...{/snippet}
    //   </DataTable>
    // `load` resolves { rows, total }. Changing `key` goes back to page 1 and reloads; call reload() to refresh.
    // With `title` it is one section of a record page: a Card with the count, closed when there is nothing in it.
    // Columns without a label have no heading row.
    import { untrack } from 'svelte'
    import Card from './Card.svelte'
    import Pagination from './Pagination.svelte'
    import { errorText } from '../api.js'

    let { columns, load, title = null, key = null, perPage = 25, onrowclick = null, rowKey = 'id', empty = 'Nothing here.', cell = null, class: className = '' } = $props()

    let rows = $state([])
    let total = $state(0)
    let page = $state(1)
    let loading = $state(false)
    let loaded = $state(false)
    let error = $state(null)
    let request = 0

    export async function reload(to = page) {
        const id = ++request
        loading = true
        error = null
        try {
            const result = await load({ page: to, perPage })
            if (id !== request) return
            const count = result?.total ?? result?.rows?.length ?? 0
            // A live update can remove the last row on the current page.
            const lastPage = Math.max(1, Math.ceil(count / perPage))
            if (to > lastPage && count > 0 && !result?.rows?.length) return reload(lastPage)
            rows = result?.rows ?? []
            total = count
            page = Math.min(to, lastPage)
        } catch (err) {
            if (id === request) {
                rows = []
                total = 0
                page = to
                error = errorText(err)
            }
        } finally {
            if (id === request) {
                loading = false
                loaded = true
            }
        }
    }

    function navigate(event, row) {
        if (event.target !== event.currentTarget || !onrowclick) return
        const tr = event.currentTarget
        if (event.key === 'Enter' || event.key === ' ') onrowclick(row)
        else if (event.key === 'ArrowDown') tr.nextElementSibling?.focus()
        else if (event.key === 'ArrowUp') tr.previousElementSibling?.focus()
        else return
        event.preventDefault()
    }

    $effect(() => {
        key
        untrack(() => reload(1))
    })
</script>

{#snippet list()}
    <table aria-busy={loading} class="w-full border-separate border-spacing-0" class:table-fixed={title && columns.length === 1}>
        {#if columns.some((column) => column.label)}
            <thead class="sticky top-0 z-[1]">
                <tr>
                    {#each columns as column (column.key)}
                        <th scope="col" class="label h-10 bg-card px-3 text-left" style:width={column.width} style:text-align={column.align}>{column.label}</th>
                    {/each}
                </tr>
            </thead>
        {/if}
        <tbody class:opacity-50={loading}>
            {#each rows as row, i (row[rowKey] ?? i)}
                <!-- svelte-ignore a11y_no_noninteractive_tabindex a11y_no_noninteractive_element_interactions (interactive rows retain table semantics) -->
                <tr class="line" class:clickable={onrowclick} tabindex={onrowclick ? 0 : undefined}
                    onkeydown={event => navigate(event, row)} onclick={() => onrowclick?.(row)}>
                    {#each columns as column (column.key)}
                        <td class="px-3 py-2.5 text-sm" style:text-align={column.align}>
                            {#if cell}{@render cell(row, column)}{:else}{row[column.key] ?? '—'}{/if}
                        </td>
                    {/each}
                </tr>
            {/each}
        </tbody>
    </table>
    {#if error}
        <div class="list-message text-danger" role="alert">
            <span>{error}</span>
            <button type="button" class="font-semibold underline" onclick={() => reload()}>Try again</button>
        </div>
    {:else if !rows.length}
        <p class="list-message text-dim" role="status">{loading || !loaded ? 'Loading…' : empty}</p>
    {/if}
{/snippet}

{#if title}
    <Card {title} count={loaded && !error ? total : null} open={!loaded || !!error || total > 0} class={className}>
        <div data-mdt-list class="-mx-3 -my-1 overflow-x-auto">
            {@render list()}
            {#if total > perPage}<div class="mt-1 px-2"><Pagination {page} {perPage} {total} onchange={(p) => reload(p)} /></div>{/if}
        </div>
    </Card>
{:else}
    <div data-mdt-list class="list-frame card min-h-0 flex-1 {className}">
        <div class="list-scroll min-h-0 flex-1 overflow-auto">{@render list()}</div>
        {#if total > 0}
            <div class="list-footer">
                <Pagination {page} {perPage} {total} onchange={(p) => reload(p)} />
            </div>
        {/if}
    </div>
{/if}

<style>
    .list-frame {
        overflow: hidden;
        padding: 1px;
    }

    .list-scroll {
        scroll-padding-top: 40px;
        scrollbar-width: thin;
    }

    .list-footer {
        padding: 8px 12px;
        background: var(--well);
        border-top: 1px solid var(--line);
    }

    .list-message {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: center;
        text-align: center;
        gap: 12px;
        padding: 24px 16px;
        font-size: 14px;
    }

    .list-frame th {
        color: var(--text-muted);
        background: var(--table-head);
        border-bottom: 1px solid var(--line);
    }

    .list-frame :is(td, th):first-child {
        padding-left: 16px;
    }

    .line td {
        overflow-wrap: anywhere;
        border-top: 1px solid var(--line);
        color: var(--text);
    }

    .line:first-child td {
        border-top-color: transparent;
    }

    .clickable {
        cursor: pointer;
        outline-offset: -2px;
    }

    /* The same arrow as a .row that opens something. */
    .clickable td:last-child {
        position: relative;
        padding-right: 32px;
    }

    .clickable td:last-child::after {
        content: '';
        position: absolute;
        top: calc(50% - 4px);
        right: 15px;
        width: 7px;
        height: 7px;
        border: solid var(--text-dim);
        border-width: 1.5px 1.5px 0 0;
        transform: rotate(45deg);
    }

    .clickable:hover td:last-child::after {
        border-color: var(--text);
    }

    .clickable:focus-visible td,
    .clickable:hover td {
        background: var(--card-hover);
    }

    .line td:first-child {
        border-radius: var(--radius-sm) 0 0 var(--radius-sm);
    }

    .line td:last-child {
        border-radius: 0 var(--radius-sm) var(--radius-sm) 0;
    }

    .line td:only-child {
        border-radius: var(--radius-sm);
    }
</style>
