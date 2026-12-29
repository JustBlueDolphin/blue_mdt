<script>
    // The edit history of a record or document: who changed what, when. `type` is a record type or a
    // document type ('report' or 'report.body').
    import { toast } from '../ui.svelte.js'
    import { call, errorText } from '../api.js'
    import { dateTime } from '../format.js'
    import DataTable from './DataTable.svelte'
    import DocView from './DocView.svelte'
    import Modal from './Modal.svelte'

    let { type, id, onclose } = $props()

    let open = $state(null)

    const columns = [
        { key: 'revision', label: '#', width: '50px' },
        { key: 'summary', label: 'Change' },
        { key: 'authorName', label: 'By', width: '160px' },
        { key: 'at', label: 'When', width: '140px' },
    ]

    const load = ({ page, perPage }) => call('records.revisions', { type, id: String(id), page, perPage })

    async function show(row) {
        try {
            open = await call('records.revision', { type, id: String(id), revision: row.revision })
        } catch (err) {
            toast(errorText(err), 'error')
        }
    }

    const value = (v) => (v === null || v === undefined ? '—' : typeof v === 'object' ? JSON.stringify(v) : String(v))
</script>

<Modal title="History" width={760} {onclose}>
    {#if open}
        <div class="flex items-center justify-between">
            <p class="text-sm text-muted">Change {open.revision} by {open.authorName ?? 'the system'}, {dateTime(open.at)}</p>
            <button class="label hover:text-text" onclick={() => (open = null)}>Back</button>
        </div>
        {#if open.snapshot?.html !== undefined}
            <DocView html={open.snapshot.html} class="rounded-box-sm bg-well p-4" />
        {:else if open.changes}
            <table class="w-full text-sm">
                <tbody>
                    {#each Object.entries(open.changes) as [field, [from, to]] (field)}
                        <tr class="border-b border-line">
                            <td class="label py-1.5 pr-3">{field}</td>
                            <td class="py-1.5 pr-3 text-dim line-through">{value(from)}</td>
                            <td class="py-1.5 text-text">{value(to)}</td>
                        </tr>
                    {/each}
                </tbody>
            </table>
        {:else}
            <p class="text-sm text-dim">No details were kept for this revision.</p>
        {/if}
    {:else}
        <div class="history-list flex min-h-0 shrink flex-col">
            <DataTable {columns} {load} perPage={15} rowKey="revision" onrowclick={show} empty="No changes yet.">
                {#snippet cell(row, column)}
                    {#if column.key === 'at'}{dateTime(row.at)}{:else}{row[column.key] ?? '—'}{/if}
                {/snippet}
            </DataTable>
        </div>
    {/if}
</Modal>

<style>
    .history-list {
        height: min(420px, 55vh);
    }
    .history-list:has(:global([role='status']), :global([role='alert'])) {
        height: 128px;
    }
</style>
