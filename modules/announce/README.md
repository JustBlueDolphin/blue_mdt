# Announce module (phase 2.5 C)

MDT events that other server scripts may hear, chosen per department, and hearing texts to defendants
through qbx_phone. **Made with AI.**

## For listeners (other server scripts)

```lua
AddEventHandler('blue_mdt:announce', function(event, payload)
    -- payload: { event, type, id, department, visibility, at, ...fields }
end)
```

| Event | Record type | Extra fields (internal or public records only) |
|---|---|---|
| `warrant.issued` | `warrant` | `citizenid` |
| `warrant.resolved` | `warrant` | `citizenid`, `status` (served, closed, expired) |
| `bolo.created` / `bolo.closed` | `bolo` | `plate`, `vin` (not wired yet: see requests) |
| `sentence.passed` | `sentence` | `citizenid` |
| `hearing.scheduled` | `hearing` | `startsAt`, `courtroom`, `status` |
| `court.filed` | `court_doc` | `kind`, `caseNo` |
| `law.enacted` | `law` | `version`, `effectiveAt` |

Rules, enforced in `server.lua` `send`:
- A **sealed** record announces nothing and sends no text.
- A **restricted** record announces `event, type, id, department, visibility, at` only, never the fields above.
- No event ever carries a title. For details, a listener asks the MDT (`exports.blue_mdt:Can`) as a player.
- Only events the **owning department** switched on are announced. A law follows the department of the bill
  that enacted it. Nothing is on until someone chooses it.
- The record's envelope is read again right before anything leaves, so a record sealed or restricted
  meanwhile follows its new visibility. A missing or stale envelope read announces nothing.

## Hearing texts

With "Text defendants about their new hearings" on, a new hearing that is `scheduled` and in the future texts
each party in the `defendant` role from `LS Courts` (qbx_phone `SendMessage`, works offline). Number: the
defendant's active SIM when online, else their last used SIM (`qbx_phone_simcards`). Internal or public
hearing: date (UTC) and courtroom. Restricted hearing: "You have a court date. Contact LS Courts for the time
and place." Sealed hearing: no text. Moved or cancelled hearings send no text (not asked for).

## In the MDT

- Permission `announce.manage` (category Management, nobody by default; department admins hold it).
- Page **Announcements** (Department section): pick a department you manage, switch events on or off, save.
  Super-admins may manage any department.
- Callbacks: `announce.settings` (read), `announce.save` (audited as `announce.settings`).
- Table `blue_mdt_announce_settings (department, events)`, migration `sql/001.sql`.

## For module authors

```lua
require('modules.announce.emit').emit('warrant.issued', { type = 'warrant', id = id }, { citizenid = cid })
```

Call it after the write committed. It returns at once (the send runs in a thread) and is a no-op when the
announce module is not loaded. Extra fields are dropped unless the event's whitelist names them, so private
data a sender needs (the hearing's `defendants`) never reaches a listener.

The old `blue_mdt:courtFiled` and `blue_mdt:hearingScheduled` server events are gone (they named a sealed
hearing's parties). `blue_mdt:lawEnacted` from legislation is still fired; this module listens to it and
re-reads the law and bill by id.
