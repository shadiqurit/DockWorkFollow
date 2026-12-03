# Next steps after Pages 101–105 and 107

Target: Oracle APEX 21.2. You confirmed that Pages 101–105 and Page 107 exist.
This guide is based on the local schema, packages, seeds, and page design. No APEX
application export or live database connection was available, so actual page
settings, installed objects, and saved configuration still need the checks below.

## 1. Verify the existing administration pages

| Page | Source | Check before continuing |
|---|---|---|
| 101 Document Types | DF_DOCUMENT_TYPE | Codes are unique; purchase flag is correct; prevent code changes once used. |
| 102 Items | DF_ITEM | Item codes, category, numeric organization IDs, and active flag are correct. |
| 103 Item Experts | DF_ITEM / DF_ITEM_EXPERT | Employee LOV returns EMP_ID; confirm active primary experts for each required item/scope. |
| 104 Roles | DF_ROLE | DEPT_HEAD, PURCHASE_HEAD, ACCOUNTS_HEAD, CFO, CONCERNED_ED, MANAGING_DIRECTOR exist. |
| 105 Role Assignments | V_DF_ROLE_ASSIGNMENT_ADMIN | Create/Edit links open 107; closing 107 refreshes results and facets. |
| 107 Role Assignment Form | DF_ROLE_ASSIGNMENT | Dates, priority, scope, and employee are validated; overlapping equal-priority assignments are rejected. |

Apply WORKFLOW_ADMIN to the pages themselves and their processing components as
appropriate. Test direct page URLs with a non-admin account. Hiding the menu alone
does not enforce authorization. Use the organization's actual admin-role check.

Employee actor values are VARCHAR2 EMPLOYEES.EMP_ID values, not EMPLOYEES.ID.
Department, unit, company, and location values are numeric DEPT_ID, BRANCH_ID,
COM_ID, and LOC_ID. Role Assignment ROLE_ID returns the numeric DF_ROLE.ROLE_ID.
Leave scope IDs null only when the assignment should apply broadly.

Verify After Authentication populates G_EMP_ID using PKG_DF_SECURITY.CURRENT_EMP_ID.
Direct active EMP_ID logins need no DF_APP_USER alias row. Alias logins do.

## 2. Check workflow dependencies before Page 106

Run these read-only queries in the APEX parsing schema:

```sql
select workflow_id, workflow_code, workflow_name, type_id,
       version_no, active_yn
  from df_workflow
 order by type_id, version_no;

select workflow_id, step_no, step_name, actor_type, actor_id,
       action_required, active_yn
  from df_workflow_step
 order by workflow_id, step_no;

select rule_id, workflow_id, rule_name, approval_mode, active_yn
  from df_approval_rule
 order by rule_id;
```

The supplied seed creates standard workflows and a sample procurement policy.
Inspect those records before creating more: edit the intended existing record or
create a deliberate scoped exception. Do not duplicate the default policy.
If workflows are missing, configure Pages 110/111 first or review and run the
seed script for the intended schema. Do not rerun 00_install.sql on an installed
schema: it directly creates tables/sequences and is not an upgrade script.

Use 12_validate_install.sql to check package, trigger, and view compilation.
In SQL Workshop, run its PL/SQL block with DBMS Output enabled; SET and slash
commands are SQLcl/SQL*Plus client syntax. Successful compilation does not verify
APEX page processes or real employee assignments.

## 3. Create Approval Policy: Pages 106 and 108

In App Builder, select your application, then Create Page > Component > Master
Detail > Drill Down. Enter master page 106, Approval Policies, and detail page
108, Approval Policy Editor. Choose the parsing-schema owner, master table
DF_APPROVAL_RULE with key RULE_ID, detail table DF_APPROVAL_RULE_STEP with key
RULE_STEP_ID, and relationship DF_APPROVAL_RULE_STEP_FK1. Create and run.
Set Page 108 to Normal mode. Keep 106 in navigation; keep 108 out of navigation.
Apply WORKFLOW_ADMIN to both pages.

