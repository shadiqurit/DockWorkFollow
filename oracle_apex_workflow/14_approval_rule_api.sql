-- =============================================================================
-- Approval Policy Data and Business Logic API (Oracle 19c / APEX 21.2)
-- Objects created:
--   1. V_DF_APPROVAL_RULE_ADMIN  (admin view with specificity, status, counts)
--   2. PKG_DF_APPROVAL_RULE_API  (pure DB validation, JSON providers, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_pages_106_108_approval_policy/p106_approval_policy_list_html.sql
--     and apex_pages_106_108_approval_policy/p108_approval_policy_entry_html.sql.
--   - AJAX callbacks live in p106_approval_policy_list_ajax.sql / p108_approval_policy_entry_ajax.sql.
--   - CSS and JS live in approval_policy.css, p106_approval_policy_list.js, and p108_approval_policy_entry.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_approval_rule_admin as
select r.rule_id,
       r.workflow_id,
       w.workflow_code,
       w.workflow_name,
       w.version_no,
       w.type_id,
       dt.type_code,
       dt.type_name,
       r.rule_name,
       r.approval_mode,
       r.company_id,
       coalesce(r.company_code, trim(co.code)) company_code,
       r.unit_id,
       coalesce(r.unit_code, trim(br.code)) unit_code,
       r.location_id,
       coalesce(r.location_code, trim(loc.code)) location_code,
       r.item_category_id,
       r.item_category_code,
       r.item_id,
       i.item_code,
       i.item_name,
       r.min_amount,
       r.max_amount,
       r.priority_no,
       r.effective_from,
       r.effective_to,
       r.active_yn,
       (case when r.item_id is not null then 16 else 0 end +
        case when r.item_category_id is not null then 8 else 0 end +
        case when r.company_id is not null then 4 else 0 end +
        case when r.location_id is not null then 2 else 0 end +
        case when r.unit_id is not null then 1 else 0 end) scope_specificity,
       case
           when r.item_id is null
            and r.item_category_id is null
            and r.company_id is null
            and r.location_id is null
            and r.unit_id is null
           then 'Global (All Scopes)'
           else ltrim(
               case when r.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), r.company_code, trim(co.name), to_char(r.company_id)) end ||
               case when r.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), r.unit_code, to_char(r.unit_id)) end ||
               case when r.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), r.location_code, to_char(r.location_id)) end ||
               case when r.item_category_id is not null
                    then ' / Cat:' || nvl(r.item_category_code, to_char(r.item_category_id)) end ||
               case when r.item_id is not null
                    then ' / Item:' || nvl(i.item_name, to_char(r.item_id)) end,
               ' /')
       end scope_summary,
       case
           when r.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < r.effective_from then 'FUTURE'
           when r.effective_to is not null and trunc(sysdate) > r.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_approval_rule_step s
         where s.rule_id = r.rule_id
           and s.active_yn = 'Y') active_step_count,
       (select count(*)
          from df_approval_rule_step s
         where s.rule_id = r.rule_id) total_step_count,
       (select count(*)
          from df_document_route dr
          join df_approval_rule_step s on s.rule_step_id = dr.source_id
         where dr.source_type = 'APPROVAL_RULE'
           and s.rule_id = r.rule_id) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                 join df_approval_rule_step s on s.rule_step_id = dr.source_id
                where dr.source_type = 'APPROVAL_RULE'
                  and s.rule_id = r.rule_id
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       r.created_by,
       r.created_at
  from df_approval_rule r
  join df_workflow w on w.workflow_id = r.workflow_id
  join df_document_type dt on dt.type_id = w.type_id
  left join df_item i on i.item_id = r.item_id
  left join company co on co.id = r.company_id
  left join branch_depo br on br.id = r.unit_id
  left join branch_depo loc on loc.id = r.location_id;

create or replace package pkg_df_approval_rule_api authid definer as
    -- Display formatting helpers for UI regions
    function fmt_amount(p_amount in number) return varchar2;
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2;

    -- Server-side header and cumulative ladder validation
    procedure validate_policy_and_ladder(p_rule_id in number);

    -- Page 108 initial state JSON (rule, steps, LOVs, fixed workflow steps)
    function get_editor_bootstrap_json(p_rule_id in number default null) return clob;

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN (for JSON script blocks)
    procedure emit_clob(p_clob in clob);

    -- Transactional business operations (called from APEX Ajax Callbacks)
    procedure toggle_rule_active(
        p_rule_id   in number,
        p_target_yn in varchar2
    );

    procedure clone_rule(
        p_source_rule_id in  number,
        p_new_rule_id    out number
    );

    procedure delete_rule(
        p_rule_id in number,
        p_emp_id  in number default null
    );

    procedure delete_rule_step(
        p_rule_step_id in number,
        p_emp_id       in number default null
    );

    procedure save_policy_json(
        p_payload in  clob,
        p_rule_id out number
    );

    -- JSON array writers for APEX Ajax Callbacks
    procedure write_steps_json(p_rule_id in number);
    procedure write_employee_search_json(p_query in varchar2);
    procedure write_workflow_context_json(p_workflow_id in number);
end pkg_df_approval_rule_api;
/

