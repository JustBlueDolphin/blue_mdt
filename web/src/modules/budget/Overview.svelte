<script>
    import Badge from '$lib/components/Badge.svelte'
    import Card from '$lib/components/Card.svelte'
    import { labels, money, status, taxes, tone } from './common.js'
    import Bars from './Bars.svelte'

    let { data, home = null } = $props()
    const figures = $derived([
        ['City treasury', data.treasury, 'Now'],
        ['Money in', data.income, 'Last 7 days'],
        ['Money out', data.out, 'Last 7 days'],
        [data.result, data.margin, 'Last 7 days'],
    ])
</script>

<div class="grid shrink-0 grid-cols-4 gap-3">
    {#each figures as [title, value, hint] (title)}
        <div class="card figure @container flex-wrap gap-y-0">
            <span class="value tabular-nums text-[clamp(21px,8.5cqw,32px)]!">{money(value)}</span>
            <span>
                <span class="block text-[15px] font-semibold">{title}</span>
                <span class="block text-[13px] text-dim">{hint}</span>
            </span>
        </div>
    {/each}
</div>

<div class="grid shrink-0 grid-cols-3 items-start gap-4">
    <Bars title="Income" rows={data.incoming} tone="green" empty="No income recorded in the last 7 days." />
    <Bars title="Payments" rows={data.outgoing} tone="amber" empty="No payments recorded in the last 7 days." />
    <div class="flex min-w-0 flex-col gap-3">
        <Card title={data.number ? 'Budget #' + data.number : 'City budget'}>
            {#snippet actions()}
                {#if data.number}<Badge status={data.auto ? { label: 'In force automatically', tone: 'green' } : status.active} />{/if}
            {/snippet}
            {#if data.plan}
                <p class="text-sm"><strong class="tabular-nums">{money(data.plan.out)}</strong> per week for departments</p>
                {#if !data.incoming.length && !data.outgoing.length}
                    <p class="text-sm text-dim">No payments recorded yet.</p>
                {:else}
                    <p class="flex flex-wrap items-center gap-x-2 text-[13px] text-muted">
                        <Badge status={{ label: data.plan.result + ' ' + money(data.plan.margin), tone: tone(data.plan.result) }} />
                        <span>Based on the last 7 days of income</span>
                    </p>
                {/if}
            {:else}
                <p class="text-sm text-dim">No budget in force.</p>
            {/if}
        </Card>
        <Card title="Tax rates">
            <dl class="values grid-cols-3">
                {#each taxes as kind (kind)}
                    <div><dt>{labels[kind]}</dt><dd>{data.rates[kind]}%</dd></div>
                {/each}
            </dl>
            <p class="text-[13px] text-muted">Prices include tax. Police departments keep {data.halves.fine}% of their fines. Justice keeps {data.halves.court}% of court fines.</p>
        </Card>
    </div>
</div>

<Card title="Department budgets">
    <div class="overflow-x-auto">
        <table class="w-full min-w-0! text-left text-sm tabular-nums">
            <thead class="text-[13px] text-dim">
                <tr>
                    <th class="pb-2">Department</th>
                    <th class="pb-2 pl-3 text-right">Per week</th>
                    {#if home}
                        <th class="pb-2 pl-3 text-right">Spent in 7 days</th>
                        <th class="pb-2 pl-3 text-right">Balance</th>
                    {/if}
                </tr>
            </thead>
            <tbody class="divide-y divide-line">
                {#each home?.departments ?? data.departments as dept (dept.job)}
                    <tr>
                        <td class="py-2 font-semibold">
                            <div class="flex flex-wrap items-center gap-x-3">
                                {dept.label}
                                {#if dept.frozen}<Badge status={status.frozen} />{/if}
                            </div>
                        </td>
                        <td class="py-2 pl-3 text-right">{money(dept.weekly)}</td>
                        {#if home}
                            <td class="py-2 pl-3 text-right">{money(dept.spent7)}</td>
                            <td class="py-2 pl-3 text-right font-semibold">{money(dept.balance)}</td>
                        {/if}
                    </tr>
                {/each}
            </tbody>
        </table>
    </div>
</Card>
