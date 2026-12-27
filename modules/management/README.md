# Management

**Made with AI** for the Blue-Box MDT updates.

Use Management to administer your department.

- Edit departments and the qbx jobs that make people members.
- Manage roles and their rank order, map roles to job grades, and give roles to single people.
- Review access by role or by permission. Give a direct allowance, deny access or inherit the rule.
- Set read-only sharing between departments for each record type.
- Manage tags.
- Read the audit log.

The code is in `modules/management/` and `web/src/modules/management/`.

Management coordinates department, role, permission and sharing writes through the server policy lock.

## Rules the server enforces

- **Deny wins.** A deny on a role beats every grant: grants on the same rank, grants on higher ranks, and the administrator default. Only super-admins bypass it.
- **Inheritance runs by rank inside a department.** A role gets every effective grant and deny from the roles ranked below it. `model.lua` repeats the foundation's algorithm, so a change can be judged on a copy before it is written.
- **Nobody sets what they don't hold.** A non-super-admin may set grant, deny or inherit only on a permission they currently hold in that department (`not_held`). Every change is also judged person by person: every registered permission, the administrator default included, is computed for each affected person before and after, across all their departments (a deny anywhere wins). A change that makes anything newly effective for someone, which the editor does not hold, is refused with `not_held`. This covers matrix cells, admin flags, grade remaps, job maps, individual grants and individual revocations: taking away a deny-bearing role counts as granting what it denied.
- **Strict rank protection.** A non-super-admin creates, edits, deletes, remaps, gives and takes away only roles ranked strictly below their own highest role in that department. Equal rank is protected (`above_rank`). Nobody at or above the editor's rank may lose a power through the change. The one exception: a deny on a lower role that reaches the editor's own role may also reach equal-rank roles, because the editor takes the same loss.
- **The last administrator can't be locked out.** An administrator is someone with an admin role who can still recover the department: `management.view` and `permissions.manage` are not denied to them anywhere, in any membership. The check runs on job rows from `player_groups` and on individual grants, before and after the change, for the target department and every other department a candidate administers. A change that takes any of them from one or more administrators to none is refused with `last_admin`.
- **Super-admins** have the ACE or character ID specified in `config/server.lua`. The stock configuration uses `blue_mdt.admin` and ships with no named characters. Super-admins can read sealed records. They are still held to the last-administrator rule.
  - Only super-admins create or delete departments, or change a department's type. Creating one can name a first administrator, who gets the Command role in the same transaction. Without one, the department stays super-admin-only until someone holds Command.
  - Only super-admins move a job that another department already maps.
  - Only super-admins create or edit tags that name no departments (tags for everyone).
- **Department scope.** Every management permission is checked with `mdt.can` against the record type `management_scope`, whose envelope is `{ department = id }`. These checks are therefore local to one department, aware of denies, and audited.
- **Writes are serialised** behind one lock (`mdt.records.lock('management_scope', 'all')`). Each write:
  1. Re-checks the actor after every awaited read.
  2. Commits in one transaction. A mutual sharing rule is one transaction for both directions.
  3. Reloads the directory, sharing or tags **before it replies**, so the change is live when the reply arrives. A reload that fails answers `reload_failed`, and the next management write reloads first.
  4. Writes an audit entry and a revision on the `department` (or `tag`) record.
  5. Broadcasts `management.changed`. The reload rebuilds every actor, so the wrapper answers the caller `session_changed`. The page sends a `commit` token, and the server pushes `management.committed {commit, result}` to say that request did commit.
- **Deleting a department** is refused with `department_in_use` while it owns records, forms, notice history, evidence lockers, training or certification history, or active pay overrides. This includes data retained by disabled modules. An empty department can be removed.
- **Changing department type** is blocked with `department_has_forms` if the current type has application forms. This protects both staff and applicant access. A department can still be renamed. Use a separate department for a new service. For other departments, changing type can hide service history. Restore the original type to access it again.

## Permissions

All of these are in the category `Management` and have no defaults. Grant them in the matrix, or use a super-admin.

| Permission | Lets a role |
| --- | --- |
| `management.view` | Open the page for its departments (read-only on its own) |
| `departments.manage` | Edit name, short code, colour, logo and the on-duty toggle |
| `departments.jobs` | Map qbx jobs and minimum grades |
| `roles.manage` | Create, edit and delete roles, and map grades |
| `roles.assign` | Give roles to, or take them from, single citizenids |
| `permissions.manage` | Edit the permission matrix. It is also what makes someone count as an administrator. |
| `sharing.manage` | Set the sharing rules for records the department owns |
| `tags.manage` | Create and edit tags that name the department |
| `audit.view` | Read the department's audit log |

## Record types and documents

- Record type `management_scope`: internal, used only for the permission checks above. It is never searchable and never shared.
- Revisions are written on the foundation's `department` and `tag` record types.
- There are no document types.

## Callbacks