create or replace package body pkg_df_approval_rule_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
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
        end if;
        return trim(l_elem.to_string);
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
                    raise_application_error(-20101, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    function json_date(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return date is
        l_raw varchar2(50);
    begin
        l_raw := json_str(p_obj, p_key);
        if l_raw is null then
            return null;
        end if;
        return to_date(substr(l_raw, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20102, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Formatting helpers
    -- -------------------------------------------------------------------------
    function fmt_amount(p_amount in number) return varchar2 is
    begin
        if p_amount is null then
            return 'Unlimited';
        end if;
        if p_amount = trunc(p_amount) then
            return trim(to_char(p_amount, 'FM999G999G999G990'));
        else
            return trim(to_char(p_amount, 'FM999G999G999G990D00'));
        end if;
    end fmt_amount;

    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2 is
        l_label varchar2(300);
        l_raw   varchar2(60) := trim(p_actor_id);
    begin
        case p_actor_type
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
                    select role_name
                      into l_label
                      from df_role
                     where role_code = upper(p_actor_id)
                       and rownum = 1;
                exception
                    when no_data_found then
                        l_label := nvl(p_actor_id, 'Unassigned Role');
                end;
            when 'DEPT_HEAD'        then l_label := 'Department Head';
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
    -- Full Policy and Cumulative Ladder Validation
    -- -------------------------------------------------------------------------
    procedure validate_policy_and_ladder(p_rule_id in number) is
        l_rule       df_approval_rule%rowtype;
        l_overlap    number;
        l_bad        number;
        l_step_count number;
        l_last_limit number;
        l_collision  varchar2(400);
        l_item_cat   df_item.category_id%type;
    begin
        select *
          into l_rule
          from df_approval_rule
         where rule_id = p_rule_id;

        if trim(l_rule.rule_name) is null then
            raise_application_error(-20110, 'Rule Name is required.');
        end if;
        if l_rule.min_amount is null or l_rule.min_amount < 0 then
            raise_application_error(-20111, 'Minimum Amount must be zero or greater.');
        end if;
        if l_rule.max_amount is not null and l_rule.max_amount < l_rule.min_amount then
            raise_application_error(-20112, 'Maximum Amount cannot be less than Minimum Amount.');
        end if;
        if l_rule.priority_no is null or l_rule.priority_no < 1 then
            raise_application_error(-20113, 'Priority Number must be at least 1.');
        end if;
        if l_rule.effective_from is null then
            raise_application_error(-20114, 'Effective From date is required.');
        end if;
        if l_rule.effective_to is not null and l_rule.effective_to < l_rule.effective_from then
            raise_application_error(-20115, 'Effective To cannot be earlier than Effective From.');
        end if;

        if l_rule.item_id is not null and l_rule.item_category_id is not null then
            begin
                select category_id into l_item_cat from df_item where item_id = l_rule.item_id;
            exception
                when no_data_found then
                    raise_application_error(-20116, 'Selected item does not exist.');
            end;
            if l_item_cat is not null and l_item_cat <> l_rule.item_category_id then
                raise_application_error(-20117, 'Selected Item does not belong to the selected Item Category.');
            end if;
        end if;

        -- Prevent ambiguous active rules with same workflow, exact scope, overlapping amount and dates
        if l_rule.active_yn = 'Y' then
            select count(*)
              into l_overlap
              from df_approval_rule x
             where x.rule_id <> l_rule.rule_id
               and x.workflow_id = l_rule.workflow_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1) = nvl(l_rule.company_id, -1)
               and nvl(x.unit_id, -1) = nvl(l_rule.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_rule.location_id, -1)
               and nvl(x.item_category_id, -1) = nvl(l_rule.item_category_id, -1)
               and nvl(x.item_id, -1) = nvl(l_rule.item_id, -1)
               and nvl(x.max_amount, 1e125) >= l_rule.min_amount
               and nvl(l_rule.max_amount, 1e125) >= x.min_amount
               and nvl(x.effective_to, date '2999-12-31') >= l_rule.effective_from
               and nvl(l_rule.effective_to, date '2999-12-31') >= x.effective_from;

            if l_overlap > 0 then
                raise_application_error(-20118,
                    'Another active approval policy already covers the same workflow, exact scope, overlapping amount range, and effective dates.');
            end if;
        end if;

        -- Check step number collisions with active fixed workflow steps
        select listagg(to_char(rs.step_no), ', ') within group (order by rs.step_no)
          into l_collision
          from df_approval_rule_step rs
          join df_workflow_step ws
            on ws.workflow_id = l_rule.workflow_id
           and ws.step_no = rs.step_no
           and ws.active_yn = 'Y'
         where rs.rule_id = p_rule_id
           and rs.active_yn = 'Y';

        if l_collision is not null then
            raise_application_error(-20119,
                'Approval step number(s) ' || l_collision ||
                ' conflict with fixed workflow step numbers. Use higher step numbers (e.g. 40, 50, 60).');
        end if;

        -- Cumulative approval ladder rules
        select count(*),
               max(approval_limit) keep (dense_rank last order by step_no)
          into l_step_count, l_last_limit
          from df_approval_rule_step
         where rule_id = p_rule_id
           and active_yn = 'Y';

        select count(*)
          into l_bad
          from (
                select step_no,
                       approval_limit,
                       lag(approval_limit) over (order by step_no) previous_limit,
                       max(step_no) over () last_step
                  from df_approval_rule_step
                 where rule_id = p_rule_id
                   and active_yn = 'Y'
               )
         where (step_no <> last_step and approval_limit is null)
            or (previous_limit is not null
                and approval_limit is not null
                and approval_limit <= previous_limit);

        if l_bad > 0 then
            raise_application_error(-20090,
                'Approval ceilings must strictly increase; only the final active step may be Unlimited.');
        end if;

        if l_rule.active_yn = 'Y' and l_step_count = 0 then
            raise_application_error(-20091,
                'An active approval policy requires at least one active step in the ladder.');
        end if;

        if l_step_count > 0 and l_rule.max_amount is null and l_last_limit is not null then
            raise_application_error(-20092,
                'An open-ended policy (blank Max Amount) requires an Unlimited final approval step.');
        end if;

        if l_step_count > 0
           and l_rule.max_amount is not null
           and l_last_limit is not null
           and l_last_limit < l_rule.max_amount then
            raise_application_error(-20093,
                'The final approval ceiling (' || fmt_amount(l_last_limit) ||
                ') must cover the policy Maximum Amount (' || fmt_amount(l_rule.max_amount) || ').');
        end if;
    end validate_policy_and_ladder;

    -- -------------------------------------------------------------------------
    -- Page 108 Bootstrap JSON Data Provider
    -- -------------------------------------------------------------------------
    function get_editor_bootstrap_json(p_rule_id in number default null) return clob is
        l_rule      df_approval_rule%rowtype;
        l_is_edit   boolean := false;
        l_type_id   number := null;
        l_list_url  varchar2(4000);
        l_json_clob clob;
    begin
        l_list_url := apex_page.get_url(p_page => 106);

        if p_rule_id is not null then
            begin
                select * into l_rule from df_approval_rule where rule_id = p_rule_id;
                l_is_edit := true;
                select type_id into l_type_id from df_workflow where workflow_id = l_rule.workflow_id;
            exception
                when no_data_found then
                    l_is_edit := false;
            end;
        end if;

        if not l_is_edit then
            l_rule.rule_id        := null;
            l_rule.approval_mode  := 'CUMULATIVE';
            l_rule.min_amount     := 0;
            l_rule.priority_no    := 100;
            l_rule.effective_from := trunc(sysdate);
            l_rule.active_yn      := 'N';
        end if;

        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('list_url',       l_list_url);
        apex_json.write('workflows_url',  apex_page.get_url(p_page => 109));
        apex_json.write('steps_url',      apex_page.get_url(p_page => 111));
        apex_json.write('preview_url',    apex_page.get_url(p_page => 113));
        apex_json.write('is_edit',        l_is_edit);
        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        -- Current Rule
        apex_json.open_object('rule');
        apex_json.write('rule_id', l_rule.rule_id);
        if l_is_edit then
            declare
                l_rule_tx number := 0;
            begin
                select count(*)
                  into l_rule_tx
                  from df_document_route dr
                  join df_approval_rule_step s on s.rule_step_id = dr.source_id
                 where dr.source_type = 'APPROVAL_RULE'
                   and s.rule_id = l_rule.rule_id;
                apex_json.write('tx_usage_count', l_rule_tx);
                apex_json.write('can_delete_yn', case when l_rule_tx = 0 then 'Y' else 'N' end);
            end;
        else
            apex_json.write('tx_usage_count', 0);
            apex_json.write('can_delete_yn', 'N');
        end if;
        apex_json.write('type_id', l_type_id);
        apex_json.write('workflow_id', l_rule.workflow_id);
        apex_json.write('rule_name', l_rule.rule_name);
        apex_json.write('approval_mode', nvl(l_rule.approval_mode, 'CUMULATIVE'));
        apex_json.write('company_id', l_rule.company_id);
        apex_json.write('company_code', l_rule.company_code);
        apex_json.write('unit_id', l_rule.unit_id);
        apex_json.write('unit_code', l_rule.unit_code);
        apex_json.write('location_id', l_rule.location_id);
        apex_json.write('location_code', l_rule.location_code);
        apex_json.write('item_category_id', l_rule.item_category_id);
        apex_json.write('item_category_code', l_rule.item_category_code);
        apex_json.write('item_id', l_rule.item_id);
        apex_json.write('min_amount', l_rule.min_amount);
        apex_json.write('max_amount', l_rule.max_amount);
        apex_json.write('priority_no', l_rule.priority_no);
        apex_json.write('effective_from', to_char(l_rule.effective_from, 'YYYY-MM-DD'));
        apex_json.write('effective_to', to_char(l_rule.effective_to, 'YYYY-MM-DD'));
        apex_json.write('active_yn', l_rule.active_yn);
        apex_json.close_object;

        -- Ladder Steps
        apex_json.open_array('steps');
        if l_is_edit then
            write_steps_json(l_rule.rule_id);
        end if;
        apex_json.close_array;

        -- Document Types
        apex_json.open_array('doc_types');
        for dt in (
            select type_id, type_code, type_name, is_purchase_yn
              from df_document_type
             where active_yn = 'Y' or type_id = l_type_id
             order by case when is_purchase_yn = 'Y' then 0 else 1 end, type_name
        ) loop
            apex_json.open_object;
            apex_json.write('id', dt.type_id);
            apex_json.write('code', dt.type_code);
            apex_json.write('name', dt.type_name);
            apex_json.write('is_purchase_yn', dt.is_purchase_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Workflows and Fixed Steps
        apex_json.open_array('workflows');
        for w in (
            select workflow_id, workflow_code, workflow_name, type_id, version_no
              from df_workflow
             where active_yn = 'Y' or workflow_id = l_rule.workflow_id
             order by workflow_name, version_no desc
        ) loop
            apex_json.open_object;
            apex_json.write('id', w.workflow_id);
            apex_json.write('code', w.workflow_code);
            apex_json.write('name', w.workflow_name);
            apex_json.write('type_id', w.type_id);
            apex_json.write('version_no', w.version_no);
            apex_json.open_array('fixed_steps');
            write_workflow_context_json(w.workflow_id);
            apex_json.close_array;
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Roles (returns ROLE_CODE for DF_APPROVAL_RULE_STEP.ACTOR_ID)
        apex_json.open_array('roles');
        for ro in (
            select role_code, role_name
              from df_role
             where active_yn = 'Y'
                or role_code in (
                    select upper(actor_id)
                      from df_approval_rule_step
                     where rule_id = l_rule.rule_id
                       and actor_type = 'ROLE'
                )
             order by role_name
        ) loop
            apex_json.open_object;
            apex_json.write('code', ro.role_code);
            apex_json.write('name', ro.role_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Initial Employees (referenced + first 60 active directly from EMPLOYEES; live search handles larger sets)
        apex_json.open_array('employees');
        for emp in (
            select employee_id,
                   max(employee_code) employee_code,
                   max(employee_name) emp_name,
                   min(ord) sort_ord
              from (
                    select e.id employee_id,
                           upper(e.emp_id) employee_code,
                           trim(e.f_name || ' ' || e.l_name) employee_name,
                           0 ord
                      from employees e
                     where e.id in (
                           select actor_emp_id
                             from df_approval_rule_step
                            where rule_id = l_rule.rule_id
                              and actor_type = 'EMPLOYEE'
                              and actor_emp_id is not null
                     )
                    union all
                    select e.id employee_id,
                           upper(e.emp_id) employee_code,
                           trim(e.f_name || ' ' || e.l_name) employee_name,
                           1 ord
                      from employees e
                     where nvl(e.status, 0) = 1
                       and rownum <= 60
                   )
             group by employee_id
             order by sort_ord, emp_name
        ) loop
            apex_json.open_object;
            apex_json.write('id',   emp.employee_id);
            apex_json.write('code', nvl(emp.employee_code, to_char(emp.employee_id)));
            apex_json.write('name', emp.emp_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs (sourced from COMPANY and BRANCH_DEPO master tables)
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

        -- Item Categories
        apex_json.open_array('categories');
        for cat in (
            select category_id, max(category_code) category_code
              from (
                    select category_id, category_code from df_item where category_id is not null
                    union all
                    select l_rule.item_category_id, l_rule.item_category_code
                      from dual where l_rule.item_category_id is not null
                   )
             group by category_id
             order by category_id
        ) loop
            apex_json.open_object;
            apex_json.write('id', cat.category_id);
            apex_json.write('code', cat.category_code);
            apex_json.write('label', case when cat.category_code is not null
                                          then cat.category_code || ' (' || cat.category_id || ')'
                                          else 'Category ' || cat.category_id end);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Items (up to 500 active + currently selected item)
        apex_json.open_array('items');
        for it in (
            select item_id, item_code, item_name, category_id
              from (
                    select item_id, item_code, item_name, category_id
                      from df_item
                     where active_yn = 'Y' or item_id = l_rule.item_id
                     order by case when item_id = l_rule.item_id then 0 else 1 end, item_name
                   )
             where rownum <= 500
        ) loop
            apex_json.open_object;
            apex_json.write('id', it.item_id);
            apex_json.write('code', it.item_code);
            apex_json.write('name', it.item_name);
            apex_json.write('category_id', it.category_id);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := replace(apex_json.get_clob_output, '</', '<\/');
        apex_json.free_output;
        return l_json_clob;
    end get_editor_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Transactional Business Operations
    -- -------------------------------------------------------------------------
    procedure toggle_rule_active(
        p_rule_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        savepoint sp_toggle_rule;

        if p_rule_id is null or l_target not in ('Y', 'N') then
            raise_application_error(-20120, 'Invalid policy toggle parameters.');
        end if;

        update df_approval_rule
           set active_yn = l_target
         where rule_id = p_rule_id;

        if sql%rowcount = 0 then
            raise_application_error(-20121, 'Approval policy not found.');
        end if;

        if l_target = 'Y' then
            validate_policy_and_ladder(p_rule_id);
        end if;
    exception
        when others then
            rollback to sp_toggle_rule;
            raise;
    end toggle_rule_active;

    procedure clone_rule(
        p_source_rule_id in  number,
        p_new_rule_id    out number
    ) is
        l_src      df_approval_rule%rowtype;
        l_app_user varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
    begin
        savepoint sp_clone_rule;

        if p_source_rule_id is null then
            raise_application_error(-20122, 'Source policy ID is required.');
        end if;

        begin
            select *
              into l_src
              from df_approval_rule
             where rule_id = p_source_rule_id;
        exception
            when no_data_found then
                raise_application_error(-20123, 'Source approval policy was not found.');
        end;

        insert into df_approval_rule (
            workflow_id, rule_name, approval_mode,
            company_id, company_code, unit_id, unit_code,
            location_id, location_code, item_category_id, item_category_code,
            item_id, min_amount, max_amount, priority_no,
            effective_from, effective_to, active_yn, created_by
        ) values (
            l_src.workflow_id,
            substr(l_src.rule_name, 1, 140) || ' (Copy)',
            'CUMULATIVE',
            l_src.company_id, l_src.company_code, l_src.unit_id, l_src.unit_code,
            l_src.location_id, l_src.location_code, l_src.item_category_id, l_src.item_category_code,
            l_src.item_id, l_src.min_amount, l_src.max_amount, l_src.priority_no,
            trunc(sysdate), null, 'N', l_app_user
        ) returning rule_id into p_new_rule_id;

        insert into df_approval_rule_step (
            rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
            action_required, approval_limit,
            can_review_yn, can_return_yn, can_reject_yn, active_yn
        )
        select p_new_rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
               action_required, approval_limit,
               can_review_yn, can_return_yn, can_reject_yn, active_yn
          from df_approval_rule_step
         where rule_id = p_source_rule_id;
    exception
        when others then
            rollback to sp_clone_rule;
            raise;
    end clone_rule;

    procedure delete_rule(
        p_rule_id in number,
        p_emp_id  in number default null
    ) is
        l_name    df_approval_rule.rule_name%type;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_delete_rule;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete approval policies');
        l_started := true;

        if p_rule_id is null then
            raise_application_error(-20124, 'Approval policy ID is required.');
        end if;

        begin
            select rule_name
              into l_name
              from df_approval_rule
             where rule_id = p_rule_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20121, 'Approval policy not found.');
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
          join df_approval_rule_step s on s.rule_step_id = dr.source_id
         where dr.source_type = 'APPROVAL_RULE'
           and s.rule_id = p_rule_id;

        if l_tx_cnt > 0 then
            raise_application_error(-20125,
                'Cannot delete approval policy "' || l_name || '" because ' || l_tx_cnt ||
                ' document route transaction(s) reference its steps. Deactivate it instead.');
        end if;

        delete from df_approval_rule_step where rule_id = p_rule_id;
        delete from df_approval_rule where rule_id = p_rule_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_rule;
            raise;
    end delete_rule;

    procedure delete_rule_step(
        p_rule_step_id in number,
        p_emp_id       in number default null
    ) is
        l_rule_id   number;
        l_step_name df_approval_rule_step.step_name%type;
        l_tx_cnt    number;
        l_started   boolean := false;
    begin
        savepoint sp_delete_rule_step;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete approval policy steps');
        l_started := true;

        begin
            select rule_id, step_name
              into l_rule_id, l_step_name
              from df_approval_rule_step
             where rule_step_id = p_rule_step_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20126, 'Approval policy step not found.');
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
         where dr.source_type = 'APPROVAL_RULE'
           and dr.source_id = p_rule_step_id;

        if l_tx_cnt > 0 then
            raise_application_error(-20127,
                'Cannot delete approval step "' || l_step_name || '" because ' || l_tx_cnt ||
                ' document route transaction(s) reference it. Set it Inactive instead.');
        end if;

        delete from df_approval_rule_step where rule_step_id = p_rule_step_id;
        validate_policy_and_ladder(l_rule_id);

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_rule_step;
            raise;
    end delete_rule_step;

    procedure save_policy_json(
        p_payload in  clob,
        p_rule_id out number
    ) is
        l_root        json_object_t;
        l_steps_arr   json_array_t;
        l_step_obj    json_object_t;

        l_rule_id     number;
        l_workflow_id number;
        l_rule_name   varchar2(150);
        l_company_id  number;
        l_company_cd  varchar2(30);
        l_unit_id     number;
        l_unit_cd     varchar2(30);
        l_location_id number;
        l_location_cd varchar2(30);
        l_cat_id      number;
        l_cat_code    varchar2(60);
        l_item_id     number;
        l_min_amount  number;
        l_max_amount  number;
        l_priority_no number;
        l_eff_from    date;
        l_eff_to      date;
        l_active_yn   varchar2(1);
        l_app_user    varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
        l_wf_exists   number;

        type t_id_map is table of pls_integer index by varchar2(40);
        l_keep_ids    t_id_map;

        l_step_id     number;
        l_step_no     number;
        l_step_name   varchar2(150);
        l_actor_type  varchar2(30);
        l_actor_id    varchar2(60);
        l_actor_emp_id number;
        l_action_req  varchar2(20);
        l_limit       number;
        l_can_rev     varchar2(1);
        l_can_ret     varchar2(1);
        l_can_rej     varchar2(1);
        l_step_act    varchar2(1);
        l_cnt         number;
    begin
        savepoint sp_save_policy;

        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20130, 'Empty request payload.');
        end if;

        l_root        := json_object_t.parse(p_payload);
        l_rule_id     := json_num(l_root, 'rule_id', 'Rule ID');
        l_workflow_id := json_num(l_root, 'workflow_id', 'Workflow');
        l_rule_name   := json_str(l_root, 'rule_name');
        l_company_id  := json_num(l_root, 'company_id', 'Company');
        l_unit_id     := json_num(l_root, 'unit_id', 'Unit');
        l_location_id := json_num(l_root, 'location_id', 'Location');
        l_cat_id      := json_num(l_root, 'item_category_id', 'Item Category');
        l_item_id     := json_num(l_root, 'item_id', 'Item');
        l_min_amount  := nvl(json_num(l_root, 'min_amount', 'Minimum Amount'), 0);
        l_max_amount  := json_num(l_root, 'max_amount', 'Maximum Amount');
        l_priority_no := nvl(json_num(l_root, 'priority_no', 'Priority No'), 100);
        l_eff_from    := nvl(json_date(l_root, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to      := json_date(l_root, 'effective_to', 'Effective To');
        l_active_yn   := case when upper(nvl(json_str(l_root, 'active_yn'), 'N')) = 'Y' then 'Y' else 'N' end;

        if l_rule_name is null then
            raise_application_error(-20131, 'Policy Name is required.');
        end if;
        if l_workflow_id is null then
            raise_application_error(-20132, 'Workflow is required.');
        end if;

        select count(*) into l_wf_exists from df_workflow where workflow_id = l_workflow_id;
        if l_wf_exists = 0 then
            raise_application_error(-20133, 'Selected Workflow does not exist.');
        end if;

        if l_cat_id is not null then
            select max(category_code) into l_cat_code from df_item where category_id = l_cat_id;
        end if;

        -- Resolve canonical organization display codes from COMPANY and BRANCH_DEPO
        if l_company_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_company_cd from company where id = l_company_id;
            exception when no_data_found then l_company_cd := null;
            end;
        end if;
        if l_unit_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_unit_cd from branch_depo where id = l_unit_id;
            exception when no_data_found then l_unit_cd := null;
            end;
        end if;
        if l_location_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_location_cd from branch_depo where id = l_location_id;
            exception when no_data_found then l_location_cd := null;
            end;
        end if;

        -- Insert or Update DF_APPROVAL_RULE header
        if l_rule_id is null then
            insert into df_approval_rule (
                workflow_id, rule_name, approval_mode,
                company_id, company_code, unit_id, unit_code, location_id, location_code,
                item_category_id, item_category_code, item_id,
                min_amount, max_amount, priority_no,
                effective_from, effective_to, active_yn, created_by
            ) values (
                l_workflow_id, l_rule_name, 'CUMULATIVE',
                l_company_id, l_company_cd, l_unit_id, l_unit_cd, l_location_id, l_location_cd,
                l_cat_id, l_cat_code, l_item_id,
                l_min_amount, l_max_amount, l_priority_no,
                l_eff_from, l_eff_to, l_active_yn, l_app_user
            ) returning rule_id into l_rule_id;
        else
            update df_approval_rule
               set workflow_id        = l_workflow_id,
                   rule_name          = l_rule_name,
                   approval_mode      = 'CUMULATIVE',
                   company_id         = l_company_id,
                   company_code       = l_company_cd,
                   unit_id            = l_unit_id,
                   unit_code          = l_unit_cd,
                   location_id        = l_location_id,
                   location_code      = l_location_cd,
                   item_category_id   = l_cat_id,
                   item_category_code = l_cat_code,
                   item_id            = l_item_id,
                   min_amount         = l_min_amount,
                   max_amount         = l_max_amount,
                   priority_no        = l_priority_no,
                   effective_from     = l_eff_from,
                   effective_to       = l_eff_to,
                   active_yn          = l_active_yn
             where rule_id = l_rule_id;

            if sql%rowcount = 0 then
                raise_application_error(-20134, 'Approval policy not found.');
            end if;
        end if;

        -- Upsert DF_APPROVAL_RULE_STEP ladder rows
        if l_root.has('steps') and not l_root.get('steps').is_null then
            l_steps_arr := l_root.get_array('steps');

            for i in 0 .. l_steps_arr.get_size - 1 loop
                l_step_obj := treat(l_steps_arr.get(i) as json_object_t);
                l_step_id  := json_num(l_step_obj, 'rule_step_id', 'Rule Step ID');
                if l_step_id is not null then
                    l_keep_ids(to_char(l_step_id)) := 1;
                end if;
            end loop;

            for old_s in (select rule_step_id, step_name from df_approval_rule_step where rule_id = l_rule_id) loop
                if not l_keep_ids.exists(to_char(old_s.rule_step_id)) then
                    pkg_df_security.assert_super_admin(p_action => 'delete saved approval policy steps');
                    select count(*)
                      into l_cnt
                      from df_document_route dr
                     where dr.source_type = 'APPROVAL_RULE'
                       and dr.source_id = old_s.rule_step_id;
                    if l_cnt > 0 then
                        raise_application_error(-20127,
                            'Cannot delete approval step "' || old_s.step_name || '" because ' || l_cnt ||
                            ' document route transaction(s) reference it. Uncheck Active instead.');
                    end if;
                    delete from df_approval_rule_step where rule_step_id = old_s.rule_step_id;
                end if;
            end loop;

            -- Shift step numbers temporarily so reordering never hits UNIQUE (rule_id, step_no)
            update df_approval_rule_step
               set step_no = step_no + 10000000
             where rule_id = l_rule_id;

            for i in 0 .. l_steps_arr.get_size - 1 loop
                l_step_obj   := treat(l_steps_arr.get(i) as json_object_t);
                l_step_id    := json_num(l_step_obj, 'rule_step_id', 'Step ID');
                l_step_no    := json_num(l_step_obj, 'step_no', 'Step Number');
                l_step_name  := json_str(l_step_obj, 'step_name');
                l_actor_type := upper(nvl(json_str(l_step_obj, 'actor_type'), 'ROLE'));
                l_actor_id   := upper(json_str(l_step_obj, 'actor_id'));
                l_action_req := upper(nvl(json_str(l_step_obj, 'action_required'), 'APPROVE'));
                l_limit      := json_num(l_step_obj, 'approval_limit', 'Approval Ceiling');
                l_can_rev    := case when upper(nvl(json_str(l_step_obj, 'can_review_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_ret    := case when upper(nvl(json_str(l_step_obj, 'can_return_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_can_rej    := case when upper(nvl(json_str(l_step_obj, 'can_reject_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;
                l_step_act   := case when upper(nvl(json_str(l_step_obj, 'active_yn'), 'Y')) = 'Y' then 'Y' else 'N' end;

                if l_step_no is null or l_step_no < 1 then
                    raise_application_error(-20135, 'Every approval step must have a positive Step Number.');
                end if;
                if l_step_name is null then
                    raise_application_error(-20136, 'Step #' || l_step_no || ' requires a Step Name.');
                end if;
                if l_actor_type not in ('EMPLOYEE','ROLE','DEPT_HEAD','ITEM_EXPERT','CONCERNED_ED','DOCUMENT_CREATOR') then
                    raise_application_error(-20137, 'Unsupported Actor Type on Step #' || l_step_no || '.');
                end if;
                if l_action_req not in ('FORWARD','RECOMMEND','APPROVE') then
                    raise_application_error(-20138, 'Unsupported Action on Step #' || l_step_no || '.');
                end if;
                if l_limit is not null and l_limit < 0 then
                    raise_application_error(-20139, 'Approval Ceiling on Step #' || l_step_no || ' cannot be negative.');
                end if;

                l_actor_emp_id := null;
                if l_actor_type = 'ROLE' then
                    if l_actor_id is null then
                        raise_application_error(-20140, 'Step #' || l_step_no || ' (ROLE) requires selecting a Role.');
                    end if;
                    select count(*) into l_cnt from df_role where role_code = l_actor_id;
                    if l_cnt = 0 then
                        raise_application_error(-20141, 'Role "' || l_actor_id || '" on Step #' || l_step_no || ' does not exist.');
                    end if;
                elsif l_actor_type = 'EMPLOYEE' then
                    l_actor_emp_id := json_num(l_step_obj, 'actor_emp_id', 'Employee ID');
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
                        raise_application_error(-20142, 'Step #' || l_step_no || ' (EMPLOYEE) requires selecting an active Employee.');
                    end if;
                    select count(*) into l_cnt
                      from employees e
                     where e.id = l_actor_emp_id
                       and nvl(e.status, 0) = 1;
                    if l_cnt = 0 then
                        raise_application_error(-20143, 'Employee ID "' || l_actor_emp_id || '" on Step #' || l_step_no || ' is missing or inactive.');
                    end if;
                    l_actor_id := to_char(l_actor_emp_id);
                else
                    l_actor_id := null;
                    l_actor_emp_id := null;
                end if;

                if l_step_id is not null then
                    update df_approval_rule_step
                       set step_no         = l_step_no,
                           step_name       = l_step_name,
                           actor_type      = l_actor_type,
                           actor_id        = l_actor_id,
                           actor_emp_id    = l_actor_emp_id,
                           action_required = l_action_req,
                           approval_limit  = l_limit,
                           can_review_yn   = l_can_rev,
                           can_return_yn   = l_can_ret,
                           can_reject_yn   = l_can_rej,
                           active_yn       = l_step_act
                     where rule_step_id = l_step_id
                       and rule_id = l_rule_id;

                    if sql%rowcount = 0 then
                        insert into df_approval_rule_step (
                            rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
                            action_required, approval_limit,
                            can_review_yn, can_return_yn, can_reject_yn, active_yn
                        ) values (
                            l_rule_id, l_step_no, l_step_name, l_actor_type, l_actor_id, l_actor_emp_id,
                            l_action_req, l_limit,
                            l_can_rev, l_can_ret, l_can_rej, l_step_act
                        );
                    end if;
                else
                    insert into df_approval_rule_step (
                        rule_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
                        action_required, approval_limit,
                        can_review_yn, can_return_yn, can_reject_yn, active_yn
                    ) values (
                        l_rule_id, l_step_no, l_step_name, l_actor_type, l_actor_id, l_actor_emp_id,
                        l_action_req, l_limit,
                        l_can_rev, l_can_ret, l_can_rej, l_step_act
                    );
                end if;
            end loop;
        end if;

        validate_policy_and_ladder(l_rule_id);
        p_rule_id := l_rule_id;
    exception
        when dup_val_on_index then
            rollback to sp_save_policy;
            raise_application_error(-20144,
                'Duplicate Step Number detected in the approval ladder. Every step must have a unique number.');
        when others then
            rollback to sp_save_policy;
            raise;
    end save_policy_json;

    -- -------------------------------------------------------------------------
    -- JSON Array Writers (used by both bootstrap and AJAX callbacks)
    -- -------------------------------------------------------------------------
    procedure write_steps_json(p_rule_id in number) is
        l_eff_actor varchar2(60);
    begin
        for s in (
            select rule_step_id, step_no, step_name, actor_type, actor_id, actor_emp_id,
                   action_required, approval_limit,
                   can_review_yn, can_return_yn, can_reject_yn, active_yn,
                   (select count(*)
                      from df_document_route dr
                     where dr.source_type = 'APPROVAL_RULE'
                       and dr.source_id = rs.rule_step_id) tx_usage_count
              from df_approval_rule_step rs
             where rule_id = p_rule_id
             order by step_no
        ) loop
            l_eff_actor := case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end;
            apex_json.open_object;
            apex_json.write('rule_step_id', s.rule_step_id);
            apex_json.write('step_no', s.step_no);
            apex_json.write('step_name', s.step_name);
            apex_json.write('actor_type', s.actor_type);
            apex_json.write('actor_id', l_eff_actor);
            apex_json.write('actor_emp_id', s.actor_emp_id);
            apex_json.write('actor_label', fmt_actor_label(s.actor_type, l_eff_actor));
            apex_json.write('action_required', s.action_required);
            apex_json.write('approval_limit', s.approval_limit);
            apex_json.write('can_review_yn', s.can_review_yn);
            apex_json.write('can_return_yn', s.can_return_yn);
            apex_json.write('can_reject_yn', s.can_reject_yn);
            apex_json.write('active_yn', s.active_yn);
            apex_json.write('tx_usage_count', s.tx_usage_count);
            apex_json.write('can_delete_yn', case when s.tx_usage_count = 0 then 'Y' else 'N' end);
            apex_json.close_object;
        end loop;
    end write_steps_json;

    procedure write_employee_search_json(p_query in varchar2) is
        l_q varchar2(200) := upper(trim(p_query));
    begin
        for e in (
            select emp.id employee_id,
                   upper(emp.emp_id) emp_code,
                   trim(emp.f_name || ' ' || emp.l_name) employee_name,
                   trim(des.designation) designation_name
              from employees emp
              left join designations des on des.id = emp.desig_id
             where nvl(emp.status, 0) = 1
               and (l_q is null
                    or to_char(emp.id) = l_q
                    or upper(emp.emp_id) like '%' || l_q || '%'
                    or upper(trim(emp.f_name || ' ' || emp.l_name)) like '%' || l_q || '%'
                    or upper(nvl(des.designation, ' ')) like '%' || l_q || '%')
             order by case when upper(emp.emp_id) like l_q || '%' then 0 else 1 end,
                      trim(emp.f_name || ' ' || emp.l_name),
                      emp.id
             fetch first 30 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('id',   e.employee_id);
            apex_json.write('code', nvl(e.emp_code, to_char(e.employee_id)));
            apex_json.write('name', e.employee_name || case when e.designation_name is not null then ' - ' || e.designation_name end);
            apex_json.close_object;
        end loop;
    end write_employee_search_json;

    procedure write_workflow_context_json(p_workflow_id in number) is
        l_eff_actor varchar2(60);
    begin
        for ws in (
            select step_no, step_name, step_type, actor_type, actor_id, actor_emp_id, action_required
              from df_workflow_step
             where workflow_id = p_workflow_id
               and active_yn = 'Y'
             order by step_no
        ) loop
            l_eff_actor := case when ws.actor_type = 'EMPLOYEE' then coalesce(to_char(ws.actor_emp_id), ws.actor_id) else ws.actor_id end;
            apex_json.open_object;
            apex_json.write('step_no', ws.step_no);
            apex_json.write('step_name', ws.step_name);
            apex_json.write('step_type', ws.step_type);
            apex_json.write('actor_type', ws.actor_type);
            apex_json.write('actor_label', fmt_actor_label(ws.actor_type, l_eff_actor));
            apex_json.write('action_required', ws.action_required);
            apex_json.close_object;
        end loop;
    end write_workflow_context_json;

end pkg_df_approval_rule_api;
/
