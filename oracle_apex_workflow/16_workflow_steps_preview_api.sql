-- =============================================================================
-- Workflow Steps, Conditions and Route Preview API (Oracle 19c / APEX 21.2)
-- Objects created:
--   1. V_DF_WORKFLOW_STEP_ADMIN  (admin view of DF_WORKFLOW_STEP + condition counts)
--   2. PKG_DF_STEP_PREVIEW_API   (pure DB validation, JSON providers, atomic DML,
--                                 and rollback-safe live route simulation)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - Page 111 UI lives in apex_page_111_workflow_steps/
--   - Page 113 UI lives in apex_page_113_route_preview/
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_workflow_step_admin as
select s.step_id,
       s.workflow_id,
       w.workflow_code,
       w.workflow_name,
       w.version_no,
       w.type_id,
       dt.type_code,
       dt.type_name,
       dt.is_purchase_yn,
       s.step_no,
       s.step_name,
       s.step_type,
       s.actor_type,
       s.actor_id,
       s.actor_emp_id,
       s.action_required,
       s.mandatory_yn,
       s.can_review_yn,
       s.can_return_yn,
       s.can_reject_yn,
       s.active_yn,
       (select count(*)
          from df_workflow_condition c
         where c.step_id = s.step_id
           and c.active_yn = 'Y') active_condition_count,
       (select count(*)
          from df_workflow_condition c
         where c.step_id = s.step_id) total_condition_count,
       (select count(*)
          from df_document_route dr
         where dr.source_type = 'WORKFLOW_STEP'
           and dr.source_id = s.step_id) route_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                where dr.source_type = 'WORKFLOW_STEP'
                  and dr.source_id = s.step_id
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       s.created_by,
       s.created_at
  from df_workflow_step s
  join df_workflow w on w.workflow_id = s.workflow_id
  join df_document_type dt on dt.type_id = w.type_id;

create or replace package pkg_df_step_preview_api authid definer as
    -- Display formatting helper
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2;

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Shared active employee autocomplete JSON writer
    procedure write_employee_search_json(p_term in varchar2);

    -- Page 111 (Workflow Steps and Conditions Studio)
    function get_p111_bootstrap_json(p_workflow_id in number default null) return clob;
    procedure write_workflow_steps_json(p_workflow_id in number);
    procedure save_workflow_steps_json(
        p_payload     in  clob,
        p_workflow_id out number
    );

    procedure delete_workflow_step(
        p_step_id in number,
        p_emp_id  in number default null
    );

    -- Page 113 (Route Preview and Live Simulator)
    function get_p113_bootstrap_json return clob;
    procedure simulate_route_json(p_payload in clob);
end pkg_df_step_preview_api;
/

