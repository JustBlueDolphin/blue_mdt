# Management

**Made with AI** for the Blue-Box MDT updates.

Open **Menu → Department → Management** in Watch MDT. Select the department before editing. **Permissions** opens the same tab as **Menu → Department → Permissions**.

## Management and Permissions

1. For first setup, use the [server administrator ACE](../../docs/QUICKSTART.md#first-administrator) in FiveM. A super-admin can create a department from a [service template](../../docs/DEPARTMENTS.md#setting-up-another-department).
2. Under **Department → Department jobs**, link an existing Qbox job, choose the minimum grade for membership and select **Save jobs**. Qbox controls hiring, employment rank and pay. A grade change can affect eligibility but never assigns a named role by grade.
3. Under **Roles**, review the department base role, **Supervisor** and **Command**. In a fresh department, the automatic base uses the department’s short name, such as **LSPD**. Qualifying employees receive it. Assign the other roles individually. **Command** grants department administrator access by default.
4. Select a role’s **Permissions**. Use **By role** to inspect one role or **By permission** to compare roles. Choose **Allow**, **Deny** or **Default**. Default clears the direct rule. **Everyone** and administrator access can still grant the action. Choose **Review changes**, check the effect on role holders, then **Save changes**.
5. In **Roles → Individual assignments → Assign role**, find the employee by name or citizen ID, select a role and confirm. Choose **Remove** to review an assignment. If it covers multiple jobs, select one job or **All listed jobs**. Check which jobs will keep access before confirming.

Use **Sharing** to review read access by record type, **Tags** to maintain tags and **Audit log** to inspect decisions. Cross-department sharing gives read access only.

### Base role and individual assignments

- Only a super-admin can switch **Automatic base role** on or off. A department can have one such role. It cannot be an administrator role. To move it, turn it off on the current role first. Review direct grants before enabling it for all qualifying employees.
- New assignments require a qualifying department job. The server records the employee’s matching jobs at assignment time. The role applies only while the active job is listed and still qualifies. A later hire into another job does not extend the assignment.
- Assigning an active role again shows **No changes made** and lists the covered and uncovered jobs, even when the assignment is on another page. Choose **Close** to keep the existing scope. **Review extension** lists the additional qualifying jobs before you confirm. Existing inactive jobs stay listed until removed. Reissuing a fully inactive grant replaces its scope with the current qualifying jobs.
- **Advanced → Delegation priority** protects role administration. Managers can change and assign roles below their own priority. Increasing priority adds no permissions. Give specialist roles their own direct grants.

### Upgrading existing departments

Follow the [backup and validation steps](../../docs/QUICKSTART.md#upgrade-and-check-access) before first start. Core migration `003.sql` adds the access version, base flag and job scope. Each old department converts once in a transaction. Existing role IDs and record access lists stay in place. Current grade-based assignments become explicit assignments for their matching jobs. Previously inherited grants and denials become direct rules. **Everyone** remains separate.

Converted departments receive no automatic base role. Existing individual assignments retain their previous scope. **Unrestricted until removed** identifies a grant that can apply across jobs. Check it before removal. Reassigning the role creates a new job-scoped grant.

Use **PD Command → Personnel → Employment** for police promotions, departures and rehiring. With `qbx:setjob_replaces` enabled, Qbox can report a removal followed by a hire even when `/setjob` only changes a grade. A removal expires the matching job assignments. Review access after using an external job tool.

Other services should remove individual grants before ending a job. For Qbox builds that omit offline events, the MDT also checks at startup and every five seconds. If an external tool removes and rehires the same offline employee between checks, or while the MDT is stopped, the employment change can be invisible. Check individual roles before the employee returns to duty.

## Rules the server enforces

- **Deny wins.** A denial on any applicable role overrides allowances from other roles, **Everyone** and department administrator access. Role priority never passes a grant or denial to another role.
- **Delegation limits.** Managers may change only rights they hold in that department. The server checks each affected employee for each possible active job. Removing a denial may restore a permission, so the same check applies to revocations (`not_held`).
- **Protected roles.** A manager cannot create, edit, delete, assign or revoke a role at or above their own delegation priority (`above_rank`).
- **Recovery.** The server rejects changes that would remove the last administrator able to use both `management.view` and `permissions.manage` (`last_admin`). It checks the affected employees’ other departments as well. During first setup, a super-admin can grant Management access to a viewer even if the department has no administrator yet. The review warns when no administrator role can use both permissions.
- **Super-admins** have the ACE or character ID specified in `config/server.lua`. The stock configuration uses `ace = 'blue_mdt.admin'` and lists no character IDs. Super-admins can read sealed records. They are still held to the last-administrator rule.
  - Only super-admins create or delete departments, change department types or choose the automatic base role. After linking a job, explicitly assign **Command** to an eligible employee who should manage that department.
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

These permissions have no initial direct grants. Department administrators receive them by default unless denied. Grant only the actions each named role needs.

| Permission | Lets a role |
| --- | --- |
| `management.view` | Open the page for its departments (read-only on its own) |
| `departments.manage` | Edit name, short code, colour, logo and the on-duty toggle |
| `departments.jobs` | Link Qbox jobs and set minimum grades for department membership |
| `roles.manage` | Create, edit and delete named roles within delegation limits |
| `roles.assign` | Assign eligible employees or revoke individual assignments |
| `permissions.manage` | Change direct permission rules for eligible roles |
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
| `management.overview` | Visible departments, linked jobs, types, base roles and action flags |
| `management.department.save {id?, name, short, type, colour, logo, requireDuty}` | Super-admins create departments. Fresh departments get a base role, Supervisor and Command. |
| `management.department.delete {id}` | Super-admins only |
| `management.department.jobs {id, jobs:[{job, minGrade}]}` | At most 16 jobs |
| `management.role.save {id?, department, name, rank, colour, admin, defaultRole?}` | Create or edit a named role. `rank` stores delegation priority. Only a super-admin can change `defaultRole`. |
| `management.role.delete {id}` | Delete a role |
| `management.members {department, page, perPage}` | Page through individual assignments and their stored job scopes |
| `management.members.grant` / `management.members.revoke` `{role, citizenid}` | Grant for current qualifying jobs or revoke the assignment. On revoke, `revokeJob` limits removal to one existing job. `expectedJobs` checks the stored list, or `false` for an unrestricted grant. |
| `management.members.grant` result and extension | Returns `{changed, jobs, qualifyingJobs, admin}`. The stored `jobs` value is `false` for an unrestricted grant. After review, send the returned lists as `expectedJobs` and `extendJobs` respectively, and `admin` as `expectedAdmin`. The server rejects changed coverage or eligibility as `stale`. |
| `management.members.save {department, citizenid, changes}` | Save a roster’s individual role changes together after checking employment and permissions |
| `management.matrix {department}` | Role rules, Everyone, categories, editing rights, current revision and change limit |
| `management.matrix.save {department, perms:[name], changes:[[permIndex, role, code]], commit}` | One triple per cell. 0 clears the rule, 1 allows and 2 denies. Up to 4,000 cells, 512 permissions and 112 KB per transaction. |
| `management.sharing {type}` | The owner × viewer matrix (`allowed`, `explicit`) for one record type, or `*` |
| `management.sharing.set {type, owner, viewer, effect, mutual}` | `effect` is `allow`, `block` or `default`. A `mutual` rule also needs `sharing.manage` in the other department. |
| `management.tags` | Tags the viewer may see and `editable`. Only server admins see usage totals, which include restricted records. |
| `management.tags.save {id?, name, colour, description, public, departments, acl}` | Create or edit a tag. Every nullable column keeps its parameter slot, and an update that changes no row is `not_found`. Needs the foundation's tag reload (`tags_unavailable` without it). |
| `management.tags.delete {id}` | Delete a tag |
| `management.audit {page, perPage, actor, action, recordType, recordId, from, to}` | Server-paginated, at most 50 per page. A trailing `.` on `action` matches it as a prefix. Results are scoped to the departments where the reader holds `audit.view`. Entries about records the reader can't view are left out entirely, before any filter, count or page applies, so a record id filter can't confirm a hidden record. The scan stops at 2,000 entries (`capped = true`). |

For `not_employed`, check the employee’s Qbox job and minimum grade. For `default_exists`, check which role is already automatic. For `stale`, reload the current assignments and review the proposed change. Other errors include `above_rank`, `not_held`, `last_admin`, `name_taken`, `short_taken`, `job_taken`, `unknown_job`, `unknown_person`, `department_in_use`, `bad_name`, `bad_short`, `bad_colour`, `bad_url`, `transaction_failed`, `reload_failed`, `too_large` and `tags_unavailable`.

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
- Individual grants live in `blue_mdt_role_members`. A non-null `job_scope` lists the matching Qbox job names. A null scope preserves an old unrestricted assignment. Employment checks read `player_groups`.

## Permission changes

**Review changes** lists direct edits. Use **Undo** to drop a proposed change. For a group edit, review the matches before adding them to the draft. Drafts are separate by department. If another manager changes a rule, review the conflict before saving.

Reads retry once after a session change. For writes, the server’s commitment message distinguishes a completed save from a stale session.

### Everyone and category access

**Everyone** starts empty. A server administrator can add baseline grants for active staff in all departments. Direct denials still take precedence. Changes apply to existing staff and future departments. Civilian portal access is separate.

**Categories** lets department administrators with `permissions.manage` limit reports, SOPs and bulletins owned by that department. Choose a category and set **Hidden**, **View only** or **View and edit**. A role exception replaces the category default. If several assigned roles have exceptions, the most restrictive one wins. Department administrators retain their category access. An editable category cannot grant a missing action, expand sharing or open a sealed record.

An administrator role’s earlier category exceptions stay on file. They appear in the category editor and review for reference and apply again if that role loses administrator access.

`management.matrix` returns the current revision, Everyone grants, category limits and editing authority. `management.rules.save` takes the department, revision, commit token and either the changed Everyone grants or one category with its non-administrator role exceptions. The server preserves administrator exceptions, checks the caller again, audits the change and updates active sessions. Review any newer saved version before retrying a stale edit.

## Policy changes and recovery

Management uses the foundation’s restricted capability to refresh department, sharing and tag data. After a failed reload, the server keeps access closed to ordinary users until it can publish the current policy. Wait for recovery, refresh the page and check the saved state and audit log before retrying a change.

## Known limits

- The audit filter matches an actor by exact citizenid. There is no name search.
- The last-administrator check counts people whose job rows say they are members. It doesn't check whether they are on duty right now.
- Sharing rules are one-way, per department pair and per record type. "Set both ways" writes two rules in one transaction.
- Delegation priority applies within the department. A denial on a held role can restrict the same permission in another membership.
- Tag viewing ACLs set elsewhere are preserved, but the page doesn't edit them.

Made with AI.

Made with AI.
