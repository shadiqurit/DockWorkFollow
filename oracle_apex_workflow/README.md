# Oracle APEX Document Approval Workflow (v2)

Clean, normalized document approval workflow engine for **Oracle Database 19c** and **Oracle APEX 21.2**.

Integrates directly with HRMS master tables (`EMPLOYEES`, `COMPANY`, `DEPARTMENTS`, `DESIGNATIONS`, `BRANCH_DEPO`):

| Workflow field | `EMPLOYEES` column | HR Master Table | Reference View |
|---|---|---|---|
| `*_EMP_ID` / `ACTOR_EMP_ID` (`NUMBER`, FK) | `ID` (PK) | `EMPLOYEES` (`ID`, `EMP_ID` code, `F_NAME`, `L_NAME`) | `V_DF_EMPLOYEE` |
| `COMPANY_ID` | `COM_ID` | `COMPANY` (`ID`, `CODE`, `NAME`) | `V_DF_COMPANY` |
| `DEPARTMENT_ID` | `DEPT_ID` | `DEPARTMENTS` (`ID`, `DEPT_NAME`, `COM_ID`) | `V_DF_DEPARTMENT` |
| `UNIT_ID` | `BRANCH_ID` | `BRANCH_DEPO` (`ID`, `CODE`, `NAME`, `IS_DEPO`) | `V_DF_BRANCH_DEPO` |
| `LOCATION_ID` | `LOC_ID` | `BRANCH_DEPO` (`ID`, `CODE`, `NAME`, `IS_DEPO`) | `V_DF_BRANCH_DEPO` |
| `DESIGNATION_ID` | `DESIG_ID` | `DESIGNATIONS` (`ID`, `CODE`, `DESIGNATION`) | `V_DF_DESIGNATION` |

## Quick Deploy / Upgrade (Already-Installed Database)

In **APEX SQL Workshop → SQL Scripts**, upload and run these **two files**:

1. **`17_deploy_engine_v2.sql`** — Upgrades schema columns, syncs all 22 `DF_*_SEQ` sequences, updates all triggers, packages, views, APEX APIs, non-destructive baseline seed, and runs compile validation.
2. **`13_smoke_test.sql`** — Rollback-safe end-to-end verification (uses existing active `EMPLOYEES` rows and leaves zero test rows behind).

For a brand-new empty schema using SQLcl / SQL\*Plus:

```sql
@00_install.sql
@13_smoke_test.sql
```

## Core Engine Rules

- **All roles & item experts are managed in APEX** (`DF_ROLE`, `DF_ROLE_ASSIGNMENT`, `DF_ITEM`, `DF_ITEM_EXPERT`) per Company, Location (Head Office vs Factory), Unit, and Department.
- **First step on every document:** Applicant's own Department Head (`DEPT_HEAD` matched from creator's `DEPT_ID` + document's Company/Location).
- **Company + Location independent numbering:** `DF_NUMBER_FORMAT` auto-provisions separate serial counters per `(TYPE_ID, COMPANY_ID, LOCATION_ID)` using `{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}`.
- **Unified Pre-Procurement Approx. Amount ladder (Procurement Note only):**
  - Fixed technical steps: `10 Department Head` → `20 Item Expert`
  - Default cumulative approval tiers (expandable to **5, 6, 7+ unlimited tiers** on Page 108):

| Approx. Amount (BDT) | Ceiling | Approving / Final Authority |
|---|---:|---|
| 0 – 10,000 | 10,000 | Head of Purchase Dept. (HPD) |
| 10,001 – 50,000 | 50,000 | Concerned ED |
| 50,001 – 200,000 | 200,000 | Finance Director (FD) |
| 200,001+ | Unlimited | Managing Director (MD) |

