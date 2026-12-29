# Legislation

Bills, laws and the penal code for blue_mdt. Module folder `legislation`; pages in `web/src/modules/legislation/`.
Works with the `courts` module (module F); either can run alone.

- **Bills**: title, rich text in the shared editor (`legislation.bill`), structured charges (code, title, class, fine,
  jail months, points, wording). Kinds: a new law, an amendment (starts from the law's live charges) or a repeal.
- **Process**: draft → review → vote → passed / rejected → enacted. Review can be switched off in game (Bills →
  Process). Every step checks its own permission on the bill. Choose named people or holders of one exact role,
  with a quorum, a majority and a deadline per bill. The server decides the vote, when the deadline passes or
  everyone has voted (or a reviewer closes it early). One vote per voter, enforced by the votes table's key.
  Ballots and every close run one at a time on the bill's lock, so every accepted ballot is in the result.
- **Concurrent editing** uses a revision for the title, charges, voting rules and review round. Saving or
  leaving draft or review checks the displayed revision under the bill lock. On a conflict, compare both
  copies and choose which edits to keep before saving again. Changes to different fields combine automatically.
  Charges and voters each count as a single field because rows can be reordered or removed.
- **Voting eligibility** is previewed in draft and review and recomputed at opening. The list includes offline
  members. Each qualifying job is checked separately, on duty, with its own assignments and all personal grants.
  That job must match the selection and allow both reading and voting on this bill in the owning department.
  Each person counts once. The quorum percentage applies to the eligible list, with at least one ballot required.
  An empty list cannot open. The active job and live access rules are checked again on every ballot.
- **City Hall to justice** (`handover.lua`): a department of type `civil` drafts and submits. Submitting hands the bill
  to the justice department in the same step (always to review, also when review is off), and City Hall keeps read
  access. Justice then treats it as its own bill. Returning it needs a reason and puts owner and access back as they
  were. The process settings supply the voter role, quorum, majority and voting period. With no voter role set,
  the server checks justice members for `bills.vote` when voting opens. Restricted, sealed and access-tagged bills stay with the drafter (`bill_restricted`).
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

These are initial direct grants in fresh departments. Under **Department → Permissions → Legislation**, check each role and **Everyone**. An explicit denial wins. A person on a bill’s voter list still needs `bills.vote`.

| Permission | Initial role | What it allows |
| --- | --- | --- |
| `laws.view` | Every department’s base | Read laws and the penal code in the MDT and link them with `#`. Portal reading needs no staff permission. |
| `laws.create` / `laws.edit` | DOJ Supervisor | Enact a new law or amend an existing one with `bills.enact` |
| `laws.publish` | DOJ Supervisor | Publish a new law on enactment |
| `laws.access` | DOJ Supervisor | Manage access to a law |
| `laws.seal` / `bills.seal` | None | Seal laws or bills |
| `bills.view` | DOJ base | Read bills, votes and results |
| `bills.create` | DOJ Supervisor | Draft a bill, amendment or repeal |
| `bills.edit` | DOJ Supervisor | Edit drafts, submit for review or voting, and withdraw |
| `bills.review` | DOJ Supervisor | Open the vote, return to draft, reject or close a vote early without `bills.edit` |
| `bills.vote` | DOJ Supervisor | Vote when listed in the electorate |
| `bills.enact` | DOJ Supervisor | Sign a passed bill into law with an effective date |
| `bills.delete` | DOJ Supervisor | Delete draft, withdrawn or rejected bills |
| `bills.access` / `bills.publish` | DOJ Supervisor | Manage access or make a bill public |
| `legislation.manage` | DOJ Supervisor | Choose review settings, voter role, quorum, majority and vote length |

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
| `legislation.bill` | `bills.view` | `{ id }`, returns revision, department, votes, tally, electorate size, frozen text, `can` flags |
| `legislation.createBill` | `bills.create` | `{ kind = 'new'\|'amend'\|'repeal', lawId?, title }` |
| `legislation.saveBill` | `bills.edit` | `{ id, revision, title?, charges?, voters?, quorum?, majority?, voteHours? }`. Draft only. Returns the saved draft and revision |
| `legislation.previewVoters` | `bills.view` plus edit or review on the bill | `{ id, revision, voters?, quorum? }`. Returns eligible, needed and exclusion counts. Review always uses saved rules |
| `legislation.advance` | custom | `{ id, revision?, action = submit\|approve\|return\|reject\|withdraw\|close\|enact, effectiveAt?, reason? }`. Draft and review actions require the current revision. Returning a City Hall bill requires a reason |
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

- The server fixes the electorate when voting opens. Named selections allow up to 200 people. If a role or permission qualifies more than 200, the preview reports the excess and the server keeps the first 200 eligible citizen IDs in sorted order.
- Named-role departments use exact role membership. Legacy departments still use the selected rank and above. Both apply the bill's access and voting permissions to each qualifying job.
- A deadline is checked every 30 s, so a vote can stay open up to 30 s past it.
- The repeal of a whole law repeals its charges at the effective time. The law page then shows "Repealed".
- Charge codes are uppercase letters, digits, dots, dashes and spaces, up to 24 characters.
- Enactments run one at a time across the whole server (they are rare); a slow one delays the next.
- A member who loses MDT access or `bills.vote` after the vote opened cannot vote but stays in the denominator.

Made with AI.
