-- =============================================================================
-- Rollback-Safe End-to-End Smoke Test for Document Approval Workflow Engine (v2)
-- Safe for Oracle APEX SQL Workshop (SQL Commands AND SQL Scripts), SQLcl,
-- and SQL*Plus:
--   - Single pure PL/SQL block (zero SET / PROMPT SQL*Plus directives)
--   - Internal SAVEPOINT + ROLLBACK (works even under SQL Workshop autocommit)
--   - Uses existing active EMPLOYEES rows when available (never violates HR FKs)
--   - Rolls back ALL test data cleanly on both PASS and FAIL
--
-- Verifies:
--   [1/6] Seeded unified Pre-Procurement workflow and rule health check
--   [2/6] Independent Company + Location document numbering (Head Office vs Factory)
--   [3/6] Unified Approx. Amount tiers (0-10k HPD, 10k+-50k ED, 50k+-200k FD, 200k+ MD)
--   [4/6] Return to Creator -> Amount revision -> Resubmit rebuilds route (v2)
--   [5/6] Sequential multiple reviews (Reviewer 1 -> back -> Reviewer 2 -> back)
--         + 5-tier (>4 levels) extensibility check
--   [6/6] Post-approval EMPLOYEE + DEPARTMENT distribution and view security
--   [7/7] Super Admin only delete guard and no-transaction protection (all DF_* tables)
-- =============================================================================

declare
    type t_emp_tab is table of number index by pls_integer;
    l_emps t_emp_tab;
    l_emp_cnt pls_integer := 0;

    l_creator       number;
    l_fac_creator   number;
    l_dept_head     number;
    l_item_expert   number;
    l_hpd           number;
    l_ed            number;
    l_fd            number;
    l_md            number;
    l_ec            number;
    l_rev1          number;
    l_rev2          number;
    l_recipient     number;
    l_dept_member   number;

    l_creator_dept  number;
    l_fac_dept      number;
    l_dept_mem_dept number;

    -- Isolated unique test scope IDs (never collide with real company/location rows)
    c_com_id        constant number := 999901;
    c_unit_id       constant number := 999902;
    c_loc_hdo       constant number := 999903;
    c_loc_fac       constant number := 999905;
    c_dept_fallback constant number := 999904;

    l_pur_type_id   number;
    l_wf_id         number;
    l_rule_id       number;
    l_wf5_id        number;
    l_rule5_id      number;
    l_item_id       number;

    l_doc_hdo       number;
    l_doc_fac       number;
    l_doc_mid       number;
    l_doc_5tier     number;
    l_doc_no_hdo    varchar2(60);
    l_doc_no_fac    varchar2(60);

    l_status        varchar2(20);
    l_emp           number;
    l_action        varchar2(20);
    l_final_emp     number;
    l_v2_cnt        number;
    l_review_cnt    pls_integer := 0;
    l_returned_once boolean := false;
    l_dist_id       number;
    l_can_view_dept varchar2(1);
    l_seed_cnt      number;
    l_step_label    varchar2(200) := 'INIT';
    l_guard         pls_integer := 0;
    l_sa_emp        number;
    l_non_sa_emp    number;
    l_tmp_type_id   number;
    l_tmp_wf_id     number;
    l_tmp_rule_id   number;
    l_tmp_role_id   number;
    l_tmp_asg_id    number;
    l_tmp_item_id   number;
    l_tmp_exp_id    number;
    l_tmp_doc_id    number;
    l_used_asg_id   number;
    l_blocked       boolean;

    procedure add_fallback_employee(
        p_id      number,
        p_emp_id  varchar2,
        p_name    varchar2,
        p_dept_id number,
        p_loc_id  number) is
    begin
        insert into employees(
            id, emp_id, f_name, l_name, dept_id, loc_id, branch_id, com_id, status)
        values(p_id, p_emp_id, p_name, 'SMOKE TEST', p_dept_id, p_loc_id, c_unit_id, c_com_id, 1);
    end;

    procedure assign_role(
        p_role_code     varchar2,
        p_emp           number,
        p_company_id    number,
        p_unit_id       number,
        p_location_id   number,
        p_department_id number) is
    begin
        insert into df_role_assignment(
            role_id, emp_id, company_id, company_code, unit_id, unit_code,
            location_id, location_code, department_id, department_code, priority_no)
        select role_id, p_emp, p_company_id, 'SMKCO', p_unit_id, 'SMKU',
               p_location_id,
               case when p_location_id = c_loc_hdo then 'HDO' else 'FAC' end,
               p_department_id,
               case when p_department_id is not null then 'SMKDEPT' end,
               0
          from df_role
         where role_code = p_role_code;
    end;