create or replace package body pkg_df_step_preview_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        elsif l_elem.is_number then
            return to_char(p_obj.get_number(p_key));
        elsif l_elem.is_boolean then
            return case when p_obj.get_boolean(p_key) then 'Y' else 'N' end;
        end if;
        return null;
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20301, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2 is
        l_label varchar2(300);
        l_raw   varchar2(60) := trim(p_actor_id);
    begin
        case upper(nvl(p_actor_type, ''))
            when 'EMPLOYEE' then
                begin
                    if regexp_like(l_raw, '^\d+$') then
                        select trim(e.f_name || ' ' || e.l_name) ||
                               case when e.emp_id is not null then ' (' || upper(e.emp_id) || ')' end
                          into l_label
                          from employees e
                         where e.id = to_number(l_raw);
                    else
                        select lbl into l_label
                          from (
                                select trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')' lbl
                                  from employees e
                                 where upper(e.emp_id) = upper(l_raw)
                                 order by case when nvl(e.status, 0) = 1 then 0 else 1 end,
                                          e.upd_date desc nulls last, e.id desc
                               )
                         where rownum = 1;
                    end if;
                exception
                    when no_data_found then
                        l_label := nvl(l_raw, 'Unassigned Employee');
                end;
            when 'ROLE' then
                begin
                    select role_name || ' (' || role_code || ')'
                      into l_label
                      from df_role
                     where role_code = upper(p_actor_id)
                       and rownum = 1;
                exception
                    when no_data_found then
                        l_label := nvl(p_actor_id, 'Unassigned Role');
                end;
            when 'DEPT_HEAD'        then l_label := 'Applicant Department Head';
            when 'ITEM_EXPERT'      then l_label := 'Item Expert';
            when 'CONCERNED_ED'     then l_label := 'Concerned ED';
            when 'DOCUMENT_CREATOR' then l_label := 'Document Creator';
            else l_label := initcap(replace(p_actor_type, '_', ' '));
        end case;
        return l_label;
    end fmt_actor_label;

    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Shared Active Employee Search JSON (queries EMPLOYEES directly; no full window sort)
    -- -------------------------------------------------------------------------
    procedure write_employee_search_json(p_term in varchar2) is
        l_term varchar2(200) := upper(trim(p_term));
    begin
        apex_json.open_array('items');
        if l_term is null then
            for r in (
                select e.id employee_id,
                       upper(e.emp_id) employee_code,
                       trim(e.f_name || ' ' || e.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       e.email, e.com_id company_id, e.branch_id unit_id,
                       e.loc_id location_id, e.dept_id department_id
                  from employees e
                  left join designations des on des.id = e.desig_id
                  left join departments dep on dep.id = e.dept_id
                 where nvl(e.status, 0) = 1
                   and rownum <= 25
            ) loop
                apex_json.open_object;
                apex_json.write('id',               r.employee_id);
                apex_json.write('code',             nvl(r.employee_code, to_char(r.employee_id)));
                apex_json.write('name',             r.employee_name);
                apex_json.write('designation_name', r.designation_name);
                apex_json.write('department_name',  r.department_name);
                apex_json.write('label',            r.employee_name || ' (' || nvl(r.employee_code, to_char(r.employee_id)) || ')' ||
                                                    case when r.designation_name is not null
                                                         then ' - ' || r.designation_name end);
                apex_json.write('email',            r.email);
                apex_json.write('company_id',       r.company_id);
                apex_json.write('unit_id',          r.unit_id);
                apex_json.write('location_id',      r.location_id);
                apex_json.write('department_id',    r.department_id);
                apex_json.close_object;
            end loop;
        else
            for r in (
                select e.id employee_id,
                       upper(e.emp_id) employee_code,
                       trim(e.f_name || ' ' || e.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       e.email, e.com_id company_id, e.branch_id unit_id,
                       e.loc_id location_id, e.dept_id department_id
                  from employees e
                  left join designations des on des.id = e.desig_id
                  left join departments dep on dep.id = e.dept_id
                 where nvl(e.status, 0) = 1
                   and (to_char(e.id) = l_term
                        or upper(e.emp_id) like '%' || l_term || '%'
                        or upper(e.f_name || ' ' || e.l_name) like '%' || l_term || '%'
                        or upper(nvl(des.designation, '')) like '%' || l_term || '%'
                        or upper(nvl(dep.dept_name, '')) like '%' || l_term || '%'
                        or upper(nvl(e.email, '')) like '%' || l_term || '%')
                 order by case when upper(e.emp_id) = l_term or to_char(e.id) = l_term then 0
                               when upper(e.emp_id) like l_term || '%' then 1
                               else 2 end,
                          e.f_name, e.l_name, e.id
                 fetch first 25 rows only
            ) loop
                apex_json.open_object;
                apex_json.write('id',               r.employee_id);
                apex_json.write('code',             nvl(r.employee_code, to_char(r.employee_id)));
                apex_json.write('name',             r.employee_name);
                apex_json.write('designation_name', r.designation_name);
                apex_json.write('department_name',  r.department_name);
                apex_json.write('label',            r.employee_name || ' (' || nvl(r.employee_code, to_char(r.employee_id)) || ')' ||
                                                    case when r.designation_name is not null
                                                         then ' - ' || r.designation_name end);
                apex_json.write('email',            r.email);
                apex_json.write('company_id',       r.company_id);
                apex_json.write('unit_id',          r.unit_id);
                apex_json.write('location_id',      r.location_id);
                apex_json.write('department_id',    r.department_id);
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;
    end write_employee_search_json;

    -- -------------------------------------------------------------------------
    -- Internal: writes selected workflow metadata + steps + conditions + linked rules
    -- -------------------------------------------------------------------------
    procedure write_workflow_steps_payload(p_workflow_id in number) is
        l_wf v_df_workflow_admin%rowtype;
    begin
        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        if p_workflow_id is null then
            apex_json.write('workflow', cast(null as varchar2));
            apex_json.open_array('steps');
            apex_json.close_array;
            apex_json.open_array('linked_rules');
            apex_json.close_array;
            apex_json.open_array('reserved_rule_steps');
            apex_json.close_array;
            return;
        end if;

        begin
            select * into l_wf
              from v_df_workflow_admin
             where workflow_id = p_workflow_id;
        exception
            when no_data_found then
                raise_application_error(-20302, 'Workflow not found: ' || p_workflow_id);
        end;

        apex_json.open_object('workflow');
        apex_json.write('workflow_id',       l_wf.workflow_id);
        apex_json.write('workflow_code',     l_wf.workflow_code);
        apex_json.write('workflow_name',     l_wf.workflow_name);
        apex_json.write('type_id',           l_wf.type_id);
        apex_json.write('type_code',         l_wf.type_code);
        apex_json.write('type_name',         l_wf.type_name);
        apex_json.write('is_purchase_yn',    l_wf.is_purchase_yn);
        apex_json.write('company_id',        l_wf.company_id);
        apex_json.write('company_code',      l_wf.company_code);
        apex_json.write('unit_id',           l_wf.unit_id);
        apex_json.write('unit_code',         l_wf.unit_code);
        apex_json.write('location_id',       l_wf.location_id);
        apex_json.write('location_code',     l_wf.location_code);
        apex_json.write('department_id',     l_wf.department_id);
        apex_json.write('department_code',   l_wf.department_code);
        apex_json.write('version_no',        l_wf.version_no);
        apex_json.write('priority_no',       l_wf.priority_no);
        apex_json.write('active_yn',         l_wf.active_yn);
        apex_json.write('effective_status',  l_wf.effective_status);
        apex_json.write('scope_specificity', l_wf.scope_specificity);
        apex_json.write('scope_summary',     l_wf.scope_summary);
        apex_json.write('document_count',    l_wf.document_count);
        apex_json.close_object;

        -- Steps with nested conditions
        apex_json.open_array('steps');
        for s in (
            select step_id, step_no, step_name, step_type, actor_type, actor_id, actor_emp_id,
                   action_required, mandatory_yn, can_review_yn, can_return_yn,
                   can_reject_yn, active_yn,
                   (select count(*)
                      from df_document_route dr
                     where dr.source_type = 'WORKFLOW_STEP'
                       and dr.source_id = ws.step_id) tx_usage_count
              from df_workflow_step ws
             where workflow_id = p_workflow_id
             order by step_no, step_id
        ) loop
            declare
                l_eff_actor varchar2(60) := case when s.actor_type = 'EMPLOYEE'
                    then coalesce(to_char(s.actor_emp_id), s.actor_id)
                    else s.actor_id end;
            begin
                apex_json.open_object;
                apex_json.write('step_id',         s.step_id);
                apex_json.write('step_no',         s.step_no);
                apex_json.write('step_name',       s.step_name);
                apex_json.write('step_type',       s.step_type);
                apex_json.write('actor_type',      s.actor_type);
                apex_json.write('actor_id',        l_eff_actor);
                apex_json.write('actor_emp_id',    s.actor_emp_id);
                apex_json.write('actor_label',     fmt_actor_label(s.actor_type, l_eff_actor));
                apex_json.write('action_required', s.action_required);
                apex_json.write('mandatory_yn',    s.mandatory_yn);
                apex_json.write('can_review_yn',   s.can_review_yn);
                apex_json.write('can_return_yn',   s.can_return_yn);
                apex_json.write('can_reject_yn',   s.can_reject_yn);
                apex_json.write('active_yn',       s.active_yn);
                apex_json.write('tx_usage_count',  s.tx_usage_count);
                apex_json.write('can_delete_yn',   case when s.tx_usage_count = 0 then 'Y' else 'N' end);

                apex_json.open_array('conditions');
                for c in (
                    select condition_id, condition_no, field_name, operator_code,
                           value1, value2, active_yn
                      from df_workflow_condition
                     where step_id = s.step_id
                     order by condition_no, condition_id
                ) loop
                    apex_json.open_object;
                    apex_json.write('condition_id',  c.condition_id);
                    apex_json.write('condition_no',  c.condition_no);
                    apex_json.write('field_name',    c.field_name);
                    apex_json.write('operator_code', c.operator_code);
                    apex_json.write('value1',        c.value1);
                    apex_json.write('value2',        c.value2);
                    apex_json.write('active_yn',     c.active_yn);
                    apex_json.close_object;
                end loop;
                apex_json.close_array;

                apex_json.close_object;
            end;
        end loop;
        apex_json.close_array;

        -- Linked approval policies (read-only context + step collision awareness)
        apex_json.open_array('linked_rules');
        for r in (
            select rule_id, rule_name, effective_status, scope_summary,
                   active_step_count, min_amount, max_amount
              from v_df_approval_rule_admin
             where workflow_id = p_workflow_id
             order by active_yn desc, scope_specificity desc, priority_no, rule_id
        ) loop
            apex_json.open_object;
            apex_json.write('rule_id',           r.rule_id);
            apex_json.write('rule_name',         r.rule_name);
            apex_json.write('effective_status',  r.effective_status);
            apex_json.write('scope_summary',     r.scope_summary);
            apex_json.write('active_step_count', r.active_step_count);
            apex_json.write('edit_url',
                apex_page.get_url(p_page => 108, p_items => 'P108_RULE_ID',
                                  p_values => to_char(r.rule_id)));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Reserved active approval rule step numbers on this workflow
        apex_json.open_array('reserved_rule_steps');
        for rs in (
            select distinct s.step_no, s.step_name, r.rule_name
              from df_approval_rule_step s
              join df_approval_rule r on r.rule_id = s.rule_id
             where r.workflow_id = p_workflow_id
               and r.active_yn = 'Y'
               and s.active_yn = 'Y'
             order by s.step_no
        ) loop
            apex_json.open_object;
            apex_json.write('step_no',   rs.step_no);
            apex_json.write('step_name', rs.step_name);
            apex_json.write('rule_name', rs.rule_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_workflow_steps_payload;

    procedure write_workflow_steps_json(p_workflow_id in number) is
    begin
        write_workflow_steps_payload(p_workflow_id);
    end write_workflow_steps_json;

    -- -------------------------------------------------------------------------
    -- Page 111 Bootstrap JSON
    -- -------------------------------------------------------------------------
    function get_p111_bootstrap_json(p_workflow_id in number default null) return clob is
        l_selected_wf number := p_workflow_id;
        l_json_clob   clob;
    begin
        if l_selected_wf is null then
            begin
                select workflow_id into l_selected_wf
                  from (
                        select workflow_id
                          from v_df_workflow_admin
                         order by case effective_status
                                    when 'CURRENT'  then 1
                                    when 'FUTURE'   then 2
                                    when 'INACTIVE' then 3
                                    else 4
                                  end,
                                  type_name, workflow_name, version_no desc
                       )
                 where rownum = 1;
            exception
                when no_data_found then
                    l_selected_wf := null;
            end;
        end if;

        apex_json.initialize_clob_output;
        apex_json.open_object;

        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page106_url', apex_page.get_url(p_page => 106));
        apex_json.write('page113_url', apex_page.get_url(p_page => 113));

        -- All workflows for selector
        apex_json.open_array('workflows');
        for w in (
            select workflow_id, workflow_code, workflow_name, version_no,
                   type_id, type_code, type_name, is_purchase_yn,
                   scope_summary, effective_status, active_step_count, active_rule_count
              from v_df_workflow_admin
             order by case effective_status
                        when 'CURRENT'  then 1
                        when 'FUTURE'   then 2
                        when 'INACTIVE' then 3
                        else 4
                      end,
                      type_name, workflow_name, version_no desc
        ) loop
            apex_json.open_object;
            apex_json.write('id',                w.workflow_id);
            apex_json.write('code',              w.workflow_code);
            apex_json.write('name',              w.workflow_name);
            apex_json.write('version_no',        w.version_no);
            apex_json.write('type_id',           w.type_id);
            apex_json.write('type_code',         w.type_code);
            apex_json.write('type_name',         w.type_name);
            apex_json.write('is_purchase_yn',    w.is_purchase_yn);
            apex_json.write('scope_summary',     w.scope_summary);
            apex_json.write('effective_status',  w.effective_status);
            apex_json.write('active_step_count', w.active_step_count);
            apex_json.write('active_rule_count', w.active_rule_count);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Active roles LOV
        apex_json.open_array('roles');
        for r in (
            select role_code, role_name
              from df_role
             where active_yn = 'Y'
             order by role_name
        ) loop
            apex_json.open_object;
            apex_json.write('code',  r.role_code);
            apex_json.write('name',  r.role_name);
            apex_json.write('label', r.role_name || ' (' || r.role_code || ')');
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Currently selected workflow detail
        write_workflow_steps_payload(l_selected_wf);

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    end get_p111_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Page 111 Atomic Save: Steps + Nested Conditions for one Workflow
    -- -------------------------------------------------------------------------
    procedure save_workflow_steps_json(
        p_payload     in  clob,
        p_workflow_id out number
    ) is
        l_root         json_object_t;
        l_steps_arr    json_array_t;
        l_conds_arr    json_array_t;
        l_st           json_object_t;
        l_cd           json_object_t;

        l_wf_id        number;
        l_wf_exists    number;
        l_step_id      number;
        l_step_no      number;
        l_step_name    varchar2(150);
        l_step_type    varchar2(20);
        l_actor_type   varchar2(30);
        l_actor_id     varchar2(60);
        l_actor_emp_id number;
        l_action_req   varchar2(20);
        l_mandatory    varchar2(1);
        l_can_rev      varchar2(1);
        l_can_ret      varchar2(1);
        l_can_rej      varchar2(1);
        l_active_yn    varchar2(1);

        l_cond_id      number;
        l_cond_no      number;
        l_field_name   varchar2(30);
        l_op_code      varchar2(10);
        l_val1         varchar2(4000);
        l_val2         varchar2(4000);
        l_cond_active  varchar2(1);
        l_num_check    number;
        l_valid_cnt    number;
        l_tx_cnt       number;
        l_collision    varchar2(400);

        type t_num_set is table of boolean index by pls_integer;
        l_seen_nos     t_num_set;
        l_kept_ids     t_num_set;
        l_kept_cids    t_num_set;
        l_kept_count   pls_integer := 0;
    begin
        savepoint sp_save_wf_steps;

        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20310, 'Empty workflow steps payload.');
        end if;

        l_root  := json_object_t.parse(p_payload);
        l_wf_id := json_num(l_root, 'workflow_id', 'Workflow');
        if l_wf_id is null then
            raise_application_error(-20311, 'Workflow is required.');
        end if;

        select count(*) into l_wf_exists from df_workflow where workflow_id = l_wf_id;
        if l_wf_exists = 0 then
            raise_application_error(-20312, 'Selected workflow does not exist.');
        end if;

        -- Lock parent workflow row during atomic update
        select workflow_id into l_wf_id from df_workflow where workflow_id = l_wf_id for update;

        -- Offset existing step numbers temporarily to allow seamless reordering
        update df_workflow_step
           set step_no = step_no + 10000000
         where workflow_id = l_wf_id;

        if l_root.has('steps') and not l_root.get('steps').is_null then
            l_steps_arr := l_root.get_array('steps');

            for i in 0 .. l_steps_arr.get_size - 1 loop
                l_st         := treat(l_steps_arr.get(i) as json_object_t);
                l_step_id    := json_num(l_st, 'step_id', 'Step ID');
                l_step_no    := json_num(l_st, 'step_no', 'Step Number (row ' || (i + 1) || ')');
                l_step_name  := substr(json_str(l_st, 'step_name'), 1, 150);
                l_step_type  := upper(nvl(json_str(l_st, 'step_type'), 'RECOMMEND'));
                l_actor_type := upper(json_str(l_st, 'actor_type'));
                l_actor_id   := upper(json_str(l_st, 'actor_id'));
                l_action_req := upper(nvl(json_str(l_st, 'action_required'), 'FORWARD'));
                l_mandatory  := case when upper(nvl(json_str(l_st, 'mandatory_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_rev    := case when upper(nvl(json_str(l_st, 'can_review_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_ret    := case when upper(nvl(json_str(l_st, 'can_return_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_rej    := case when upper(nvl(json_str(l_st, 'can_reject_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_active_yn  := case when upper(nvl(json_str(l_st, 'active_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;

                if l_step_no is null or l_step_no <= 0 or l_step_no <> trunc(l_step_no) then
                    raise_application_error(-20313, 'Row ' || (i + 1) || ': Step Number must be a positive whole number.');
                end if;
                if l_seen_nos.exists(l_step_no) then
                    raise_application_error(-20314, 'Duplicate Step Number ' || l_step_no || ' in workflow steps.');
                end if;
                l_seen_nos(l_step_no) := true;

                if l_step_name is null then
                    raise_application_error(-20315, 'Step ' || l_step_no || ': Step Name is required.');
                end if;
                if l_step_type not in ('REVIEW','RECOMMEND','CHECK','APPROVAL','FINAL_APPROVAL') then
                    raise_application_error(-20316, 'Step ' || l_step_no || ': Invalid Step Type.');
                end if;
                if l_actor_type not in ('EMPLOYEE','ROLE','DEPT_HEAD','ITEM_EXPERT','CONCERNED_ED','DOCUMENT_CREATOR') then
                    raise_application_error(-20317, 'Step ' || l_step_no || ': Invalid Actor Type.');
                end if;
                if l_action_req not in ('FORWARD','RECOMMEND','APPROVE') then
                    raise_application_error(-20318, 'Step ' || l_step_no || ': Action Required must be FORWARD, RECOMMEND, or APPROVE.');
                end if;

                l_actor_emp_id := null;
                if l_actor_type in ('EMPLOYEE', 'ROLE') then
                    if l_actor_type = 'ROLE' then
                        if l_actor_id is null then
                            raise_application_error(-20319, 'Step ' || l_step_no || ': ROLE requires selecting an Actor.');
                        end if;
                        select count(*) into l_valid_cnt from df_role where upper(role_code) = l_actor_id;
                        if l_valid_cnt = 0 then
                            raise_application_error(-20320, 'Step ' || l_step_no || ': Role "' || l_actor_id || '" does not exist.');
                        end if;
                    else
                        l_actor_emp_id := json_num(l_st, 'actor_emp_id', 'Step ' || l_step_no || ' Employee ID');
                        if l_actor_emp_id is null and l_actor_id is not null then
                            if regexp_like(l_actor_id, '^\d+$') then
                                l_actor_emp_id := to_number(l_actor_id);
                            else
                                begin
                                    select e.id into l_actor_emp_id
                                      from employees e
                                     where upper(e.emp_id) = upper(l_actor_id)
                                       and nvl(e.status, 0) = 1
                                       and rownum = 1;
                                exception
                                    when no_data_found then
                                        l_actor_emp_id := null;
                                end;
                            end if;
                        end if;
                        if l_actor_emp_id is null then
                            raise_application_error(-20319, 'Step ' || l_step_no || ': EMPLOYEE requires selecting an active Employee.');
                        end if;
                        select count(*) into l_valid_cnt
                          from employees
                         where id = l_actor_emp_id
                           and nvl(status, 0) = 1;
                        if l_valid_cnt = 0 then
                            raise_application_error(-20321, 'Step ' || l_step_no || ': Employee ID "' || l_actor_emp_id || '" is not active.');
                        end if;
                        l_actor_id := to_char(l_actor_emp_id);
                    end if;
                else
                    l_actor_id := null;
                    l_actor_emp_id := null;
                end if;

                if l_step_id is not null then
                    update df_workflow_step
                       set step_no         = l_step_no,
                           step_name       = l_step_name,
                           step_type       = l_step_type,
                           actor_type      = l_actor_type,
                           actor_id        = l_actor_id,
                           actor_emp_id    = l_actor_emp_id,
                           action_required = l_action_req,
                           mandatory_yn    = l_mandatory,
                           can_review_yn   = l_can_rev,
                           can_return_yn   = l_can_ret,
                           can_reject_yn   = l_can_rej,
                           active_yn       = l_active_yn
                     where step_id     = l_step_id
                       and workflow_id = l_wf_id;

                    if sql%rowcount = 0 then
                        l_step_id := null;
                    end if;
                end if;

                if l_step_id is null then
                    insert into df_workflow_step(
                        workflow_id, step_no, step_name, step_type, actor_type, actor_id, actor_emp_id,
                        action_required, mandatory_yn, can_review_yn, can_return_yn,
                        can_reject_yn, active_yn)
                    values (
                        l_wf_id, l_step_no, l_step_name, l_step_type, l_actor_type, l_actor_id, l_actor_emp_id,
                        l_action_req, l_mandatory, l_can_rev, l_can_ret,
                        l_can_rej, l_active_yn)
                    returning step_id into l_step_id;
                end if;

                l_kept_ids(l_step_id) := true;
                l_kept_count := l_kept_count + 1;

                -- Upsert step conditions cleanly (preserve existing IDs; Super Admin only for deleting saved conditions)
                l_kept_cids.delete;
                update df_workflow_condition
                   set condition_no = condition_no + 10000000
                 where step_id = l_step_id;

                if l_st.has('conditions') and not l_st.get('conditions').is_null then
                    l_conds_arr := l_st.get_array('conditions');
                    for j in 0 .. l_conds_arr.get_size - 1 loop
                        l_cd          := treat(l_conds_arr.get(j) as json_object_t);
                        l_cond_id     := json_num(l_cd, 'condition_id', 'Condition ID');
                        l_cond_no     := (j + 1) * 10;
                        l_field_name  := upper(json_str(l_cd, 'field_name'));
                        l_op_code     := upper(json_str(l_cd, 'operator_code'));
                        l_val1        := json_str(l_cd, 'value1');
                        l_val2        := json_str(l_cd, 'value2');
                        l_cond_active := case when upper(nvl(json_str(l_cd, 'active_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;

                        if l_field_name not in (
                            'TYPE_ID','COMPANY_ID','UNIT_ID','LOCATION_ID','DEPARTMENT_ID',
                            'COMPANY_CODE','UNIT_CODE','LOCATION_CODE','DEPARTMENT_CODE',
                            'TOTAL_AMOUNT','ITEM_ID') then
                            raise_application_error(-20322,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': Unsupported field "' || l_field_name || '".');
                        end if;
                        if l_op_code not in ('=','<>','>','>=','<','<=','BETWEEN','IN') then
                            raise_application_error(-20323,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': Unsupported operator "' || l_op_code || '".');
                        end if;
                        if l_val1 is null then
                            raise_application_error(-20324,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': Value 1 is required.');
                        end if;
                        if l_op_code = 'BETWEEN' and l_val2 is null then
                            raise_application_error(-20325,
                                'Step ' || l_step_no || ' Condition #' || (j + 1) || ': BETWEEN requires Value 2.');
                        end if;
                        if l_op_code <> 'BETWEEN' then
                            l_val2 := null;
                        end if;

                        -- Validate numeric fields when not using IN
                        if l_field_name in ('TYPE_ID','COMPANY_ID','UNIT_ID','LOCATION_ID','DEPARTMENT_ID','TOTAL_AMOUNT','ITEM_ID')
                           and l_op_code <> 'IN' then
                            begin
                                l_num_check := to_number(replace(l_val1, ',', ''));
                                if l_op_code = 'BETWEEN' then
                                    l_num_check := to_number(replace(l_val2, ',', ''));
                                end if;
                            exception
                                when value_error then
                                    raise_application_error(-20326,
                                        'Step ' || l_step_no || ' Condition #' || (j + 1) ||
                                        ': Numeric value required for ' || l_field_name || '.');
                            end;
                        end if;

                        if l_cond_id is not null then
                            update df_workflow_condition
                               set condition_no  = l_cond_no,
                                   field_name    = l_field_name,
                                   operator_code = l_op_code,
                                   value1        = l_val1,
                                   value2        = l_val2,
                                   active_yn     = l_cond_active
                             where condition_id = l_cond_id
                               and step_id      = l_step_id;
                            if sql%rowcount = 0 then
                                l_cond_id := null;
                            end if;
                        end if;

                        if l_cond_id is null then
                            insert into df_workflow_condition(
                                step_id, condition_no, field_name, operator_code,
                                value1, value2, active_yn)
                            values (
                                l_step_id, l_cond_no, l_field_name, l_op_code,
                                l_val1, l_val2, l_cond_active)
                            returning condition_id into l_cond_id;
                        end if;

                        l_kept_cids(l_cond_id) := true;
                    end loop;
                end if;

                for rem_c in (
                    select condition_id
                      from df_workflow_condition
                     where step_id = l_step_id
                ) loop
                    if not l_kept_cids.exists(rem_c.condition_id) then
                        pkg_df_security.assert_super_admin(p_action => 'delete saved workflow step conditions');
                        select count(*)
                          into l_tx_cnt
                          from df_document_route dr
                         where dr.source_type = 'WORKFLOW_STEP'
                           and dr.source_id = l_step_id;
                        if l_tx_cnt > 0 then
                            raise_application_error(-20328,
                                'Cannot delete condition on step "' || l_step_name || '" because ' || l_tx_cnt ||
                                ' document route transaction(s) reference this step. Uncheck On (Active) instead.');
                        end if;
                        delete from df_workflow_condition where condition_id = rem_c.condition_id;
                    end if;
                end loop;
            end loop;
        end if;

        -- Delete steps removed by the user (Super Admin only, and only if no route transactions exist)
        for rem in (
            select step_id, step_name
              from df_workflow_step
             where workflow_id = l_wf_id
        ) loop
            if not l_kept_ids.exists(rem.step_id) then
                pkg_df_security.assert_super_admin(p_action => 'delete saved workflow steps');
                select count(*)
                  into l_tx_cnt
                  from df_document_route dr
                 where dr.source_type = 'WORKFLOW_STEP'
                   and dr.source_id = rem.step_id;
                if l_tx_cnt > 0 then
                    raise_application_error(-20329,
                        'Cannot delete workflow step "' || rem.step_name || '" because ' || l_tx_cnt ||
                        ' document route transaction(s) reference it. Uncheck Active instead.');
                end if;
                delete from df_workflow_condition where step_id = rem.step_id;
                delete from df_workflow_step where step_id = rem.step_id;
            end if;
        end loop;

        -- Validate no step number collisions with active linked approval rule steps
        select listagg(to_char(ws.step_no), ', ') within group (order by ws.step_no)
          into l_collision
          from df_workflow_step ws
          join df_approval_rule r on r.workflow_id = ws.workflow_id and r.active_yn = 'Y'
          join df_approval_rule_step rs on rs.rule_id = r.rule_id and rs.active_yn = 'Y'
                                        and rs.step_no = ws.step_no
         where ws.workflow_id = l_wf_id
           and ws.active_yn = 'Y';

        if l_collision is not null then
            raise_application_error(-20327,
                'Step number(s) ' || l_collision ||
                ' conflict with active Approval Policy ladder steps. Use lower numbers (e.g. 10, 20, 30) for workflow steps.');
        end if;

        p_workflow_id := l_wf_id;
    exception
        when others then
            rollback to sp_save_wf_steps;
            raise;
    end save_workflow_steps_json;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Single Workflow Step (Only When No Route Transactions Exist)
    -- -------------------------------------------------------------------------
    procedure delete_workflow_step(
        p_step_id in number,
        p_emp_id  in number default null
    ) is
        l_step_name df_workflow_step.step_name%type;
        l_tx_cnt    number;
        l_started   boolean := false;
    begin
        savepoint sp_del_wf_step;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete workflow steps');
        l_started := true;

        begin
            select step_name
              into l_step_name
              from df_workflow_step
             where step_id = p_step_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20333, 'Workflow step not found: ' || p_step_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
         where dr.source_type = 'WORKFLOW_STEP'
           and dr.source_id = p_step_id;

        if l_tx_cnt > 0 then
            raise_application_error(-20329,
                'Cannot delete workflow step "' || l_step_name || '" because ' || l_tx_cnt ||
                ' document route transaction(s) reference it. Deactivate it instead.');
        end if;

        delete from df_workflow_condition where step_id = p_step_id;
        delete from df_workflow_step where step_id = p_step_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_del_wf_step;
            raise;
    end delete_workflow_step;

    -- -------------------------------------------------------------------------
    -- Page 113 Bootstrap JSON (Fast Single-Pass Implementation)
    -- Avoids V_DF_EMPLOYEE window sorts and per-row PL/SQL calls so Page 113
    -- loads in milliseconds even on large HR EMPLOYEES tables.
    -- -------------------------------------------------------------------------
    function get_p113_bootstrap_json return clob is
        l_json_clob clob;
        l_cur_emp   number;

        l_def_id    number;
        l_def_code  varchar2(30);
        l_def_name  varchar2(200);
        l_def_com   number;
        l_def_unit  number;
        l_def_loc   number;
        l_def_dept  number;
    begin
        -- Resolve default creator ONCE using direct EMPLOYEES.ID primary key lookup
        l_cur_emp := pkg_df_security.current_emp_id;
        if l_cur_emp is not null then
            begin
                select e.id, upper(e.emp_id), trim(e.f_name || ' ' || e.l_name),
                       e.com_id, e.branch_id, e.loc_id, e.dept_id
                  into l_def_id, l_def_code, l_def_name, l_def_com, l_def_unit, l_def_loc, l_def_dept
                  from employees e
                 where e.id = l_cur_emp
                   and nvl(e.status, 0) = 1;
            exception
                when no_data_found then l_def_id := null;
            end;
        end if;
        if l_def_id is null then
            begin
                select e.id, upper(e.emp_id), trim(e.f_name || ' ' || e.l_name),
                       e.com_id, e.branch_id, e.loc_id, e.dept_id
                  into l_def_id, l_def_code, l_def_name, l_def_com, l_def_unit, l_def_loc, l_def_dept
                  from employees e
                 where nvl(e.status, 0) = 1
                   and rownum = 1;
            exception
                when no_data_found then null;
            end;
        end if;

        apex_json.initialize_clob_output;
        apex_json.open_object;

        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page111_url', apex_page.get_url(p_page => 111));
        apex_json.write('page106_url', apex_page.get_url(p_page => 106));
        apex_json.write('page105_url', apex_page.get_url(p_page => 105));
        apex_json.write('page103_url', apex_page.get_url(p_page => 103));

        -- Active Document Types
        apex_json.open_array('doc_types');
        for d in (
            select type_id, type_code, type_name, is_purchase_yn, number_prefix
              from df_document_type
             where active_yn = 'Y'
             order by case when is_purchase_yn = 'Y' then 0 else 1 end, type_name
        ) loop
            apex_json.open_object;
            apex_json.write('id',             d.type_id);
            apex_json.write('code',           d.type_code);
            apex_json.write('name',           d.type_name);
            apex_json.write('is_purchase_yn', d.is_purchase_yn);
            apex_json.write('prefix',         d.number_prefix);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Active Items (capped cleanly for fast dropdown paint)
        apex_json.open_array('items');
        for i in (
            select item_id, item_code, item_name, company_code
              from df_item
             where active_yn = 'Y'
             order by item_name, item_code
             fetch first 500 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('id',    i.item_id);
            apex_json.write('code',  i.item_code);
            apex_json.write('name',  i.item_name);
            apex_json.write('label', i.item_name || ' (' || i.item_code || ')' ||
                case when i.company_code is not null then ' - ' || i.company_code end);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs sourced directly from COMPANY, BRANCH_DEPO, and DEPARTMENTS
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  c.company_code);
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('units');
        for u in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    u.branch_depo_id);
            apex_json.write('code',  u.branch_code);
            apex_json.write('label', u.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  l.branch_code);
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('departments');
        for d in (
            select department_id, department_name, display_label
              from v_df_department
             order by display_label, department_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    d.department_id);
            apex_json.write('code',  d.department_name);
            apex_json.write('label', d.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Saved Draft / Returned documents
        apex_json.open_array('drafts');
        for doc in (
            select d.document_id, d.document_no, d.subject, d.current_status,
                   dt.type_name, dt.is_purchase_yn, d.creator_emp_id,
                   upper(ce.emp_id) creator_emp_code,
                   d.total_amount, d.currency_code
              from df_document d
              join df_document_type dt on dt.type_id = d.type_id
              left join employees ce on ce.id = d.creator_emp_id
             where d.current_status in ('DRAFT', 'RETURNED')
             order by d.document_id desc
             fetch first 50 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('document_id',      doc.document_id);
            apex_json.write('document_no',      doc.document_no);
            apex_json.write('subject',          doc.subject);
            apex_json.write('status',           doc.current_status);
            apex_json.write('type_name',        doc.type_name);
            apex_json.write('is_purchase_yn',   doc.is_purchase_yn);
            apex_json.write('creator_emp_id',   doc.creator_emp_id);
            apex_json.write('creator_emp_code', doc.creator_emp_code);
            apex_json.write('total_amount',     doc.total_amount);
            apex_json.write('label', '#' || doc.document_id || ' - ' || doc.subject ||
                ' [' || doc.type_name || ' / ' || doc.current_status || ']');
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_object('default_creator');
        if l_def_id is not null then
            apex_json.write('id',            l_def_id);
            apex_json.write('code',          nvl(l_def_code, to_char(l_def_id)));
            apex_json.write('label',         l_def_name || ' (' || nvl(l_def_code, to_char(l_def_id)) || ')');
            apex_json.write('company_id',    l_def_com);
            apex_json.write('unit_id',       l_def_unit);
            apex_json.write('location_id',   l_def_loc);
            apex_json.write('department_id', l_def_dept);
        end if;
        apex_json.close_object;

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    end get_p113_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Page 113 Live Route Simulation (Mode A: Saved Draft | Mode B: What-If Scenario)
    -- Executes the REAL PKG_DF_RULE + PKG_DF_ACTOR engine inside SAVEPOINT + ROLLBACK.
    -- -------------------------------------------------------------------------
    procedure simulate_route_json(p_payload in clob) is
        l_root          json_object_t;
        l_mode          varchar2(20);
        l_doc_id        number;
        l_type_id       number;
        l_creator_raw   varchar2(60);
        l_creator_emp   number;
        l_company_id    number;
        l_unit_id       number;
        l_location_id   number;
        l_dept_id       number;
        l_company_code  varchar2(30);
        l_location_code varchar2(30);
        l_item_id       number;
        l_amount        number;
        l_is_purchase   varchar2(1);
        l_type_name     varchar2(120);
        l_doc_no_prev   varchar2(120);

        l_wf_id         number;
        l_wf_err        varchar2(1000);
        l_wf_rec        v_df_workflow_admin%rowtype;
        l_rule_id       number;
        l_rule_rec      v_df_approval_rule_admin%rowtype;

        type t_sim_step is record (
            step_no             number,
            source_type         varchar2(20),
            step_name           varchar2(150),
            step_type           varchar2(20),
            action_required     varchar2(20),
            actor_type          varchar2(30),
            actor_id            varchar2(60),
            approval_limit      number,
            condition_summary   varchar2(1000),
            eval_status         varchar2(20), -- INCLUDED, SKIPPED, ERROR
            eval_reason         varchar2(1000),
            resolved_emp_id     number,
            resolved_emp_code   varchar2(30),
            resolved_emp_name   varchar2(200),
            resolved_role       varchar2(120),
            delegated_from      number,
            delegated_from_code varchar2(30),
            delegated_name      varchar2(200),
            is_final_yn         varchar2(1)
        );
        type t_sim_tab is table of t_sim_step index by pls_integer;
        l_steps         t_sim_tab;
        l_cnt           pls_integer := 0;
        l_inc_cnt       pls_integer := 0;
        l_skip_cnt      pls_integer := 0;
        l_err_cnt       pls_integer := 0;
        l_last_inc_idx  pls_integer := 0;

        type t_emp_seen is table of boolean index by pls_integer;
        l_seen_emps     t_emp_seen;

        l_cond_ok       varchar2(1);
        l_cond_text     varchar2(1000);
        l_emp_id        number;
        l_emp_code      varchar2(30);
        l_role_id       number;
        l_del_from      number;
        l_del_code      varchar2(30);
        l_emp_name      varchar2(200);
        l_del_name      varchar2(200);
        l_role_name     varchar2(120);
        l_doc_creator   number;
        l_doc_creator_cd varchar2(30);
        l_doc_creator_nm varchar2(200);
        l_doc_amount    number;

        procedure lookup_emp_info(p_id in number, p_code out varchar2, p_name out varchar2) is
        begin
            if p_id is null then
                p_code := null;
                p_name := null;
                return;
            end if;
            select upper(e.emp_id), trim(e.f_name || ' ' || e.l_name)
              into p_code, p_name
              from employees e
             where e.id = p_id;
            p_code := nvl(p_code, to_char(p_id));
            p_name := nvl(p_name, p_code);
        exception
            when no_data_found then
                p_code := to_char(p_id);
                p_name := to_char(p_id);
        end;

        procedure lookup_role_name(p_rid in number, p_name out varchar2) is
        begin
            if p_rid is null then
                p_name := null;
                return;
            end if;
            select role_name into p_name from df_role where role_id = p_rid;
        exception
            when no_data_found then p_name := null;
        end;

        procedure evaluate_candidate(
            p_step_no        number,
            p_source_type    varchar2,
            p_step_name      varchar2,
            p_step_type      varchar2,
            p_action_req     varchar2,
            p_actor_type     varchar2,
            p_actor_id       varchar2,
            p_approval_limit number,
            p_cond_summary   varchar2,
            p_cond_ok        varchar2
        ) is
            l_rec t_sim_step;
        begin
            l_rec.step_no           := p_step_no;
            l_rec.source_type       := p_source_type;
            l_rec.step_name         := p_step_name;
            l_rec.step_type         := p_step_type;
            l_rec.action_required   := p_action_req;
            l_rec.actor_type        := p_actor_type;
            l_rec.actor_id          := p_actor_id;
            l_rec.approval_limit    := p_approval_limit;
            l_rec.condition_summary := p_cond_summary;
            l_rec.is_final_yn       := 'N';

            if p_cond_ok = 'N' then
                l_rec.eval_status := 'SKIPPED';
                l_rec.eval_reason := 'Step condition(s) did not match this document.';
                l_skip_cnt := l_skip_cnt + 1;
            else
                begin
                    l_emp_id := pkg_df_actor.resolve_actor(
                        p_actor_type            => p_actor_type,
                        p_actor_id              => p_actor_id,
                        p_document_id           => l_doc_id,
                        p_role_id               => l_role_id,
                        p_delegated_from_emp_id => l_del_from);
                    lookup_emp_info(l_emp_id, l_emp_code, l_emp_name);
                    lookup_emp_info(l_del_from, l_del_code, l_del_name);
                    lookup_role_name(l_role_id, l_role_name);

                    l_rec.resolved_emp_id     := l_emp_id;
                    l_rec.resolved_emp_code   := l_emp_code;
                    l_rec.resolved_emp_name   := l_emp_name;
                    l_rec.resolved_role       := l_role_name;
                    l_rec.delegated_from      := l_del_from;
                    l_rec.delegated_from_code := l_del_code;
                    l_rec.delegated_name      := l_del_name;

                    if l_emp_id = l_doc_creator then
                        l_rec.eval_status := 'SKIPPED';
                        l_rec.eval_reason := 'Resolved actor is the document creator (creator cannot approve own document).';
                        l_skip_cnt := l_skip_cnt + 1;
                    elsif l_seen_emps.exists(l_emp_id) then
                        l_rec.eval_status := 'SKIPPED';
                        l_rec.eval_reason := 'Duplicate approver (' || l_emp_code || ') already included in an earlier step.';
                        l_skip_cnt := l_skip_cnt + 1;
                    else
                        l_rec.eval_status := 'INCLUDED';
                        l_rec.eval_reason := case
                            when l_del_from is not null then
                                'Delegated from ' || nvl(l_del_name, l_del_code) || ' (' || l_del_code || ').'
                            else
                                'Active route step.'
                        end;
                        l_seen_emps(l_emp_id) := true;
                        l_inc_cnt := l_inc_cnt + 1;
                        l_last_inc_idx := l_cnt + 1;
                    end if;
                exception
                    when others then
                        l_rec.eval_status := 'ERROR';
                        l_rec.eval_reason := regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', '');
                        l_err_cnt := l_err_cnt + 1;
                end;
            end if;

            l_cnt := l_cnt + 1;
            l_steps(l_cnt) := l_rec;
        end evaluate_candidate;
    begin
        savepoint sp_sim_route;

        l_root := json_object_t.parse(p_payload);
        l_mode := upper(nvl(json_str(l_root, 'mode'), 'SCENARIO'));

        if l_mode = 'DRAFT' then
            l_doc_id := json_num(l_root, 'document_id', 'Draft Document');
            if l_doc_id is null then
                raise_application_error(-20330, 'Select a saved draft document to preview.');
            end if;
            select d.type_id, d.creator_emp_id, nvl(d.total_amount, 0),
                   d.company_id, d.location_id, d.company_code, d.location_code,
                   dt.is_purchase_yn, dt.type_name
              into l_type_id, l_doc_creator, l_doc_amount,
                   l_company_id, l_location_id, l_company_code, l_location_code,
                   l_is_purchase, l_type_name
              from df_document d
              join df_document_type dt on dt.type_id = d.type_id
             where d.document_id = l_doc_id;
        else
            l_type_id       := json_num(l_root, 'type_id', 'Document Type');
            l_creator_raw   := trim(json_str(l_root, 'creator_emp_id'));
            if l_creator_raw is not null then
                if regexp_like(l_creator_raw, '^\d+$') then
                    l_creator_emp := to_number(l_creator_raw);
                else
                    begin
                        select e.id into l_creator_emp
                          from employees e
                         where upper(e.emp_id) = upper(l_creator_raw)
                           and nvl(e.status, 0) = 1
                           and rownum = 1;
                    exception
                        when no_data_found then
                            raise_application_error(-20332, 'Active applicant employee not found: ' || l_creator_raw);
                    end;
                end if;
            end if;
            l_company_id    := json_num(l_root, 'company_id', 'Company');
            l_unit_id       := json_num(l_root, 'unit_id', 'Unit');
            l_location_id   := json_num(l_root, 'location_id', 'Location');
            l_dept_id       := json_num(l_root, 'department_id', 'Department');
            l_company_code  := upper(json_str(l_root, 'company_code'));
            l_location_code := upper(json_str(l_root, 'location_code'));
            l_item_id       := json_num(l_root, 'item_id', 'Item');
            l_amount        := nvl(json_num(l_root, 'total_amount', 'Approx. Amount'), 0);

            if l_type_id is null then
                raise_application_error(-20331, 'Document Type is required.');
            end if;
            if l_creator_emp is null then
                raise_application_error(-20332, 'Applicant / Creator Employee is required.');
            end if;

            select is_purchase_yn, type_name
              into l_is_purchase, l_type_name
              from df_document_type
             where type_id = l_type_id;

            pkg_df_document.create_document(
                p_type_id         => l_type_id,
                p_subject         => 'Route Simulation Preview',
                p_body_clob       => to_clob('Temporary rolled-back simulation.'),
                p_creator_emp_id  => l_creator_emp,
                p_department_id   => l_dept_id,
                p_unit_id         => l_unit_id,
                p_company_id      => l_company_id,
                p_location_id     => l_location_id,
                p_company_code    => l_company_code,
                p_location_code   => l_location_code,
                p_total_amount    => l_amount,
                p_document_id     => l_doc_id);

            if l_is_purchase = 'Y' and l_item_id is not null then
                pkg_df_document.save_purchase(
                    p_document_id     => l_doc_id,
                    p_emp_id          => l_creator_emp,
                    p_primary_item_id => l_item_id,
                    p_purchase_type   => 'PRE_PROCUREMENT',
                    p_total_amount    => l_amount,
                    p_currency_code   => 'BDT');
            end if;

            select creator_emp_id, nvl(total_amount, 0),
                   company_id, location_id, company_code, location_code
              into l_doc_creator, l_doc_amount,
                   l_company_id, l_location_id, l_company_code, l_location_code
              from df_document
             where document_id = l_doc_id;
        end if;

        lookup_emp_info(l_doc_creator, l_doc_creator_cd, l_doc_creator_nm);

        -- Preview Document Number (rolled back at end)
        begin
            l_doc_no_prev := pkg_df_document.generate_document_no(
                p_type_id       => l_type_id,
                p_company_id    => l_company_id,
                p_location_id   => l_location_id,
                p_company_code  => l_company_code,
                p_location_code => l_location_code);
        exception
            when others then
                l_doc_no_prev := 'Not configured (' || regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', '') || ')';
        end;

        -- Resolve matching Workflow
        begin
            l_wf_id := pkg_df_rule.find_workflow(l_doc_id);
            select * into l_wf_rec from v_df_workflow_admin where workflow_id = l_wf_id;
        exception
            when others then
                l_wf_id  := null;
                l_wf_err := regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', '');
        end;

        -- Evaluate Fixed Steps + Cumulative Approval Rule Steps
        if l_wf_id is not null then
            for s in (
                select *
                  from df_workflow_step
                 where workflow_id = l_wf_id
                   and active_yn = 'Y'
                 order by step_no
            ) loop
                select listagg(
                         c.field_name || ' ' || c.operator_code || ' ' || c.value1 ||
                         case when c.operator_code = 'BETWEEN' then ' AND ' || c.value2 end,
                         ' AND ') within group (order by c.condition_no)
                  into l_cond_text
                  from df_workflow_condition c
                 where c.step_id = s.step_id
                   and c.active_yn = 'Y';

                l_cond_ok := pkg_df_rule.step_applies(s.step_id, l_doc_id);

                evaluate_candidate(
                    p_step_no        => s.step_no,
                    p_source_type    => 'WORKFLOW_STEP',
                    p_step_name      => s.step_name,
                    p_step_type      => s.step_type,
                    p_action_req     => s.action_required,
                    p_actor_type     => s.actor_type,
                    p_actor_id       => case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end,
                    p_approval_limit => null,
                    p_cond_summary   => l_cond_text,
                    p_cond_ok        => l_cond_ok);
            end loop;

            l_rule_id := pkg_df_rule.find_approval_rule(l_doc_id, l_wf_id);
            if l_rule_id is not null then
                select * into l_rule_rec from v_df_approval_rule_admin where rule_id = l_rule_id;

                for s in (
                    select *
                      from df_approval_rule_step
                     where rule_id = l_rule_id
                       and active_yn = 'Y'
                     order by step_no
                ) loop
                    evaluate_candidate(
                        p_step_no        => s.step_no,
                        p_source_type    => 'APPROVAL_RULE',
                        p_step_name      => s.step_name,
                        p_step_type      => 'APPROVAL',
                        p_action_req     => s.action_required,
                        p_actor_type     => s.actor_type,
                        p_actor_id       => case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end,
                        p_approval_limit => s.approval_limit,
                        p_cond_summary   => case
                            when s.approval_limit is null then 'Unlimited / Final Tier'
                            else 'Cumulative ceiling <= ' || to_char(s.approval_limit, 'FM999G999G999G990')
                        end,
                        p_cond_ok        => 'Y');

                    exit when s.approval_limit is null or l_doc_amount <= s.approval_limit;
                end loop;
            end if;

            if l_last_inc_idx > 0 then
                l_steps(l_last_inc_idx).is_final_yn     := 'Y';
                l_steps(l_last_inc_idx).step_type       := 'FINAL_APPROVAL';
                l_steps(l_last_inc_idx).action_required := 'APPROVE';
            end if;
        end if;

        -- Roll back temporary simulation rows BEFORE emitting response
        rollback to sp_sim_route;

        -- Emit structured JSON result
        apex_json.open_object;
        apex_json.write('ok', true);
        apex_json.write('mode', l_mode);
        apex_json.write('type_name', l_type_name);
        apex_json.write('is_purchase_yn', l_is_purchase);
        apex_json.write('creator_emp_id', l_doc_creator);
        apex_json.write('creator_emp_code', l_doc_creator_cd);
        apex_json.write('creator_emp_name', l_doc_creator_nm);
        apex_json.write('total_amount', l_doc_amount);
        apex_json.write('preview_doc_no', l_doc_no_prev);
        apex_json.write('included_count', l_inc_cnt);
        apex_json.write('skipped_count',  l_skip_cnt);
        apex_json.write('error_count',    l_err_cnt);
        apex_json.write('ready_to_submit', (l_wf_id is not null and l_inc_cnt > 0 and l_err_cnt = 0));

        if l_wf_id is not null then
            apex_json.open_object('matched_workflow');
            apex_json.write('workflow_id',       l_wf_rec.workflow_id);
            apex_json.write('workflow_code',     l_wf_rec.workflow_code);
            apex_json.write('workflow_name',     l_wf_rec.workflow_name);
            apex_json.write('version_no',        l_wf_rec.version_no);
            apex_json.write('scope_specificity', l_wf_rec.scope_specificity);
            apex_json.write('scope_summary',     l_wf_rec.scope_summary);
            apex_json.write('priority_no',       l_wf_rec.priority_no);
            apex_json.close_object;
        else
            apex_json.write('workflow_error', l_wf_err);
        end if;

        if l_rule_id is not null then
            apex_json.open_object('matched_rule');
            apex_json.write('rule_id',           l_rule_rec.rule_id);
            apex_json.write('rule_name',         l_rule_rec.rule_name);
            apex_json.write('scope_specificity', l_rule_rec.scope_specificity);
            apex_json.write('scope_summary',     l_rule_rec.scope_summary);
            apex_json.write('active_step_count', l_rule_rec.active_step_count);
            apex_json.close_object;
        end if;

        apex_json.open_array('steps');
        for i in 1 .. l_cnt loop
            apex_json.open_object;
            apex_json.write('step_no',             l_steps(i).step_no);
            apex_json.write('source_type',         l_steps(i).source_type);
            apex_json.write('step_name',           l_steps(i).step_name);
            apex_json.write('step_type',           l_steps(i).step_type);
            apex_json.write('action_required',     l_steps(i).action_required);
            apex_json.write('actor_type',          l_steps(i).actor_type);
            apex_json.write('actor_id',            l_steps(i).actor_id);
            apex_json.write('actor_label',         fmt_actor_label(l_steps(i).actor_type, l_steps(i).actor_id));
            apex_json.write('approval_limit',      l_steps(i).approval_limit);
            apex_json.write('condition_summary',   l_steps(i).condition_summary);
            apex_json.write('eval_status',         l_steps(i).eval_status);
            apex_json.write('eval_reason',         l_steps(i).eval_reason);
            apex_json.write('resolved_emp_id',     l_steps(i).resolved_emp_id);
            apex_json.write('resolved_emp_code',   l_steps(i).resolved_emp_code);
            apex_json.write('resolved_emp_name',   l_steps(i).resolved_emp_name);
            apex_json.write('resolved_role',       l_steps(i).resolved_role);
            apex_json.write('delegated_from',      l_steps(i).delegated_from);
            apex_json.write('delegated_from_code', l_steps(i).delegated_from_code);
            apex_json.write('delegated_name',      l_steps(i).delegated_name);
            apex_json.write('is_final_yn',         l_steps(i).is_final_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
    exception
        when others then
            rollback to sp_sim_route;
            raise;
    end simulate_route_json;

end pkg_df_step_preview_api;
/
