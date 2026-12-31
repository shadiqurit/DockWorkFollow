-- =============================================================================
-- Clean, Non-Destructive Baseline Seed Configuration
-- Safe on both fresh and already-configured schemas (zero hardcoded PKs,
-- zero hardcoded legacy employee codes; all role assignments and item experts
-- are managed directly through APEX Pages 102, 103, 105/107).
-- =============================================================================

-- 1. Core and optional higher-tier roles (inserts missing role codes only)
merge into df_role d using (
    select 'DEPT_HEAD' role_code, 'Department Head' role_name from dual union all
    select 'PURCHASE_HEAD', 'Head of Purchase Department (Local)' from dual union all
    select 'ACCOUNTS_HEAD', 'Accounts Head' from dual union all
    select 'CFO', 'Finance Director / CFO' from dual union all
    select 'CONCERNED_ED', 'Concerned Executive Director' from dual union all
    select 'MANAGING_DIRECTOR', 'Managing Director' from dual union all
    select 'PURCHASE_HEAD_IMPORT', 'Head of Purchase Department (Import)' from dual union all
    select 'DEALING_OFFICER', 'Dealing Officer (Purchase)' from dual union all
    select 'EXECUTIVE_COMMITTEE', 'Executive Committee (EC)' from dual union all
    select 'BOARD_OF_DIRECTORS', 'Board of Directors' from dual
) s on (upper(d.role_code) = upper(s.role_code))
when not matched then insert(role_code, role_name)
values(s.role_code, s.role_name);

-- 2. Standard 7 document types (inserts missing type codes only)
merge into df_document_type d using (
    select 'GEN' type_code, 'General Note / Memo' type_name, 'GENE' prefix, 'N' purchase from dual union all
    select 'OO',  'Office Order / Memo', 'OO', 'N' from dual union all
    select 'CIR', 'Notice / Circular', 'CIR', 'N' from dual union all
    select 'DEP', 'Departmental Note', 'DEP', 'N' from dual union all
    select 'MAN', 'Manpower Note', 'MAN', 'N' from dual union all
    select 'MOM', 'Meeting Minutes', 'MOM', 'N' from dual union all
    select 'PUR', 'Procurement Note', 'PUR', 'Y' from dual
) s on (upper(d.type_code) = upper(s.type_code))
when not matched then insert(type_code, type_name, number_prefix, is_purchase_yn)
values(s.type_code, s.type_name, s.prefix, s.purchase);

-- 3. Global default number format templates for every active document type.
--    At submission, each (Type, Company, Location) auto-provisions its own
--    independent serial counter with {COMP}-{LOC} tokens.
merge into df_number_format d using (
    select type_id, number_prefix prefix
      from df_document_type
     where active_yn = 'Y'
) s on (d.type_id = s.type_id and d.company_id is null and d.location_id is null)
when not matched then insert(type_id, prefix, reset_type, format_mask, sequence_width)
values(s.type_id, s.prefix, 'MONTHLY', '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}', 5);

-- 4. Baseline workflows and Unified Pre-Procurement Approx. Amount ladder
--    (non-destructive: only adds missing baseline workflows/rules; never
--    overwrites custom workflows or custom 5+ tier policies configured in APEX)
declare
    l_wf_id      number;
    l_pur_wf_id  number;
    l_rule_id    number;
    l_cnt        number;
begin
    for dt in (
        select type_id, type_code, type_name, is_purchase_yn
          from df_document_type
         where active_yn = 'Y'
         order by type_id
    ) loop
        select count(*) into l_cnt
          from df_workflow
         where type_id = dt.type_id
            or (upper(workflow_code) = upper(dt.type_code) || '_STANDARD' and version_no = 1);

        if l_cnt = 0 then
            insert into df_workflow(
                workflow_code, workflow_name, type_id, version_no, priority_no, active_yn)
            values (
                upper(dt.type_code) || '_STANDARD',
                dt.type_name || ' Standard Workflow',
                dt.type_id, 1, 100, 'Y')
            returning workflow_id into l_wf_id;

            if dt.is_purchase_yn = 'N' then
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 20, 'Executive Review', 'RECOMMEND', 'CONCERNED_ED', 'RECOMMEND');
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, actor_id, action_required)
                values (l_wf_id, 30, 'Final Approval', 'FINAL_APPROVAL', 'ROLE', 'MANAGING_DIRECTOR', 'APPROVE');
            else
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');
                insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
                values (l_wf_id, 20, 'Item Expert Review', 'REVIEW', 'ITEM_EXPERT', 'RECOMMEND');
            end if;
        end if;
    end loop;

    -- Locate primary Procurement workflow dynamically
    begin
        select workflow_id into l_pur_wf_id
          from (
                select w.workflow_id
                  from df_workflow w
                  join df_document_type dt on dt.type_id = w.type_id
                 where dt.is_purchase_yn = 'Y'
                   and w.active_yn = 'Y'
                 order by case when w.company_id is null and w.location_id is null then 0 else 1 end,
                          w.workflow_id
               )
         where rownum = 1;
    exception
        when no_data_found then
            l_pur_wf_id := null;
    end;

    if l_pur_wf_id is not null then
        -- Ensure Dept Head (10) and Item Expert (20) fixed steps exist
        merge into df_workflow_step d using (select l_pur_wf_id workflow_id from dual) s
          on (d.workflow_id = s.workflow_id and d.step_no = 10)
        when not matched then insert(workflow_id, step_no, step_name, step_type, actor_type, action_required)
        values(s.workflow_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');

        merge into df_workflow_step d using (select l_pur_wf_id workflow_id from dual) s
          on (d.workflow_id = s.workflow_id and d.step_no = 20)
        when not matched then insert(workflow_id, step_no, step_name, step_type, actor_type, action_required)
        values(s.workflow_id, 20, 'Item Expert Review', 'REVIEW', 'ITEM_EXPERT', 'RECOMMEND');

        -- Deactivate old fixed step 30 (Purchase Review) if present from an earlier seed
        update df_workflow_step
           set active_yn = 'N'
         where workflow_id = l_pur_wf_id
           and step_no = 30
           and actor_type = 'ROLE'
           and actor_id = 'PURCHASE_HEAD';

        -- Only create default Pre-Procurement approval rule if none exists yet on this workflow
        select count(*) into l_cnt
          from df_approval_rule
         where workflow_id = l_pur_wf_id
           and active_yn = 'Y';

        if l_cnt = 0 then
            insert into df_approval_rule(
                workflow_id, rule_name, approval_mode, min_amount, max_amount, priority_no)
            values (
                l_pur_wf_id,
                'Pre-Procurement Financial Delegation (Unified Approx. Amount)',
                'CUMULATIVE', 0, null, 100)
            returning rule_id into l_rule_id;

            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 40, 'Head of Purchase Dept. (HPD)', 'ROLE', 'PURCHASE_HEAD', 'APPROVE', 10000);
            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 50, 'Concerned ED', 'CONCERNED_ED', null, 'APPROVE', 50000);
            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 60, 'Finance Director (FD)', 'ROLE', 'CFO', 'APPROVE', 200000);
            insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
            values (l_rule_id, 70, 'Managing Director (MD)', 'ROLE', 'MANAGING_DIRECTOR', 'APPROVE', null);
        end if;
    end if;
end;
/

commit;