begin
    savepoint df_smoke_start;

    -- -------------------------------------------------------------------------
    -- [1/6] Verify seeded baseline (PUR type + unified Pre-Procurement rule + roles)
    -- -------------------------------------------------------------------------
    l_step_label := '[1/6] Seeded configuration check';
    begin
        select type_id into l_pur_type_id
          from (
                select type_id
                  from df_document_type
                 where is_purchase_yn = 'Y'
                   and active_yn = 'Y'
                 order by case when upper(type_code) = 'PUR' then 0 else 1 end, type_id
               )
         where rownum = 1;
    exception
        when no_data_found then
            raise_application_error(-20810, 'No active Procurement document type (is_purchase_yn=''Y'') found. Run 17_deploy_engine_v2.sql.');
    end;

    select count(*) into l_seed_cnt
      from df_approval_rule r
      join df_workflow w on w.workflow_id = r.workflow_id
      join df_approval_rule_step s on s.rule_id = r.rule_id and s.active_yn = 'Y'
     where w.type_id = l_pur_type_id
       and r.active_yn = 'Y';
    if l_seed_cnt < 4 then
        raise_application_error(-20811, 'Active Pre-Procurement approval rule needs at least 4 active tiers. Run 17_deploy_engine_v2.sql.');
    end if;

    select count(*) into l_seed_cnt
      from df_role
     where role_code = 'EXECUTIVE_COMMITTEE' and active_yn = 'Y';
    if l_seed_cnt = 0 then
        raise_application_error(-20812, 'Seeded role EXECUTIVE_COMMITTEE is missing. Run 17_deploy_engine_v2.sql first.');
    end if;

    -- -------------------------------------------------------------------------
    -- Collect 13 distinct active employees from EMPLOYEES (no delegation active)
    -- Avoids inserting into HR EMPLOYEES table unless fewer than 13 exist.
    -- -------------------------------------------------------------------------
    l_step_label := '[1/6] Picking active employees';
    for r in (
        select e.employee_id
          from v_df_employee e
         where e.active_yn = 'Y'
           and nvl(e.employee_code, ' ') not like 'TEST-%'
           and nvl(e.employee_code, ' ') not like 'SMK-%'
           and not exists (
               select 1 from df_delegation dl
                where dl.from_emp_id = e.employee_id
                  and dl.active_yn = 'Y'
                  and trunc(sysdate) between dl.start_date and dl.end_date)
         order by case when e.department_id is not null then 0 else 1 end, e.employee_id
    ) loop
        l_emp_cnt := l_emp_cnt + 1;
        l_emps(l_emp_cnt) := r.employee_id;
        exit when l_emp_cnt = 13;
    end loop;

    if l_emp_cnt < 13 then
        -- Fallback for empty/minimal dev schema without 13 HR employees
        for i in (l_emp_cnt + 1) .. 13 loop
            l_emps(i) := -990000 - i - mod(df_document_seq.nextval, 10000);
            add_fallback_employee(
                p_id      => l_emps(i),
                p_emp_id  => 'SMK-' || to_char(i, 'FM00') || '-' || to_char(df_document_seq.nextval),
                p_name    => 'SMOKE ' || i,
                p_dept_id => case when i = 13 then c_dept_fallback + 10 else c_dept_fallback end,
                p_loc_id  => case when i = 2 then c_loc_fac else c_loc_hdo end);
        end loop;
    end if;

    l_creator     := l_emps(1);
    l_fac_creator := l_emps(2);
    l_dept_head   := l_emps(3);
    l_item_expert := l_emps(4);
    l_hpd         := l_emps(5);
    l_ed          := l_emps(6);
    l_fd          := l_emps(7);
    l_md          := l_emps(8);
    l_ec          := l_emps(9);
    l_rev1        := l_emps(10);
    l_rev2        := l_emps(11);
    l_recipient   := l_emps(12);
    l_dept_member := l_emps(13);

    select nvl(department_id, c_dept_fallback) into l_creator_dept
      from v_df_employee where employee_id = l_creator;
    select nvl(department_id, c_dept_fallback) into l_fac_dept
      from v_df_employee where employee_id = l_fac_creator;
    select department_id into l_dept_mem_dept
      from v_df_employee where employee_id = l_dept_member;

    -- Isolated test workflow (scoped to c_com_id so real company setups never interfere)
    insert into df_workflow(
        workflow_code, workflow_name, type_id,
        company_id, company_code, version_no, priority_no, active_yn)
    values (
        'SMK_PUR_' || df_workflow_seq.nextval, 'Smoke Test Unified Pre-Procurement', l_pur_type_id,
        c_com_id, 'SMKCO', 1, 1, 'Y')
    returning workflow_id into l_wf_id;

    insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
    values (l_wf_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');
    insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
    values (l_wf_id, 20, 'Item Expert Review', 'REVIEW', 'ITEM_EXPERT', 'RECOMMEND');

    insert into df_approval_rule(
        workflow_id, rule_name, approval_mode, company_id, company_code,
        min_amount, max_amount, priority_no, active_yn)
    values (
        l_wf_id, 'Smoke Unified Ladder (0-10k/50k/200k+)', 'CUMULATIVE',
        c_com_id, 'SMKCO', 0, null, 1, 'Y')
    returning rule_id into l_rule_id;

    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule_id, 40, 'Head of Purchase Dept. (HPD)', 'ROLE', 'PURCHASE_HEAD', 'APPROVE', 10000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule_id, 50, 'Concerned ED', 'CONCERNED_ED', null, 'APPROVE', 50000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule_id, 60, 'Finance Director (FD)', 'ROLE', 'CFO', 'APPROVE', 200000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule_id, 70, 'Managing Director (MD)', 'ROLE', 'MANAGING_DIRECTOR', 'APPROVE', null);

    -- Assign roles for HDO (c_loc_hdo) and FAC (c_loc_fac)
    assign_role('DEPT_HEAD', l_dept_head, c_com_id, c_unit_id, c_loc_hdo, l_creator_dept);
    assign_role('PURCHASE_HEAD', l_hpd, c_com_id, c_unit_id, c_loc_hdo, null);
    assign_role('CONCERNED_ED', l_ed, c_com_id, c_unit_id, c_loc_hdo, l_creator_dept);
    assign_role('CFO', l_fd, c_com_id, c_unit_id, c_loc_hdo, null);
    assign_role('MANAGING_DIRECTOR', l_md, c_com_id, c_unit_id, c_loc_hdo, null);
    assign_role('EXECUTIVE_COMMITTEE', l_ec, c_com_id, c_unit_id, c_loc_hdo, null);

    assign_role('DEPT_HEAD', l_dept_head, c_com_id, c_unit_id, c_loc_fac, l_fac_dept);
    assign_role('PURCHASE_HEAD', l_hpd, c_com_id, c_unit_id, c_loc_fac, null);
    assign_role('CONCERNED_ED', l_ed, c_com_id, c_unit_id, c_loc_fac, l_fac_dept);
    assign_role('CFO', l_fd, c_com_id, c_unit_id, c_loc_fac, null);
    assign_role('MANAGING_DIRECTOR', l_md, c_com_id, c_unit_id, c_loc_fac, null);

    insert into df_item(
        item_code, item_name, department_id, department_code,
        company_id, company_code, unit_id, unit_code)
    values ('SMK-ITEM-' || df_item_seq.nextval, 'Smoke Procurement Item',
        l_creator_dept, 'SMKDEPT', c_com_id, 'SMKCO', c_unit_id, 'SMKU')
    returning item_id into l_item_id;

    insert into df_item_expert(
        item_id, emp_id, company_id, company_code, unit_id, unit_code,
        location_id, primary_yn, priority_no)
    values (l_item_id, l_item_expert, c_com_id, 'SMKCO', c_unit_id, 'SMKU',
        null, 'Y', 1);

    -- -------------------------------------------------------------------------
    -- [2/6] Independent Company + Location Numbering (HDO vs FAC)
    -- -------------------------------------------------------------------------
    l_step_label := '[2/6] Company + Location independent numbering';

    -- HDO doc: approx 35,000 (10,001 - 50,000 -> Concerned ED)
    pkg_df_document.create_document(
        p_type_id => l_pur_type_id, p_subject => 'Smoke HDO Pre-Procurement',
        p_body_clob => to_clob('Smoke test body'),
        p_creator_emp_id => l_creator, p_department_id => l_creator_dept,
        p_unit_id => c_unit_id, p_company_id => c_com_id, p_location_id => c_loc_hdo,
        p_department_code => 'SMKDEPT', p_unit_code => 'SMKU',
        p_company_code => 'SMKCO', p_location_code => 'HDO',
        p_total_amount => 35000, p_document_id => l_doc_hdo);
    pkg_df_document.save_purchase(l_doc_hdo, l_creator, l_item_id,
        'PRE_PROCUREMENT', 35000, 'BDT', 'Smoke HDO', trunc(sysdate) + 7);
    pkg_df_document.add_purchase_item(l_doc_hdo, l_creator, l_item_id, 'Line 1', 1, 35000);
    pkg_df_workflow.submit_document(l_doc_hdo, l_creator, 'Submit HDO');

    -- FAC doc: approx 8,000 (0 - 10,000 -> HPD)
    pkg_df_document.create_document(
        p_type_id => l_pur_type_id, p_subject => 'Smoke FAC Pre-Procurement',
        p_body_clob => to_clob('Smoke test body'),
        p_creator_emp_id => l_fac_creator, p_department_id => l_fac_dept,
        p_unit_id => c_unit_id, p_company_id => c_com_id, p_location_id => c_loc_fac,
        p_department_code => 'SMKDEPT', p_unit_code => 'SMKU',
        p_company_code => 'SMKCO', p_location_code => 'FAC',
        p_total_amount => 8000, p_document_id => l_doc_fac);
    pkg_df_document.save_purchase(l_doc_fac, l_fac_creator, l_item_id,
        'PRE_PROCUREMENT', 8000, 'BDT', 'Smoke FAC', trunc(sysdate) + 7);
    pkg_df_workflow.submit_document(l_doc_fac, l_fac_creator, 'Submit FAC');

    select document_no into l_doc_no_hdo from df_document where document_id = l_doc_hdo;
    select document_no into l_doc_no_fac from df_document where document_id = l_doc_fac;
    if l_doc_no_hdo = l_doc_no_fac
       or instr(l_doc_no_hdo, 'HDO') = 0
       or instr(l_doc_no_fac, 'FAC') = 0
       or substr(l_doc_no_hdo, -5) <> '00001'
       or substr(l_doc_no_fac, -5) <> '00001' then
        raise_application_error(-20801,
            'Company+Location numbering mismatch: HDO=' || l_doc_no_hdo || ', FAC=' || l_doc_no_fac);
    end if;

    -- -------------------------------------------------------------------------
    -- [3/6] Verify Unified Approx. Amount Tiers (8k->HPD, 35k->ED, 150k->FD)
    -- -------------------------------------------------------------------------
    l_step_label := '[3/6] Unified Approx. Amount tiers';

    select assigned_emp_id into l_final_emp
      from df_document_route where document_id = l_doc_fac and route_version_no = 1 and is_final_yn = 'Y';
    if l_final_emp <> l_hpd then
        raise_application_error(-20802, 'Approx 8,000 expected HPD (' || l_hpd || '), got ' || l_final_emp);
    end if;

    select assigned_emp_id into l_final_emp
      from df_document_route where document_id = l_doc_hdo and route_version_no = 1 and is_final_yn = 'Y';
    if l_final_emp <> l_ed then
        raise_application_error(-20803, 'Approx 35,000 expected Concerned ED (' || l_ed || '), got ' || l_final_emp);
    end if;

    pkg_df_document.create_document(
        p_type_id => l_pur_type_id, p_subject => 'Smoke FD-tier Pre-Procurement',
        p_body_clob => to_clob('Smoke test body'),
        p_creator_emp_id => l_creator, p_department_id => l_creator_dept,
        p_unit_id => c_unit_id, p_company_id => c_com_id, p_location_id => c_loc_hdo,
        p_department_code => 'SMKDEPT', p_unit_code => 'SMKU',
        p_company_code => 'SMKCO', p_location_code => 'HDO',
        p_total_amount => 150000, p_document_id => l_doc_mid);
    pkg_df_document.save_purchase(l_doc_mid, l_creator, l_item_id,
        'PRE_PROCUREMENT', 150000, 'BDT', 'Smoke FD tier', trunc(sysdate) + 7);
    pkg_df_workflow.submit_document(l_doc_mid, l_creator, 'Submit FD tier');

    select assigned_emp_id into l_final_emp
      from df_document_route where document_id = l_doc_mid and route_version_no = 1 and is_final_yn = 'Y';
    if l_final_emp <> l_fd then
        raise_application_error(-20804, 'Approx 150,000 expected FD (' || l_fd || '), got ' || l_final_emp);
    end if;

    -- -------------------------------------------------------------------------
    -- [4/6] and [5/6] Return -> Edit 35k->350k -> Resubmit (v2) + Sequential Reviews
    -- -------------------------------------------------------------------------
    l_step_label := '[4/6] Resubmit rebuild + [5/6] Sequential multiple reviews';

    loop
        l_guard := l_guard + 1;
        if l_guard > 25 then
            raise_application_error(-20805, 'Workflow loop safety limit exceeded.');
        end if;

        select current_status into l_status from df_document where document_id = l_doc_hdo;
        exit when l_status = 'APPROVED';

        select t.assigned_to_emp_id, r.action_required
          into l_emp, l_action
          from df_task t
          join df_document_route r on r.route_id = t.route_id
         where t.document_id = l_doc_hdo
           and t.task_type = 'WORKFLOW'
           and t.status = 'PENDING';

        if l_emp = l_dept_head and not l_returned_once then
            pkg_df_workflow.return_document(l_doc_hdo, l_emp, 'CREATOR', null,
                'Revise approx. amount for full scope');
            pkg_df_document.save_purchase(l_doc_hdo, l_creator, l_item_id,
                'PRE_PROCUREMENT', 350000, 'BDT', 'Revised scope', trunc(sysdate) + 7);
            pkg_df_workflow.resubmit_document(l_doc_hdo, l_creator,
                'Updated approx. amount to 350,000');
            l_returned_once := true;

            select count(*) into l_v2_cnt
              from df_document_route
             where document_id = l_doc_hdo
               and route_version_no = 2
               and assigned_emp_id in (l_fd, l_md);
            if l_v2_cnt <> 2 then
                raise_application_error(-20806, 'Resubmit did not rebuild route v2 with FD and MD.');
            end if;
            continue;
        end if;

        if l_emp = l_fd and l_review_cnt = 0 then
            pkg_df_review.request_review(l_doc_hdo, l_emp, l_rev1, 'Technical check (#1)');
            pkg_df_review.complete_review(l_doc_hdo, l_rev1, 'Technical check OK');
            pkg_df_review.request_review(l_doc_hdo, l_emp, l_rev2, 'Budget check (#2)');
            pkg_df_review.complete_review(l_doc_hdo, l_rev2, 'Budget check OK');
            l_review_cnt := 2;
        end if;

        if l_action = 'FORWARD' then
            pkg_df_workflow.forward_document(l_doc_hdo, l_emp, 'Forwarded');
        elsif l_action = 'RECOMMEND' then
            pkg_df_workflow.recommend_document(l_doc_hdo, l_emp, 'Recommended');
        elsif l_action = 'APPROVE' then
            pkg_df_workflow.approve_document(l_doc_hdo, l_emp, 'Approved');
        end if;
    end loop;

    -- 5+ Tier Extensibility check (5-tier ladder: 10k / 50k / 200k / 500k / Unlimited EC)
    l_step_label := '[5/6] 5-tier (>4 levels) extensibility check';
    insert into df_workflow(
        workflow_code, workflow_name, type_id,
        company_id, location_id, version_no, priority_no, active_yn)
    values (
        'SMK_PUR5_' || df_workflow_seq.nextval, 'Smoke 5-Tier Ladder', l_pur_type_id,
        c_com_id, c_loc_hdo, 1, 0, 'Y')
    returning workflow_id into l_wf5_id;

    insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
    values (l_wf5_id, 10, 'Department Review', 'RECOMMEND', 'DEPT_HEAD', 'RECOMMEND');
    insert into df_workflow_step(workflow_id, step_no, step_name, step_type, actor_type, action_required)
    values (l_wf5_id, 20, 'Item Expert Review', 'REVIEW', 'ITEM_EXPERT', 'RECOMMEND');

    insert into df_approval_rule(
        workflow_id, rule_name, approval_mode, company_id, location_id,
        min_amount, max_amount, priority_no, active_yn)
    values (
        l_wf5_id, 'Smoke 5-Tier Policy', 'CUMULATIVE', c_com_id, c_loc_hdo, 0, null, 1, 'Y')
    returning rule_id into l_rule5_id;

    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule5_id, 40, 'HPD', 'ROLE', 'PURCHASE_HEAD', 'APPROVE', 10000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule5_id, 50, 'Concerned ED', 'CONCERNED_ED', null, 'APPROVE', 50000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule5_id, 60, 'FD', 'ROLE', 'CFO', 'APPROVE', 200000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule5_id, 70, 'MD', 'ROLE', 'MANAGING_DIRECTOR', 'APPROVE', 500000);
    insert into df_approval_rule_step(rule_id, step_no, step_name, actor_type, actor_id, action_required, approval_limit)
    values (l_rule5_id, 80, 'Executive Committee', 'ROLE', 'EXECUTIVE_COMMITTEE', 'APPROVE', null);

    pkg_df_document.create_document(
        p_type_id => l_pur_type_id, p_subject => 'Smoke 5-tier check',
        p_body_clob => to_clob('5-tier test'),
        p_creator_emp_id => l_creator, p_department_id => l_creator_dept,
        p_unit_id => c_unit_id, p_company_id => c_com_id, p_location_id => c_loc_hdo,
        p_company_code => 'SMKCO', p_location_code => 'HDO',
        p_total_amount => 750000, p_document_id => l_doc_5tier);
    pkg_df_document.save_purchase(l_doc_5tier, l_creator, l_item_id,
        'PRE_PROCUREMENT', 750000, 'BDT', '5-tier check', trunc(sysdate) + 7);
    pkg_df_workflow.submit_document(l_doc_5tier, l_creator, 'Submit 5-tier');

    select assigned_emp_id into l_final_emp
      from df_document_route where document_id = l_doc_5tier and route_version_no = 1 and is_final_yn = 'Y';
    if l_final_emp <> l_ec then
        raise_application_error(-20807, '5-tier 750,000 expected EC (' || l_ec || '), got ' || l_final_emp);
    end if;

    -- -------------------------------------------------------------------------
    -- [6/6] Post-Approval Distribution (EMPLOYEE + DEPARTMENT)
    -- -------------------------------------------------------------------------
    l_step_label := '[6/6] Employee and Department distribution';

    pkg_df_distribution.send_document(
        p_document_id => l_doc_hdo, p_sent_by_emp_id => l_creator,
        p_recipient_type => 'EMPLOYEE', p_recipient_emp_id => l_recipient,
        p_message => 'Direct employee copy');
    select max(distribution_id) into l_dist_id from df_distribution
     where document_id = l_doc_hdo and recipient_emp_id = l_recipient;
    pkg_df_distribution.mark_viewed(l_dist_id, l_recipient);
    pkg_df_distribution.acknowledge_document(l_dist_id, l_recipient);

    if l_dept_mem_dept is not null then
        pkg_df_distribution.send_document(
            p_document_id => l_doc_hdo, p_sent_by_emp_id => l_creator,
            p_recipient_type => 'DEPARTMENT', p_recipient_dept_id => l_dept_mem_dept,
            p_recipient_dept_code => 'SMKDEPT', p_message => 'Department copy');
        l_can_view_dept := pkg_df_security.can_view_document(l_doc_hdo, l_dept_member);
        if l_can_view_dept <> 'Y' then
            raise_application_error(-20808, 'Department distribution viewer check failed.');
        end if;
    end if;

    select current_status into l_status from df_document where document_id = l_doc_hdo;
    if l_status <> 'APPROVED' or l_review_cnt <> 2 then
        raise_application_error(-20800, 'Smoke test did not reach expected final state.');
    end if;

    -- -------------------------------------------------------------------------
    -- [7/7] Super Admin Only Delete and No-Transaction Protection
    -- -------------------------------------------------------------------------
    l_step_label := '[7/7] Super Admin delete guard and no-transaction protection';

    -- Pick (or temporarily mark inside rolled-back transaction) one Super Admin and one non-Super-Admin
    l_sa_emp     := l_emps(1);
    l_non_sa_emp := l_emps(2);
    update employees set user_grp = 1 where id = l_sa_emp;
    update employees set user_grp = 10 where id = l_non_sa_emp; -- Admin (not Super Admin)

    -- Create unused temporary master records + one unsubmitted DRAFT document
    insert into df_document_type(type_code, type_name, number_prefix, is_purchase_yn)
    values ('SMKTMP', 'Smoke Temp Type', 'SMKT', 'N')
    returning type_id into l_tmp_type_id;

    insert into df_workflow(workflow_code, workflow_name, type_id, version_no, priority_no, active_yn)
    values ('SMK_TMP_WF', 'Smoke Temp Workflow', l_tmp_type_id, 1, 100, 'N')
    returning workflow_id into l_tmp_wf_id;

    insert into df_approval_rule(workflow_id, rule_name, min_amount, max_amount, priority_no, active_yn)
    values (l_tmp_wf_id, 'Smoke Temp Policy', 0, null, 100, 'N')
    returning rule_id into l_tmp_rule_id;

    insert into df_role(role_code, role_name, active_yn)
    values ('SMK_TMP_ROLE', 'Smoke Temp Role', 'Y')
    returning role_id into l_tmp_role_id;

    insert into df_role_assignment(role_id, emp_id, priority_no, active_yn)
    values (l_tmp_role_id, l_emps(3), 100, 'Y')
    returning assignment_id into l_tmp_asg_id;

    insert into df_item(item_code, item_name, active_yn)
    values ('SMK-TMP-ITEM', 'Smoke Temp Item', 'Y')
    returning item_id into l_tmp_item_id;

    insert into df_item_expert(item_id, emp_id, primary_yn, priority_no, active_yn)
    values (l_tmp_item_id, l_emps(4), 'Y', 100, 'Y')
    returning item_expert_id into l_tmp_exp_id;

    pkg_df_document.create_document(
        p_type_id => l_pur_type_id, p_subject => 'Smoke Unsubmitted Draft',
        p_body_clob => to_clob('Draft only'), p_creator_emp_id => l_creator,
        p_department_id => l_creator_dept, p_unit_id => c_unit_id,
        p_company_id => c_com_id, p_location_id => c_loc_hdo,
        p_total_amount => 1000, p_document_id => l_tmp_doc_id);

    -- A) Non-Super-Admin (even regular Admin user_grp=10) MUST be blocked from deleting unused records
    l_blocked := false;
    begin
        pkg_df_role_api.delete_role_assignment(l_tmp_asg_id, l_non_sa_emp);
    exception
        when others then
            if sqlcode = -20085 then l_blocked := true; else raise; end if;
    end;
    if not l_blocked then
        raise_application_error(-20820, 'Non-Super-Admin was allowed to delete a role assignment!');
    end if;

    l_blocked := false;
    begin
        pkg_df_document.delete_document(l_tmp_doc_id, l_non_sa_emp);
    exception
        when others then
            if sqlcode = -20085 then l_blocked := true; else raise; end if;
    end;
    if not l_blocked then
        raise_application_error(-20821, 'Non-Super-Admin was allowed to delete a draft document!');
    end if;

    -- B) Super Admin MUST be blocked from deleting ANY record that already has transactions
    l_blocked := false;
    begin
        pkg_df_document.delete_document(l_doc_hdo, l_sa_emp);
    exception
        when others then
            if sqlcode = -20086 then l_blocked := true; else raise; end if;
    end;
    if not l_blocked then
        raise_application_error(-20822, 'Super Admin was allowed to delete a submitted/approved document!');
    end if;

    l_blocked := false;
    begin
        pkg_df_item_expert_api.delete_item(l_item_id, l_sa_emp);
    exception
        when others then
            if sqlcode = -20445 then l_blocked := true; else raise; end if;
    end;
    if not l_blocked then
        raise_application_error(-20823, 'Super Admin was allowed to delete an item with purchase transactions!');
    end if;

    select max(ra.assignment_id) into l_used_asg_id
      from df_role_assignment ra
      join df_role r on r.role_id = ra.role_id
     where r.role_code = 'DEPT_HEAD'
       and ra.emp_id = l_dept_head
       and ra.company_id = c_com_id;

    l_blocked := false;
    begin
        pkg_df_role_api.delete_role_assignment(l_used_asg_id, l_sa_emp);
    exception
        when others then
            if sqlcode = -20640 then l_blocked := true; else raise; end if;
    end;
    if not l_blocked then
        raise_application_error(-20824, 'Super Admin was allowed to delete a role assignment used in route transactions!');
    end if;

    -- C) Super Admin CAN cleanly delete unused DF records and unsubmitted DRAFT documents
    pkg_df_document.delete_document(l_tmp_doc_id, l_sa_emp);
    pkg_df_item_expert_api.delete_item_expert(l_tmp_exp_id, l_sa_emp);
    pkg_df_item_expert_api.delete_item(l_tmp_item_id, l_sa_emp);
    pkg_df_role_api.delete_role_assignment(l_tmp_asg_id, l_sa_emp);
    pkg_df_role_api.delete_role(l_tmp_role_id, l_sa_emp);
    pkg_df_approval_rule_api.delete_rule(l_tmp_rule_id, l_sa_emp);
    pkg_df_workflow_api.delete_workflow(l_tmp_wf_id, l_sa_emp);
    pkg_df_document_type_api.delete_document_type(l_tmp_type_id, l_sa_emp);

    dbms_output.put_line('PASS [1/7]: Seeded unified Pre-Procurement config valid.');
    dbms_output.put_line('PASS [2/7]: Company+Location numbering -> ' || l_doc_no_hdo || ' | ' || l_doc_no_fac);
    dbms_output.put_line('PASS [3/7]: Unified Approx. Amount tiers (8k->HPD, 35k->ED, 150k->FD) verified.');
    dbms_output.put_line('PASS [4/7]: Return -> Edit 350k -> Resubmit rebuilt route v2 (FD + MD).');
    dbms_output.put_line('PASS [5/7]: Sequential multiple review (2 reviewers) + 5-tier (>4 levels) verified.');
    dbms_output.put_line('PASS [6/7]: Internal EMPLOYEE + DEPARTMENT distribution and view security verified.');
    dbms_output.put_line('PASS [7/7]: Super Admin only delete and no-transaction protection verified across DF_* tables.');

    rollback to df_smoke_start;
    dbms_output.put_line('CLEANUP: All smoke-test rows rolled back cleanly.');
exception
    when others then
        rollback to df_smoke_start;
        dbms_output.put_line('FAIL at ' || l_step_label || ': ' || sqlerrm);
        raise;
end;
/
