<script>
    import { tick } from 'svelte'
    import Chips from '$lib/components/Chips.svelte'
    import { Button } from '$kit'
    import { call, errorText, onPush } from '$lib/api.js'
    import { throttledReload } from '$lib/reload.js'
    import { session } from '$lib/session.svelte.js'
    import Overview from './Overview.svelte'
    import Department from './Department.svelte'
    import Budget from './Budget.svelte'
    import Requests from './Requests.svelte'
    import Books from './Books.svelte'
    import Orders from './Orders.svelte'
    import Settings from './Settings.svelte'

    let { params } = $props()
    const portal = $derived(session.mode === 'public')
    let home = $state(null)
    let active = $state('')
    let error = $state('')
    let sequence = 0
    let budget = $state()

    async function reviewBudget() {
        active = 'budget'
        await tick()
        budget?.review()
    }

    const tabs = $derived.by(() => {
        if (!home || portal) return []
        const r = home.rights
        return [
            ['overview', 'Overview', r.view], ['department', 'Our department', r.own],
            ['budget', 'Budget', r.view], ['requests', 'Requests', r.own || r.allRequests],
            ['books', 'Books', home.accounts?.length], ['orders', 'Court orders', r.freeze],
            ['settings', 'State settings', r.settings],
        ].filter(([, , visible]) => visible).map(([value, label]) => ({ value, label }))
    })

    async function refresh() {
        const id = ++sequence
        try {
            const result = await call(portal ? 'budget.public' : 'budget.home')
            if (id !== sequence) return
            home = result
            error = ''
            const initial = active || params?.tab
            active = tabs.find((t) => t.value === initial)?.value ?? tabs[0]?.value
        } catch (err) {
            if (id !== sequence) return
            home = null
            error = errorText(err)
        }
    }

    $effect(() => {
        session.me
        home = null
        refresh()
        const reload = throttledReload(refresh, 600)
        // Every sale and fine moves money. Balances may lag a few seconds, decisions may not.
        const money = throttledReload(refresh, 5000)
        const off = onPush('budget.changed', (data) => data?.topic === 'money' ? money() : reload())
        const policy = onPush('policy.changed', (data) => {
            if (data?.refresh) {
                sequence++
                home = null
                reload()
            }
        })
        return () => { sequence++; off(); policy(); reload.cancel(); money.cancel() }
    })
</script>

<div class="page" class:scroll={portal || ['overview', 'department', 'orders'].includes(active)}>
    <header class="card head">
        <h1>City budget</h1>
        {#if portal}
            <span class="text-sm text-muted">Public accounts</span>
        {:else if tabs.length}
            <Chips options={tabs} value={active} all={null} onchange={(value) => active = value} />
            {@const showBudget = home.enabled && home.waiting && active !== 'budget'}
            {@const showRequests = active === 'overview' && home.requestsOpen != null}
            {@const signing = showBudget && active === 'overview' && home.rights.sign && !home.waiting.mine}
            {#if showBudget || showRequests}
                <div class="ml-auto flex flex-wrap gap-2">
                    {#if showBudget && !signing}
                        <Button variant="subtle" onclick={reviewBudget}>Budget #{home.waiting.number} awaits signature</Button>
                    {/if}
                    {#if showRequests}
                        <Button variant={home.requestsOpen && !signing ? 'filled' : 'subtle'} onclick={() => active = 'requests'}>Open requests ({home.requestsOpen})</Button>
                    {/if}
                    {#if signing}<Button onclick={reviewBudget}>Review budget #{home.waiting.number}</Button>{/if}
                </div>
            {/if}
        {/if}
    </header>
    {#if home?.enabled === false}
        <p class="notice" style="--tone: var(--tone-amber)">Budget paused. The state pays wages.</p>
    {/if}
    {#if error}
        <div class="flex items-center gap-3">
            <p class="text-sm text-danger" role="alert">{error}</p>
            <Button size="sm" onclick={refresh}>Try again</Button>
        </div>
    {:else if !home}
        <p class="text-sm text-dim">Loading…</p>
    {:else if portal}
        <Overview data={home} />
    {:else if active === 'overview'}
        <Overview data={home.overview} {home} />
    {:else if active === 'department'}
        <Department {home} {refresh} go={(tab) => active = tab} />
    {:else if active === 'budget'}
        <Budget bind:this={budget} {home} {refresh} />
    {:else if active === 'requests'}
        <Requests {home} {refresh} />
    {:else if active === 'books'}
        <Books {home} />
    {:else if active === 'orders'}
        <Orders {home} {refresh} />
    {:else if active === 'settings'}
        <Settings {home} {refresh} />
    {/if}
</div>