- **Route snapshot & resubmission:** Submitted routes are snapshotted with `ROUTE_VERSION_NO`. When returned to the creator and resubmitted with updated amount/item, previous routes are marked `CANCELLED` and a new route version is snapshotted.
- **Sequential multiple reviews:** Any pending approver can request reviews one after another from any active employee; after each review completes, control returns to the requesting approver.
- **Post-approval distribution:** Approved documents can be distributed internally to `EMPLOYEE` or `DEPARTMENT` without changing `APPROVED` status.
- **Concurrency & audit safety:** Packages lock pending tasks (`SELECT ... FOR UPDATE`), never commit (APEX owns transactions), and keep `DF_ACTION_HISTORY` strictly insert-only.
- **Super Admin delete policy (all `DF_*` tables):** Only **Super Admin** (active `EMPLOYEES.USER_GRP = 1` / `USER_GROUP` `'Super Admin'`) may physically delete any `DF_*` master/setup or unsubmitted draft record, and **only if no transaction has happened** on it. Enforced at three layers: `PKG_DF_SECURITY.ASSERT_SUPER_ADMIN`, all `PKG_DF_*` APIs, and `BEFORE DELETE` triggers on all `DF_*` tables (`21_super_admin_delete_guards.sql`).

## Clean File Map

| File / Folder | Purpose |
|---|---|
| `00_hr_prerequisite.sql` | Read-only check of `EMPLOYEES` columns |
| `00_install.sql` | Clean-install master script (SQLcl / SQL\*Plus) |
| `01_schema.sql` | Normalized tables, constraints, sequences, indexes |
| `02_triggers.sql` | Audit, immutability, no-delete, active-employee triggers |
| `03_core_packages.sql` | `PKG_DF_HISTORY`, `PKG_DF_ACTOR` |
| `04_document_rule_packages.sql` | `PKG_DF_DOCUMENT`, `PKG_DF_RULE` |
| `05_workflow_package.sql` | `PKG_DF_WORKFLOW` |
| `06_review_distribution_packages.sql` | `PKG_DF_REVIEW`, `PKG_DF_DISTRIBUTION` |
| `07_apex_views.sql` | `PKG_DF_SECURITY` and APEX reporting views |
| `08_seed_configuration.sql` | Non-destructive baseline roles, 7 doc types, templates |
| `09_apex_page_9999_processes.sql` | APEX Page 9999 Login + After Authentication process |
| `12_validate_install.sql` | Schema v2 & compilation validator |
| `13_smoke_test.sql` | Rollback-safe end-to-end smoke test |
| `14_approval_rule_api.sql` | `V_DF_APPROVAL_RULE_ADMIN`, `PKG_DF_APPROVAL_RULE_API` (Pages 106/108) |
| `15_workflow_api.sql` | `V_DF_WORKFLOW_ADMIN`, `PKG_DF_WORKFLOW_API` (Page 109) |
| `16_workflow_steps_preview_api.sql` | `V_DF_WORKFLOW_STEP_ADMIN`, `PKG_DF_STEP_PREVIEW_API` (Pages 111 & 113) |
| `17_deploy_engine_v2.sql` | **One-click SQL Workshop deploy/upgrade script** |
| `18_item_expert_api.sql` | `V_DF_ITEM_ADMIN`, `V_DF_ITEM_EXPERT_ADMIN`, `PKG_DF_ITEM_EXPERT_API` (Page 103) |
| `19_document_type_api.sql` | `V_DF_DOCUMENT_TYPE_ADMIN`, `V_DF_NUMBER_FORMAT_ADMIN`, `PKG_DF_DOCUMENT_TYPE_API` (Page 101) |
| `20_role_assignment_api.sql` | `V_DF_ROLE_ADMIN`, `PKG_DF_ROLE_API` (Pages 104 & 105) |
| `21_super_admin_delete_guards.sql` | DB-level `BEFORE DELETE` Super Admin + no-transaction guards on all `DF_*` tables |
| `22_document_create_api.sql` | `V_DF_MY_DRAFT_LIST`, `PKG_DF_DOCUMENT_CREATE_API` (Page 120 Create/Edit Document Studio) |
| `23_document_tracking_api.sql` | `V_DF_TRACKING_LIST`, `PKG_DF_TRACKING_API` (Page 133 Document List & Live Tracking Studio) |
| `24_document_detail_api.sql` | `PKG_DF_DOCUMENT_DETAIL_API` (Page 121 Document Detail & Approval Action Bar) |
| `25_my_inbox_api.sql` | `PKG_DF_MY_INBOX_API` (Page 130 My Work Inbox) |
| `26_delegation_api.sql` | `V_DF_DELEGATION_ADMIN`, `PKG_DF_DELEGATION_API` (Page 114 Delegations Setup Studio) |
| `27_document_print_api.sql` | `PKG_DF_PRINT_API` (Page 150 Official Printable Approval Sheet) |
| `apex_page_101_document_types/` | Modular HTML/CSS/JS/AJAX for Page 101 (Document Types & Number Formats) |
| `apex_page_103_items_experts/` | Modular HTML/CSS/JS/AJAX for Page 103 (Items & Item Experts) |
| `apex_pages_104_105_roles/` | Modular HTML/CSS/JS/AJAX for Pages 104 & 105 (Roles & Role Assignments) |
| `apex_pages_106_108_approval_policy/` | Modular HTML/CSS/JS/AJAX for Pages 106 & 108 |
| `apex_page_109_workflow/` | Modular HTML/CSS/JS/AJAX for Page 109 |
| `apex_page_111_workflow_steps/` | Modular HTML/CSS/JS/AJAX for Page 111 (Steps & Conditions) |
| `apex_page_113_route_preview/` | Modular HTML/CSS/JS/AJAX for Page 113 (Route Preview & Simulator) |
| `apex_page_114_delegations/` | Modular HTML/CSS/JS/AJAX for Page 114 (Authority Delegations Setup Studio) |
| `apex_page_120_document_create/` | Modular HTML/CSS/JS/AJAX for Page 120 (Create / Edit Document Studio) |
| `apex_page_121_document_detail/` | Modular HTML/CSS/JS/AJAX for Page 121 (Document Detail & Approval Action Bar) |
| `apex_page_130_my_inbox/` | Modular HTML/CSS/JS/AJAX for Page 130 (My Work Inbox) |
| `apex_page_133_document_tracking/` | Modular HTML/CSS/JS/AJAX for Page 133 (Document List & Live Tracking Studio) |
| `apex_page_150_print_sheet/` | Modular HTML/CSS/JS/AJAX for Page 150 (Official Printable Approval Sheet) |
| `APEX_PAGE_DESIGN.md` | Full APEX application design (Pages 1–151) |
| `APEX_PAGE_101_DOCUMENT_TYPES_GUIDE.md` | Setup guide for Page 101 (Document Types & Number Formats) |
| `APEX_PAGE_103_ITEMS_EXPERTS_GUIDE.md` | Setup guide for Page 103 (Items & Item Experts) |
| `APEX_PAGE_104_105_ROLES_GUIDE.md` | Setup guide for Pages 104 & 105 (Roles & Role Assignments) |
| `APEX_PAGE_106_108_APPROVAL_POLICY_GUIDE.md` | Setup guide for Pages 106 & 108 |
| `APEX_PAGE_109_WORKFLOW_GUIDE.md` | Setup guide for Page 109 |
| `APEX_PAGE_111_113_STEPS_PREVIEW_GUIDE.md` | Setup guide for Pages 111 & 113 |
| `APEX_PAGE_114_DELEGATIONS_GUIDE.md` | Setup guide for Page 114 (Authority Delegations Setup Studio) |
| `APEX_PAGE_120_DOCUMENT_CREATE_GUIDE.md` | Setup guide for Page 120 (Create / Edit Document Studio) |
| `APEX_PAGE_121_DOCUMENT_DETAIL_GUIDE.md` | Setup guide for Page 121 (Document Detail & Approval Action Bar) |
| `APEX_PAGE_130_MY_INBOX_GUIDE.md` | Setup guide for Page 130 (My Work Inbox) |
| `APEX_PAGE_133_DOCUMENT_TRACKING_GUIDE.md` | Setup guide for Page 133 (Document List & Live Tracking Studio) |
| `APEX_PAGE_150_PRINT_SHEET_GUIDE.md` | Setup guide for Page 150 (Official Printable Approval Sheet) |