| Callback | What it does |
| --- | --- |
| `management.overview` | Departments the viewer may view, each with `can` flags; the qbx job list; department types |
| `management.department.save {id?, name, short, type, colour, logo, requireDuty, administrator?}` | Creating is for super-admins only. A new department gets the roles Member (rank 0) and Command (rank 10, admin), and its permission defaults are seeded. `administrator` is the citizenid that gets Command (`unknown_person` if it doesn't exist). |
| `management.department.delete {id}` | Super-admins only |
| `management.department.jobs {id, jobs:[{job, minGrade}]}` | At most 16 jobs |
| `management.role.save {id?, department, name, rank, colour, admin}` | Create or edit a role |
| `management.role.delete {id}` | Delete a role |
| `management.role.grades {id, grades:[{job, grade}]}` | At most 64 grades; the jobs must already be mapped to the department |
| `management.members {department, page, perPage}` | Individual grants, server-paged |
| `management.members.grant` / `management.members.revoke` `{role, citizenid}` | Give or take a role; the citizenid must exist in `players` |
| `management.matrix {department}` | Permissions with label, description, category and module; roles with own, effective and editable values; what the viewer holds; the viewer's rank and the cell `limit` |
| `management.matrix.save {department, perms:[name], changes:[[permIndex, role, code]], commit}` | Compact form: permission names once, then one triple per cell (code 0 inherit, 1 grant, 2 deny). At most 4,000 cells, 512 permissions and 112 KB, saved in one transaction with a few statements per role (`too_large` beyond that; the page disables Save first). |
| `management.sharing {type}` | The owner × viewer matrix (`allowed`, `explicit`) for one record type, or `*` |
| `management.sharing.set {type, owner, viewer, effect, mutual}` | `effect` is `allow`, `block` or `default`. A `mutual` rule also needs `sharing.manage` in the other department. |
| `management.tags` | Tags the viewer may see and `editable`. Only server admins see usage totals, which include restricted records. |
| `management.tags.save {id?, name, colour, description, public, departments, acl}` | Create or edit a tag. Every nullable column keeps its parameter slot, and an update that changes no row is `not_found`. Needs the foundation's tag reload (`tags_unavailable` without it). |
| `management.tags.delete {id}` | Delete a tag |
| `management.audit {page, perPage, actor, action, recordType, recordId, from, to}` | Server-paginated, at most 50 per page. A trailing `.` on `action` matches it as a prefix. Results are scoped to the departments where the reader holds `audit.view`. Entries about records the reader can't view are left out entirely, before any filter, count or page applies, so a record id filter can't confirm a hidden record. The scan stops at 2,000 entries (`capped = true`). |

Error codes the page explains: `above_rank`, `not_held`, `last_admin`, `name_taken`, `short_taken`, `job_taken`, `unknown_job`, `job_not_mapped`, `unknown_person`, `department_in_use`, `bad_name`, `bad_short`, `bad_colour`, `bad_url`, `transaction_failed`, `reload_failed`, `too_large`, `tags_unavailable`.

## Push events

- `management.committed {commit, result}` goes to the caller of a committed write that sent a `commit` token.
- `management.changed` goes to viewers holding `management.view`. Its payload is one of:
  - `{department}`
  - `{sharing}`
  - `{tags}`
- The directory reload also fires the foundation's `policy.changed` refresh, so open MDTs pick up new permissions.

## Exports and integrations

- There are no exports.
- The job list comes from `qbx_core:GetJobs()`, wrapped in `GetResourceState('qbx_core') == 'started'` and `pcall`. Without qbx_core, any job name passes validation.
- Individual grants live in `blue_mdt_role_members`. The last-administrator check reads job grades from `player_groups`.

## Management and Permissions

Open **Department → Management** to edit department details, linked jobs, role order, grade assignments and individual grants. Super-admins can create or delete departments. The [service presets](../../docs/DEPARTMENTS.md) prefill basic details for a new department. Choose jobs and their minimum grades separately.

Use **Sharing** to review which departments can read each record type, **Tags** to maintain the tag list and **Audit log** to inspect individual decisions. Sharing leaves editing rights with the owner.

**Department → Permissions** has a separate tab. The Permissions button in Management opens the same tab for the selected department.

- **By role** answers which actions a particular rank can take. **By permission** compares roles for a single action. Search by name or filter by category. Inspect the effective result and the source of inherited access before editing.
- Choose **Allow**, **Deny** or **Inherit**. Protected roles and permissions explain their restrictions. A category-wide change previews the affected rules before it enters the draft.
- **Review changes** shows direct edits and changes to inherited access. Undo individual changes there. **Save changes** writes the current department's draft together. The server enforces the 4,000-cell limit.
- Drafts stay separate by department. If another editor changes a rule, resolve the conflict before saving. Closing the tab with outstanding changes asks for confirmation.

Reads retry once after a session change. Writes use the server's commitment message to recognise a completed save after a session refresh.

### Everyone and category access

**Everyone** starts empty. A server administrator can add baseline grants for active staff in all departments. Direct denials still take precedence. Changes apply to existing staff and future departments. Civilian portal access is separate.

**Categories** lets department administrators with `permissions.manage` limit reports, SOPs and bulletins owned by that department. Choose a category and set **Hidden**, **View only** or **View and edit**. A role exception replaces the category default. If several assigned roles have exceptions, the most restrictive one wins. Department administrators retain their category access. An editable category cannot grant a missing action, expand sharing or open a sealed record.

`management.matrix` returns the current revision, Everyone grants, category limits and editing authority. `management.rules.save` takes the department, revision, commit token and either the changed Everyone grants or one category with its role exceptions. It checks the caller again, audits the change and updates active sessions. Review any newer saved version before retrying a stale edit.

## Known limits

- The audit filter matches an actor by exact citizenid. There is no name search.
- The last-administrator check counts people whose job rows say they are members. It doesn't check whether they are on duty right now.
- Sharing rules are one-way, per department pair and per record type. "Set both ways" writes two rules in one transaction.
- Rank protection is per department, as decided. A deny on a role reaches its holders in every department (the foundation's deny-wins rule), so giving someone a deny-bearing role can restrict them elsewhere. It can never grant anything.
- Tag viewing ACLs set elsewhere are preserved, but the page doesn't edit them.

Made with AI.

Made with AI.
