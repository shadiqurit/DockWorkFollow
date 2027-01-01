-- =============================================================================
-- Database-Level Super Admin Delete Guards Across ALL DF_* Tables
-- Policy enforced on every DF_* table (even for direct SQL / APEX Form / IG):
--   1. Only Super Admin (active EMPLOYEES.USER_GRP = 1 / USER_GROUP 'Super Admin')
--      may physically DELETE any DF_* record.
--   2. Deletion is permitted ONLY when NO transaction has happened on that record.
--   3. Submitted/routed/audited records (DF_DOCUMENT_ROUTE, DF_TASK,
--      DF_DOCUMENT_VERSION, DF_DISTRIBUTION, non-draft DF_DOCUMENT and
--      DF_ACTION_HISTORY) remain permanently non-deletable.
--
-- Safe for Oracle 19c / APEX 21.2 SQL Workshop, SQLcl, and SQL*Plus.
-- Rerunnable / idempotent (CREATE OR REPLACE only).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. DF_DOCUMENT_TYPE
-- -----------------------------------------------------------------------------
create or replace trigger df_document_type_bd
before delete on df_document_type
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete document types');

    select count(*) into l_cnt from df_document where type_id = :old.type_id;
    if l_cnt > 0 then
        raise_application_error(-20535,
            'Cannot delete Document Type "' || :old.type_code || '" because ' || l_cnt ||
            ' document transaction(s) exist. Deactivate it instead.');
    end if;

    select count(*) into l_cnt from df_workflow where type_id = :old.type_id;
    if l_cnt > 0 then
        raise_application_error(-20536,
            'Cannot delete Document Type "' || :old.type_code || '" because ' || l_cnt ||
            ' workflow(s) reference it. Delete unused workflows first.');
    end if;

    select count(*) into l_cnt
      from df_number_format
     where type_id = :old.type_id
       and (nvl(last_number, 0) > 0 or last_period is not null);
    if l_cnt > 0 then
        raise_application_error(-20537,
            'Cannot delete Document Type "' || :old.type_code || '" because document serial numbers have already been issued.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 2. DF_NUMBER_FORMAT
-- -----------------------------------------------------------------------------
create or replace trigger df_number_format_bd
before delete on df_number_format
for each row
begin
    pkg_df_security.assert_super_admin(p_action => 'delete number formats');

    if nvl(:old.last_number, 0) > 0 or :old.last_period is not null then
        raise_application_error(-20538,
            'Cannot delete Number Format because serial numbers have already been issued (Last #' ||
            nvl(:old.last_number, 0) || ', period ' || nvl(:old.last_period, '-') || '). Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 3. DF_ITEM
-- -----------------------------------------------------------------------------
create or replace trigger df_item_bd
before delete on df_item
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete items');

    select (select count(*) from df_purchase where primary_item_id = :old.item_id) +
           (select count(*) from df_purchase_item where item_id = :old.item_id)
      into l_cnt
      from dual;
    if l_cnt > 0 then
        raise_application_error(-20445,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' procurement transaction(s) reference it. Deactivate it instead.');
    end if;

    select count(*) into l_cnt from df_approval_rule where item_id = :old.item_id;
    if l_cnt > 0 then
        raise_application_error(-20446,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' approval policy rule(s) reference it.');
    end if;

    select count(*) into l_cnt
      from df_workflow_condition
     where field_name = 'ITEM_ID'
       and (value1 = to_char(:old.item_id)
         or value2 = to_char(:old.item_id)
         or instr(',' || replace(value1, ' ', '') || ',', ',' || to_char(:old.item_id) || ',') > 0);
    if l_cnt > 0 then
        raise_application_error(-20447,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' workflow step condition(s) reference it.');
    end if;

    select count(*) into l_cnt from df_item_expert where item_id = :old.item_id;
    if l_cnt > 0 then
        raise_application_error(-20448,
            'Cannot delete item "' || :old.item_code || '" because ' || l_cnt ||
            ' item expert assignment(s) exist. Delete unused expert assignments first.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 4. DF_ITEM_EXPERT
-- -----------------------------------------------------------------------------
create or replace trigger df_item_expert_bd
before delete on df_item_expert
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete item expert assignments');

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_document d on d.document_id = dr.document_id
      join df_purchase p on p.document_id = d.document_id
     where p.primary_item_id = :old.item_id
       and (dr.assigned_emp_id = :old.emp_id or dr.delegated_from_emp_id = :old.emp_id)
       and (:old.company_id is null or :old.company_id = d.company_id)
       and (:old.unit_id is null or :old.unit_id = d.unit_id)
       and (:old.location_id is null or :old.location_id = d.location_id);

    if l_cnt > 0 then
        raise_application_error(-20449,
            'Cannot delete item expert assignment because ' || l_cnt ||
            ' document route transaction(s) have already used this expert. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 5. DF_ROLE
-- -----------------------------------------------------------------------------
create or replace trigger df_role_bd
before delete on df_role
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflow roles');

    if upper(:old.role_code) in ('DEPT_HEAD', 'CONCERNED_ED') then
        raise_application_error(-20635,
            'System role "' || :old.role_code || '" cannot be deleted.');
    end if;

    select count(*) into l_cnt from df_document_route where assigned_role_id = :old.role_id;
    if l_cnt > 0 then
        raise_application_error(-20636,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' document route transaction(s) reference it. Deactivate it instead.');
    end if;

    select count(*) into l_cnt from df_role_assignment where role_id = :old.role_id;
    if l_cnt > 0 then
        raise_application_error(-20637,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' role assignment(s) exist. Delete unused assignments first.');
    end if;

    select count(*) into l_cnt from df_delegation where role_id = :old.role_id;
    if l_cnt > 0 then
        raise_application_error(-20638,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' delegation(s) reference it.');
    end if;

    select (select count(*) from df_workflow_step
             where actor_type = 'ROLE' and upper(actor_id) = upper(:old.role_code)) +
           (select count(*) from df_approval_rule_step
             where actor_type = 'ROLE' and upper(actor_id) = upper(:old.role_code))
      into l_cnt
      from dual;
    if l_cnt > 0 then
        raise_application_error(-20639,
            'Cannot delete role "' || :old.role_code || '" because ' || l_cnt ||
            ' workflow or approval policy step(s) reference it.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 6. DF_ROLE_ASSIGNMENT
-- -----------------------------------------------------------------------------
create or replace trigger df_role_assignment_bd
before delete on df_role_assignment
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete role assignments');

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_document d on d.document_id = dr.document_id
      left join employees ce on ce.id = d.creator_emp_id
     where dr.assigned_role_id = :old.role_id
       and (dr.assigned_emp_id = :old.emp_id or dr.delegated_from_emp_id = :old.emp_id)
       and (:old.company_id is null or :old.company_id = nvl(d.company_id, ce.com_id))
       and (:old.unit_id is null or :old.unit_id = nvl(d.unit_id, ce.branch_id))
       and (:old.location_id is null or :old.location_id = nvl(d.location_id, ce.loc_id))
       and (:old.department_id is null or :old.department_id = d.department_id or :old.department_id = ce.dept_id);

    if l_cnt > 0 then
        raise_application_error(-20640,
            'Cannot delete role assignment because ' || l_cnt ||
            ' document route transaction(s) have already used this assignment. Deactivate or end-date it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 7. DF_DELEGATION
-- -----------------------------------------------------------------------------
create or replace trigger df_delegation_bd
before delete on df_delegation
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete delegations');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.delegated_from_emp_id = :old.from_emp_id
       and dr.assigned_emp_id = :old.to_emp_id
       and (:old.role_id is null or dr.assigned_role_id = :old.role_id);

    if l_cnt > 0 then
        raise_application_error(-20642,
            'Cannot delete delegation because ' || l_cnt ||
            ' document route transaction(s) were delegated through it. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 8. DF_APP_USER
-- -----------------------------------------------------------------------------
create or replace trigger df_app_user_bd
before delete on df_app_user
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete app user mappings');

    select (select count(*) from df_document where upper(created_by) = upper(:old.app_username)) +
           (select count(*) from df_action_history where upper(app_user) = upper(:old.app_username))
      into l_cnt
      from dual;

    if l_cnt > 0 then
        raise_application_error(-20644,
            'Cannot delete app user mapping "' || :old.app_username || '" because ' || l_cnt ||
            ' document or history transaction(s) reference this username. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 9. DF_WORKFLOW
-- -----------------------------------------------------------------------------
create or replace trigger df_workflow_bd
before delete on df_workflow
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflows');

    select count(*) into l_cnt from df_document where workflow_id = :old.workflow_id;
    if l_cnt > 0 then
        raise_application_error(-20261,
            'Cannot delete workflow "' || :old.workflow_code || ' v' || :old.version_no ||
            '" because ' || l_cnt || ' document transaction(s) reference it. Deactivate it instead.');
    end if;

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_workflow_step s on s.step_id = dr.source_id
     where dr.source_type = 'WORKFLOW_STEP'
       and s.workflow_id = :old.workflow_id;
    if l_cnt > 0 then
        raise_application_error(-20262,
            'Cannot delete workflow "' || :old.workflow_code || ' v' || :old.version_no ||
            '" because ' || l_cnt || ' document route transaction(s) reference its steps.');
    end if;

    select count(*) into l_cnt from df_approval_rule where workflow_id = :old.workflow_id;
    if l_cnt > 0 then
        raise_application_error(-20263,
            'Cannot delete workflow "' || :old.workflow_code || ' v' || :old.version_no ||
            '" because ' || l_cnt || ' approval policy rule(s) are linked to it.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 10. DF_WORKFLOW_STEP
-- -----------------------------------------------------------------------------
create or replace trigger df_workflow_step_bd
before delete on df_workflow_step
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflow steps');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.source_type = 'WORKFLOW_STEP'
       and dr.source_id = :old.step_id;

    if l_cnt > 0 then
        raise_application_error(-20329,
            'Cannot delete workflow step "' || :old.step_name || '" because ' || l_cnt ||
            ' document route transaction(s) reference it. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 11. DF_WORKFLOW_CONDITION
-- -----------------------------------------------------------------------------
create or replace trigger df_workflow_condition_bd
before delete on df_workflow_condition
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete workflow step conditions');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.source_type = 'WORKFLOW_STEP'
       and dr.source_id = :old.step_id;

    if l_cnt > 0 then
        raise_application_error(-20328,
            'Cannot delete workflow condition because ' || l_cnt ||
            ' document route transaction(s) reference its step. Deactivate the condition instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 12. DF_APPROVAL_RULE
-- -----------------------------------------------------------------------------
create or replace trigger df_approval_rule_bd
before delete on df_approval_rule
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete approval policies');

    select count(*)
      into l_cnt
      from df_document_route dr
      join df_approval_rule_step s on s.rule_step_id = dr.source_id
     where dr.source_type = 'APPROVAL_RULE'
       and s.rule_id = :old.rule_id;

    if l_cnt > 0 then
        raise_application_error(-20125,
            'Cannot delete approval policy "' || :old.rule_name || '" because ' || l_cnt ||
            ' document route transaction(s) reference its steps. Deactivate it instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 13. DF_APPROVAL_RULE_STEP
-- -----------------------------------------------------------------------------
create or replace trigger df_approval_rule_step_bd
before delete on df_approval_rule_step
for each row
declare
    l_cnt number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete approval policy steps');

    select count(*)
      into l_cnt
      from df_document_route dr
     where dr.source_type = 'APPROVAL_RULE'
       and dr.source_id = :old.rule_step_id;

    if l_cnt > 0 then
        raise_application_error(-20127,
            'Cannot delete approval step "' || :old.step_name || '" because ' || l_cnt ||
            ' document route transaction(s) reference it. Set it Inactive instead.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 14. DF_DOCUMENT (replaces 02_triggers.sql trigger to allow Super Admin
--     deletion ONLY for unsubmitted DRAFT documents via PKG_DF_DOCUMENT.DELETE_DOCUMENT)
-- -----------------------------------------------------------------------------
create or replace trigger df_document_no_delete
before delete on df_document
for each row
declare
    l_cnt number;
begin
    if pkg_df_security.is_authorized_draft_delete <> 'Y' then
        raise_application_error(-20091,
            'Documents cannot be deleted directly. Only Super Admin may delete an unsubmitted DRAFT document via PKG_DF_DOCUMENT.DELETE_DOCUMENT; otherwise use CANCELLED status.');
    end if;

    if :old.current_status <> 'DRAFT'
       or :old.document_no is not null
       or :old.submitted_at is not null
       or :old.approved_at is not null
       or :old.closed_at is not null
       or :old.current_route_id is not null then
        raise_application_error(-20086,
            'Cannot delete document #' || :old.document_id ||
            ' because workflow transaction(s) have already occurred. Use CANCELLED status.');
    end if;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id) +
           (select count(*) from df_document_version where document_id = :old.document_id) +
           (select count(*) from df_distribution where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete document #' || :old.document_id ||
            ' because route, task, version, or distribution records exist.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 15. DF_ACTION_HISTORY (remains strictly immutable; allows deleting ONLY
--     CREATED/UPDATED rows of an unsubmitted DRAFT inside PKG_DF_DOCUMENT.DELETE_DOCUMENT)
-- -----------------------------------------------------------------------------
create or replace trigger df_action_history_immutable
before update or delete on df_action_history
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
begin
    if updating then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY is immutable; UPDATE is not allowed.');
    end if;

    if pkg_df_security.is_authorized_draft_delete <> 'Y' then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY is immutable; DELETE is not allowed.');
    end if;

    if upper(:old.action_type) not in ('CREATED', 'UPDATED') then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY cannot be deleted once workflow transactions exist.');
    end if;

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null then
        raise_application_error(-20090,
            'DF_ACTION_HISTORY cannot be deleted for submitted documents.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 16. DF_PURCHASE (Super Admin only, unsubmitted DRAFT document only)
-- -----------------------------------------------------------------------------
create or replace trigger df_purchase_bd
before delete on df_purchase
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
    l_cnt    number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete purchase details');

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null or l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete purchase details because workflow transaction(s) have already occurred on document #' ||
            :old.document_id || '.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 17. DF_PURCHASE_ITEM (Super Admin only, unsubmitted DRAFT document only)
-- -----------------------------------------------------------------------------
create or replace trigger df_purchase_item_bd
before delete on df_purchase_item
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
    l_cnt    number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete purchase line items');

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null or l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete purchase line item because workflow transaction(s) have already occurred on document #' ||
            :old.document_id || '.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 18. DF_DOCUMENT_ATTACHMENT (Super Admin only, unsubmitted DRAFT document only)
-- -----------------------------------------------------------------------------
create or replace trigger df_document_attachment_bd
before delete on df_document_attachment
for each row
declare
    l_status df_document.current_status%type;
    l_doc_no df_document.document_no%type;
    l_sub_at df_document.submitted_at%type;
    l_cnt    number;
begin
    pkg_df_security.assert_super_admin(p_action => 'delete document attachments');

    select current_status, document_no, submitted_at
      into l_status, l_doc_no, l_sub_at
      from df_document
     where document_id = :old.document_id;

    select (select count(*) from df_document_route where document_id = :old.document_id) +
           (select count(*) from df_task where document_id = :old.document_id)
      into l_cnt
      from dual;

    if l_status <> 'DRAFT' or l_doc_no is not null or l_sub_at is not null or l_cnt > 0 then
        raise_application_error(-20086,
            'Cannot delete attachment because workflow transaction(s) have already occurred on document #' ||
            :old.document_id || '.');
    end if;
end;
/

-- -----------------------------------------------------------------------------
-- 19. DF_DOCUMENT_VERSION (always non-deletable: versions exist only post-submit)
-- -----------------------------------------------------------------------------
create or replace trigger df_document_version_bd
before delete on df_document_version
begin
    raise_application_error(-20094,
        'Document version snapshots cannot be deleted because submission transactions have already occurred.');
end;
/

-- -----------------------------------------------------------------------------
-- 20. DF_DISTRIBUTION (always non-deletable: distributions occur only post-approval)
-- -----------------------------------------------------------------------------
create or replace trigger df_distribution_bd
before delete on df_distribution
begin
    raise_application_error(-20095,
        'Document distribution records cannot be deleted once sent.');
end;
/
