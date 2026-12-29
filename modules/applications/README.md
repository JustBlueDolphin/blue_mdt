# Applications

**Made with AI** for Blue-Box.

Use **Department → Applications** in the MDT or **General → Applications** in the civilian portal. Everyone needs a signed-in character. The server takes the applicant’s name and citizen ID from Qbox.

## Create a form

1. Go on duty in the department that will own the responses. Choose **Manage forms → New form**. Pick **Police recruitment**, **EMS recruitment**, **Internal promotion**, **Department transfer** or **Court intake**, or write your own.
2. Give the form a title and tell applicants what to include. In **Questions**, choose short text, paragraph, a single choice, multiple choices, yes or no, number or date. Add 1 to 20 questions and mark each required or optional. Choice questions accept 2 to 12 distinct options. The arrows reorder the questions.
3. Under **Access**, choose who can respond, who can edit and who can see responses. For promotions and transfers, select at least one eligible job or deliberately change the audience.
4. Try the form in **Preview**. Preview answers stay in that window. **Save draft** keeps the form private. Choose **Open form** and confirm when ready to accept submissions.

Editing an open form applies immediately. Applicants who already submitted keep their original questions and answers. Applicants still filling it out can reload the revised form in the same window. **Close form** stops new submissions and keeps earlier applications available for review. You can reopen a closed form. **Delete** permanently removes a draft or closed form along with all receipts, responses and reviewer notes. It requires confirmation and control of the form.

## Who has access

| Setting | How it works |
| --- | --- |
| Everyone | Any signed-in character can apply. This audience is separate from the **Everyone** permission baseline for staff. |
| Specific jobs | Any selected primary Qbox job qualifies, including off duty. |
| Specific roles | The applicant must hold a selected role in an active membership. A job-scoped assignment needs a matching active job. Higher priority alone never qualifies. |
| Editors | The owner and department admins retain control with the Edit forms permission. They can extend editing to all department editors or selected roles in their department. |
| Viewers | Choose reviewers only, all authorised readers in the department, or specific department roles. Department admins retain access with View responses. |

Staff management requires the owning department’s active, on-duty primary job. Selecting a department elsewhere in the MDT will not change that job. The department type must still match the type that created the form. The selected editor and viewer groups narrow the following permissions.

| Permission | Purpose |
| --- | --- |
| `applications.view` | Find eligible forms and personal applications inside the MDT. Required for all staff tools. |
| `applications.create` | Start a new department form with Edit forms. |
| `applications.edit` | Edit permitted forms, change their applicant audience and open or close submissions. Only the owner and department admins can change editor or viewer access and delete forms. |
| `applications.responses` | Read permitted responses. An editor without this right sees no applicant names, answers or counts. |
| `applications.review` | With View responses, update status, send applicant feedback and read or edit private review notes. |

Review direct grants under **Department → Permissions → Applications**. An applicant can read their own receipt even after the form closes or their job changes. A staff member cannot review their own application or read its private notes.

## Apply and review

**Available** searches eligible forms by name, department and instructions. Select a row to answer the questions or see an existing submission. **My applications** shows your receipts, decisions and messages. You can withdraw an application while it is submitted or under review. Withdrawal removes it from staff queues and keeps your receipt.

To correct a withdrawn application, select **Apply again** while eligible. **Reuse earlier answers** fills only blank questions whose ID, type, wording and accepted values still match. Check your answers before submitting. Reapplying replaces the withdrawn receipt and clears earlier feedback and notes.

If the form changes before submission, choose **Reload and compare**. The server checks that the form is still open to you. Matching answers carry over. If questions changed, review the differences and choose **Use revised form** or **Back to answers**. Earlier answers that no longer match remain available for reference in this window. Check your answers and choose **Submit application** when ready.

From **Manage forms**, choose **Responses** and filter by name, citizen ID or status. Mark an application **Under review**, **Accepted** or **Declined**. Applicants see the status and message. **Private reviewer note** stays within the authorised review team. Acceptance and decline are final. A decision records the result only. Complete hiring, promotion, transfer or court filing through the appropriate department workflow.

If another reviewer saves first, choose **Reload and compare**. Compare the saved review with your edits. Unedited fields pick up the latest text. Choose **Keep my edits** or **Use saved review**, then **Save review** when ready. A final decision cannot be changed. Drafts stay in memory only while this window is open and access remains valid.

The server checks form and response versions before saving. It audits staff reads, changes and decisions by identifier without copying answer text, messages or private notes into the audit log. Form questions and answers are plain text.

## Integration

The module loads its schema from `sql/001.sql` and five starter templates from `templates.json`. The templates create no live forms until a staff member saves one. To open the civilian application page from another client resource, call `exports.blue_mdt:OpenPortal({ page = 'applicationsPublic' })`. To link to an eligible form inside the MDT, call `open('applications', { form: id })`. A form link always checks current eligibility.
