# Legislation

Bills, laws and the penal code for blue_mdt. Module folder `legislation`; pages in `web/src/modules/legislation/`.
Works with the `courts` module (module F); either can run alone.

- **Bills**: title, rich text in the shared editor (`legislation.bill`), structured charges (code, title, class, fine,
  jail months, points, wording). Kinds: a new law, an amendment (starts from the law's live charges) or a repeal.
- **Process**: draft → review → vote → passed / rejected → enacted. Review can be switched off in game (Bills →
  Process). Every step checks its own permission on the bill. Voters are named people or "a role and above",
  with a quorum, a majority and a deadline per bill. The server decides the vote, when the deadline passes or
  everyone has voted (or a reviewer closes it early). One vote per voter, enforced by the votes table's key.
  Ballots and every close run one at a time on the bill's lock, so every accepted ballot is in the result.
- **City Hall to justice** (`handover.lua`): a department of type `civil` drafts and submits. Submitting hands the bill
  to the justice department in the same step (always to review, also when review is off), and City Hall keeps read
  access. Justice then treats it as its own bill. Returning it needs a reason and puts owner and access back as they
  were. Voters, quorum, majority and hours come from the process settings; with no default voter role, everyone from
  the lowest justice rank that may vote. Restricted, sealed and access-tagged bills are not handed over (`bill_restricted`).
- **Frozen text**: the bill text is written in draft only (the doc type's `canEdit`). Opening the vote holds the
  bill and its editor rooms (`mdt.docs.lock`): what the editor accepted is saved first, then the text is frozen
  into `vote_html` in the same step as the status change. A bill with no text is refused. The law gets that text.
- **Laws**: versioned. Enacting writes a version with an effective date and time. The old version and its
  charges apply until then. Amendments and repeals keep every version, and the law page shows the full history.
- **Penal code**: `blue_mdt_legislation_charges`, the table modules A and B read. Each row points to the law
  version that created it (`law_id`, `law_version`). Enacting keeps unchanged rows. A changed or removed charge
  gets `repealed_at` = the effective time, and a changed or new charge gets a new row with `effective_at` = the
  effective time. A code belongs to one law at a time: a code another law has in force, including until a
  scheduled repeal takes effect, is refused (`code_taken`).
- **Starter code**: the first install seeds an original "Penal Code" law (version 1, 25 charges: infractions
  PC 1001–1007, misdemeanours PC 2001–2008, felonies PC 3001–3010). Change it in game through an amendment.
- **Portal**: laws, the penal code (with an "upcoming" view of scheduled changes) and every law version are
  public pages. They open in the MDT and in the civilian portal (`/law`).

## Permissions

Category **Legislation**. Defaults are `{ department type = minimum rank }`. Department admin roles hold all of
them in their own department.

| Permission | Default | What it allows |
| --- | --- | --- |
| `laws.view` | police, doj, ems, civil, lawyer 0 | Read laws and the penal code in the MDT, link them with `#` (the portal needs no permission) |
| `laws.create` | doj 2 | Enact a bill that creates a new law (with `bills.enact`) |
| `laws.edit` | doj 2 | Enact a bill that amends or repeals a law (with `bills.enact`) |
| `laws.publish` | doj 2 | Laws are public records. Needed to enact a new law |
| `laws.access` / `laws.seal` | doj 2 / none | Who can see a law. Sealing (unused by default) |
| `bills.view` | doj 0 | List and read bills, their votes and results |
| `bills.create` | doj 1 | Draft a bill, amendment or repeal |
| `bills.edit` | doj 1 | Edit drafts, send to review / the vote (when review is off), withdraw |
| `bills.review` | doj 2 | Open the vote, return to draft, reject, close a vote early. Needs no `bills.edit` |
| `bills.vote` | doj 1 | Vote, when you are in the bill's electorate |
| `bills.enact` | doj 2 | Sign a passed bill into law with an effective date |
| `bills.delete` | doj 2 | Delete draft, withdrawn or rejected bills (enacted ones are kept) |
| `bills.access` / `bills.seal` / `bills.publish` | doj 2 / none / doj 2 | As for other records |
| `legislation.manage` | doj 2 | Set the process: review on/off, default voter role, quorum, majority, vote length |

## Record types

| Type | Prefix | Permission | Page | Notes |
| --- | --- | --- | --- | --- |
| `bill` | `#` | `bills` | `bill` | Owned by the drafting department; a City Hall bill by justice from submission until it is returned |
| `law` | `#` | `laws` | `law` | Public. Stewards: `doj` (the seeded Penal Code is ownerless) |
| `charge` | `#` | `laws` | `penal-code` (param `charge`) | Public. One row of the penal code; the chip shows "code title" |

Doc type: `legislation.bill` (record `bill`, view `bills.view`, edit `bills.edit`, `canEdit`: draft bills only).

## Callbacks

| Name | Policy | Payload |
| --- | --- | --- |
| `legislation.laws` | public, read, cost 2 | `{ query, page, perPage }` |
| `legislation.law` | public, read, cost 2 | `{ id }`. Versions' HTML through `mdt.docs.publicHtml`; bill id only for those who may see it |
| `legislation.charges` | public, read, cost 2 | `{ query, class, scope = 'current'\|'upcoming', page, perPage }`, plus counts by class. A charge's law id, title and version only when that law is public |
| `legislation.charge` | public, read | `{ id }` |
| `legislation.bills` | `bills.view` | `{ query, status ('open' = draft to passed), page, perPage }` |
| `legislation.bill` | `bills.view` | `{ id }`, returns votes, tally, electorate size, frozen text, `can` flags |
| `legislation.createBill` | `bills.create` | `{ kind = 'new'\|'amend'\|'repeal', lawId?, title }` |
| `legislation.saveBill` | `bills.edit` | `{ id, title?, charges?, voters?, quorum?, majority?, voteHours? }`. Draft only |
| `legislation.advance` | custom | `{ id, action = submit\|approve\|return\|reject\|withdraw\|close\|enact, effectiveAt?, reason? }`. `reason`: required to return a City Hall bill |
| `legislation.vote` | `bills.vote` | `{ id, choice = yes\|no\|abstain }` |
| `legislation.deleteBill` | `bills.delete` | `{ id }` |
| `legislation.settings` / `legislation.saveSettings` | `bills.view` / `legislation.manage` | `{ settings }` |

Push events: `legislation.changed` `{ id }` (to `bills.view` holders), `laws.changed` `{ id }` (to readers of that
law) and `penalcode.changed` `{}` (to every open MDT and portal after an enactment or repeal; it names nothing, so
readers denied the law refresh their public charges too).

## Exports and events

- Client export `exports.blue_mdt:OpenLawPortal(which)`: opens the civilian portal on `laws` (default),
  `penal`, `docket` or `documents`. The `/law [which]` command does the same.
- Server event `blue_mdt:lawEnacted` `{ law, version, kind, effectiveAt, bill }` after every enactment.

## Integrations

- Modules A (people) and B (records) read `blue_mdt_legislation_charges` for charges in force:
  `effective_at <= NOW() AND (repealed_at IS NULL OR repealed_at > NOW())`.
- Notifications via `mdt.notify` (vote opened, bill passed or rejected), as protected doc references.

## Known limits

- Electorates are capped at 200 voters. A role electorate is everyone at or above that role's rank in its
  department when the vote opens.
- A deadline is checked every 30 s, so a vote can stay open up to 30 s past it.
- The repeal of a whole law repeals its charges at the effective time. The law page then shows "Repealed".
- Charge codes are uppercase letters, digits, dots, dashes and spaces, up to 24 characters.
- Enactments run one at a time across the whole server (they are rare); a slow one delays the next.
- A member who loses MDT access or `bills.vote` after the vote opened cannot vote but stays in the denominator.

Made with AI.