Oracle documents this two-page wizard for APEX 21.2:
[Creating Master Detail Forms](https://docs.oracle.com/en/database/oracle/application-express/21.2/htmdb/managing-master-detail-forms.html).
If these page numbers are already occupied, adapt the links and item names below.

Use the Page 106 report SQL in APEX_PAGE_DESIGN.md. Its Create link must clear
Page 108 cache; its Edit link must pass P108_RULE_ID and clear Page 108 cache.

### Page 108 header and LOVs

| Item | Configuration |
|---|---|
| P108_RULE_ID | Hidden database primary key; retain generated key handling. |
| P108_RULE_NAME | Required text. |
| P108_TYPE_ID | Required non-database LOV returning DF_DOCUMENT_TYPE.TYPE_ID. |
| P108_WORKFLOW_ID | Required database LOV returning DF_WORKFLOW.WORKFLOW_ID; cascade from P108_TYPE_ID. |
| P108_APPROVAL_MODE | Persist CUMULATIVE; read-only display. |
| Scope IDs / Item | Optional numeric LOVs; item/category must agree. |
| P108_MIN_AMOUNT | Required; default 0; nonnegative. |
| P108_MAX_AMOUNT | Optional; null means open-ended policy range. |
| P108_PRIORITY_NO | Required; default 100; positive. |
| Effective dates | Effective From required; To null or not earlier than From. |
| P108_ACTIVE_YN | Default new rules to N, overriding the table's Y default. |

Do not save TYPE_ID into WORKFLOW_ID. Initialize P108_TYPE_ID from the fetched
workflow after Form Initialization when editing. When the type changes, clear
the workflow selection. The existing design file contains the ready-to-copy LOVs
and initialization process.

For the first implementation, save a new inactive header, reopen it, and then
add its ladder. Show the ladder only once P108_RULE_ID exists. This makes parent
key handling explicit and avoids adding detail rows with a null RULE_ID.

### Page 108 approval ladder

Set the grid static ID to RULE_STEPS_IG. Hide RULE_STEP_ID and RULE_ID; associate
every detail row with P108_RULE_ID using the generated master/detail relationship.
For a manually created grid, filter by RULE_ID = :P108_RULE_ID and submit that
item on refresh/save. Retain database-generated primary keys.

For the seeded procurement workflow, fixed steps use 10/20/30 and approval
steps use 40/50/60/70/80. Keep numbers distinct across both sets.

| Step | Authority | ACTOR_TYPE | ACTOR_ID | APPROVAL_LIMIT |
|---|---|---|---|---:|
| 40 | Department Head | DEPT_HEAD | null | 10000 |
| 50 | Accounts Head | ROLE | ACCOUNTS_HEAD | 30000 |
| 60 | CFO | ROLE | CFO | 50000 |
| 70 | Concerned Executive Director | CONCERNED_ED | null | 100000 |
| 80 | Managing Director | ROLE | MANAGING_DIRECTOR | null |

ROLE actor IDs return ROLE_CODE, unlike Page 107's numeric ROLE_ID. EMPLOYEE actor
IDs return EMP_ID. System-resolved actor types require a null ACTOR_ID. Use
APPROVE as the authority action and Y/N values for permission/active switches.

Set header validations for amounts, dates, matching item/category, and overlapping
active policies with the same exact scope. Check ladder ceilings are nonnegative
and strictly increasing; only the final active row may have a null ceiling.
An active policy needs an active ladder; the last ceiling must cover the policy
range, or be null for an open-ended range.

Use this processing order on the final Save/Activate submit:

1. Header Form DML.
2. Detail Interactive Grid DML.
3. Validate Cumulative Ladder (copy the process from APEX_PAGE_DESIGN.md).
4. Success branch.

Condition these processes on the relevant Save/Create/Activate requests, not
Cancel. Validate against the submitted grid changes after its DML. Route all
ladder changes through this submit path: remove an independent grid Save action
unless it runs the same server validation. Verify a failed ladder check leaves
neither header nor detail edits committed by reopening the record.

## 4. Complete workflow configuration

| Order | Page | Source / purpose |
|---:|---|---|
| 1 | 110 Workflow Master | DF_WORKFLOW; document type, scope, dates, version. |
| 2 | 111 Workflow Steps | DF_WORKFLOW_STEP; fixed actor/action steps and permission flags. |
| 3 | 112 Conditions | DF_WORKFLOW_CONDITION; optional whitelisted fields/operators. |
| 4 | 120 Create/Edit Document | Save a draft using PKG_DF_DOCUMENT; save purchase details when applicable. |
| 5 | 113 Route Preview/Test | Select that saved draft; inspect configuration and resolved actors. |

Build 120 before operationally testing 113, because preview requires a saved
document with amount, organization context, creator, and purchase item. Review
the seeded fixed procurement path: Department Head -> Item Expert -> Purchase
Head. Amount authorities follow it.

The Page 108 preview shows only the policy ladder. The supplied Page 113 query
combines fixed and policy rows but does not fully reproduce route de-duplication.
PKG_DF_RULE.BUILD_ROUTE removes repeated employees and the creator, and makes the
last retained row the final approver. Therefore verify the actual submitted
DF_DOCUMENT_ROUTE as well as the preview. Assign distinct employees to test each
authority boundary; do not use the creator as an approver in those tests.

## 5. Build one complete transaction journey

Create Page 121 (details/actions) and 130 (My Inbox) next. Then add 123 (review
request), 131 (review inbox/completion), 124 (return), 132 (returned documents),
and 133 (my submitted documents). Add attachments on 122, search/tracking/history
on 140–142, dashboard on 143, print on 150, and internal distribution on 151.

Administration masters may use APEX Automatic Row Processing. Document/status/
route/task/history changes must call the workflow packages. Use task-based
authorization for action buttons and processing. Apply document visibility checks
to reports and details. Distribution recipients are internal employees or
departments in the implemented model.

## 6. Acceptance tests before opening the application to users

Use a development/test schema with real HR constraints represented. Run
13_smoke_test.sql there: it inserts temporary TEST-* employees and rolls its
transaction data back, but sequences can advance. It tests packages, not APEX UI.
SQL Workshop requires adapting its SQLcl/SQL*Plus client commands.

Test the APEX screens separately:

- Create and edit a role assignment; confirm 105 refreshes after closing 107.
- Reject an invalid date range and a conflicting active role assignment.
- Create an inactive policy, save ladder, activate, reopen, and verify all rows.
- Reject decreasing ceilings, an unlimited middle row, and an active empty ladder.
- Verify ordinary users cannot open admin pages by direct URL.
- Test amounts 10000, 10000.01, 30000, 30000.01, 50000, 50000.01, 100000,
  and 100000.01. Each exact ceiling stops at that authority; above it adds the
  next authority. Fixed steps and duplicate-employee removal still apply.
- Save a purchase draft, preview it, submit it, and inspect its stored route.
- Confirm only the current task holder can act and double submission fails.
- Request review; confirm completion returns control to the requesting approver.
- Return to the creator, edit/resubmit, reject a document, and complete approval.
- Verify timeline/version history and approved-only internal distribution.

Completion gate: one procurement document successfully passes through the APEX
screens from draft to final approval, with the expected employees, action history,
and access restrictions. After that, broaden to other document types and scopes.

Implementation SQL reference: APEX_PAGE_DESIGN.md. Database installation and
migration reference: README.md. No database or APEX application was changed while
preparing this guide.
