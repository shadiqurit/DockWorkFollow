-- Run from SQLcl, SQL*Plus, or APEX SQL Scripts as the application owner.
-- Oracle Database 19c+. Existing legacy objects are not dropped or modified.

set define off
set serveroutput on
whenever sqlerror exit sql.sqlcode rollback

prompt [1/10] EMPLOYEES prerequisite
@@00_hr_prerequisite.sql
prompt [2/10] Schema objects
@@01_schema.sql
prompt [3/10] Safety and audit triggers
@@02_triggers.sql
prompt [4/10] History and actor packages
@@03_core_packages.sql
prompt [5/10] Document and rule packages
@@04_document_rule_packages.sql
prompt [6/10] Workflow package
@@05_workflow_package.sql
prompt [7/10] Review and distribution packages
@@06_review_distribution_packages.sql
prompt [8/10] APEX/reporting views
@@07_apex_views.sql
prompt [9/12] Seed configuration
@@08_seed_configuration.sql
prompt [10/14] Approval Policy API (Pages 106/108)
@@14_approval_rule_api.sql
prompt [11/14] Workflow Master API (Page 109)
@@15_workflow_api.sql
prompt [12/14] Workflow Steps and Route Preview API (Pages 111/113)
@@16_workflow_steps_preview_api.sql
prompt [13/15] Items and Item Experts API (Page 103)
@@18_item_expert_api.sql
prompt [14/16] Document Types and Number Formats API (Page 101)
@@19_document_type_api.sql
prompt [15/17] Roles and Role Assignments API (Pages 104/105)
@@20_role_assignment_api.sql
prompt [16/18] Super Admin delete guard triggers (all DF_* tables)
@@21_super_admin_delete_guards.sql
prompt [17/19] Document Create / Edit Studio API (Page 120)
@@22_document_create_api.sql
prompt [18/20] Document List and Live Tracking API (Page 133)
@@23_document_tracking_api.sql
prompt [19/21] Document Detail and Approval Action Bar API (Page 121)
@@24_document_detail_api.sql
prompt [20/22] My Work Inbox API (Page 130)
@@25_my_inbox_api.sql
prompt [21/23] Delegations Setup Studio API (Page 114)
@@26_delegation_api.sql
prompt [22/23] Official Printable Approval Sheet API (Page 150)
@@27_document_print_api.sql
prompt [23/23] Compile validation
@@12_validate_install.sql

prompt Installation completed successfully.
