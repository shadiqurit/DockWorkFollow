-- =============================================================================
-- Workflow Master Data and Business Logic API (Oracle 19c / APEX 21.2 - Page 109)
-- Objects created:
--   1. V_DF_WORKFLOW_ADMIN  (admin view with specificity, status, step/rule/doc counts)
--   2. PKG_DF_WORKFLOW_API  (pure DB validation, JSON providers, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_109_workflow/p109_workflow_html.sql.
--   - AJAX callbacks live in apex_page_109_workflow/p109_workflow_ajax.sql.
--   - Styles live in apex_page_109_workflow/p109_workflow.css.
--   - Client JS lives in apex_page_109_workflow/p109_workflow_global.js
--     and apex_page_109_workflow/p109_workflow_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_workflow_admin as
select w.workflow_id,
       w.workflow_code,
       w.workflow_name,
       w.type_id,
       dt.type_code,
       dt.type_name,
       dt.is_purchase_yn,
       w.company_id,
       coalesce(w.company_code, trim(co.code)) company_code,
       w.unit_id,
       coalesce(w.unit_code, trim(br.code)) unit_code,
       w.location_id,
       coalesce(w.location_code, trim(loc.code)) location_code,
       w.department_id,
       coalesce(w.department_code, trim(dep.dept_name)) department_code,
       w.version_no,
       w.effective_from,
       w.effective_to,
       w.priority_no,
       w.active_yn,
       (case when w.company_id is not null then 1 else 0 end +
        case when w.unit_id is not null then 1 else 0 end +
        case when w.location_id is not null then 1 else 0 end +
        case when w.department_id is not null then 1 else 0 end) scope_specificity,
       case
           when w.company_id is null
            and w.unit_id is null
            and w.location_id is null
            and w.department_id is null
           then 'Global (All Scopes)'
           else ltrim(
               case when w.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), w.company_code, trim(co.name), to_char(w.company_id)) end ||
               case when w.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), w.unit_code, to_char(w.unit_id)) end ||
               case when w.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), w.location_code, to_char(w.location_id)) end ||
               case when w.department_id is not null
                    then ' / Dept:' || coalesce(trim(dep.dept_name), w.department_code, to_char(w.department_id)) end,
               ' /')
       end scope_summary,
       case
           when w.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < w.effective_from then 'FUTURE'
           when w.effective_to is not null and trunc(sysdate) > w.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_workflow_step s
         where s.workflow_id = w.workflow_id
           and s.active_yn = 'Y') active_step_count,
       (select count(*)
          from df_workflow_step s
         where s.workflow_id = w.workflow_id) total_step_count,
       (select count(*)
          from df_approval_rule r
         where r.workflow_id = w.workflow_id
           and r.active_yn = 'Y') active_rule_count,
       (select count(*)
          from df_approval_rule r
         where r.workflow_id = w.workflow_id) total_rule_count,
       (select count(*)
          from df_document d
         where d.workflow_id = w.workflow_id) document_count,
       (select count(*)
          from df_document_route dr
          join df_workflow_step s on s.step_id = dr.source_id
         where dr.source_type = 'WORKFLOW_STEP'
           and s.workflow_id = w.workflow_id) route_usage_count,
       case
           when exists (select 1 from df_document d where d.workflow_id = w.workflow_id)
             or exists (select 1 from df_approval_rule r where r.workflow_id = w.workflow_id)
             or exists (select 1 from df_document_route dr
                          join df_workflow_step s on s.step_id = dr.source_id
                         where dr.source_type = 'WORKFLOW_STEP'
                           and s.workflow_id = w.workflow_id)
           then 'N'
           else 'Y'
       end can_delete_yn,
       w.created_by,
       w.created_at
  from df_workflow w
  join df_document_type dt on dt.type_id = w.type_id
  left join company co on co.id = w.company_id
  left join branch_depo br on br.id = w.unit_id
  left join branch_depo loc on loc.id = w.location_id
  left join departments dep on dep.id = w.department_id;

create or replace package pkg_df_workflow_api authid definer as
    -- Display formatting helper for step actor badges
    function fmt_actor_label(p_actor_type in varchar2, p_actor_id in varchar2) return varchar2;

    -- Server-side workflow validation (dates, priority, code format, scope overlap)
    procedure validate_workflow(p_workflow_id in number);

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN (for JSON script blocks)
    procedure emit_clob(p_clob in clob);

    -- Page 109 initial bootstrap JSON (KPIs, workflows with step previews, LOVs)
    function get_page_bootstrap_json return clob;

    -- JSON writers for APEX Ajax Callbacks
    procedure write_workflow_list_json;
    procedure write_workflow_detail_json(p_workflow_id in number);

    -- Transactional business operations (called from APEX Ajax Callbacks)
    procedure save_workflow_json(
        p_payload     in  clob,
        p_workflow_id out number
    );

    procedure toggle_workflow_active(
        p_workflow_id in number,
        p_target_yn   in varchar2
    );

    procedure create_new_version(
        p_source_workflow_id in  number,
        p_copy_steps_yn      in  varchar2 default 'Y',
        p_new_workflow_id    out number
    );

    procedure delete_workflow(
        p_workflow_id in number,
        p_emp_id      in number default null
    );
end pkg_df_workflow_api;
/

create or replace package body pkg_df_workflow_api as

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
                    raise_application_error(-20201, p_field_name || ' must be a valid number.');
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
            raise_application_error(-20202, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Formatting and CLOB Streaming Helpers
    -- -------------------------------------------------------------------------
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
    -- Internal JSON writer for a single workflow's steps
    -- -------------------------------------------------------------------------
    procedure write_steps_array(p_workflow_id in number) is
        l_eff_actor varchar2(60);
    begin
        apex_json.open_array('steps');
        for s in (
            select step_id, step_no, step_name, step_type, actor_type, actor_id, actor_emp_id,
                   action_required, mandatory_yn, can_review_yn, can_return_yn,
                   can_reject_yn, active_yn,
                   (select count(*)
                      from df_workflow_condition c
                     where c.step_id = s.step_id
                       and c.active_yn = 'Y') condition_count
              from df_workflow_step s
             where s.workflow_id = p_workflow_id
             order by s.step_no
        ) loop
            l_eff_actor := case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end;
            apex_json.open_object;
            apex_json.write('step_id', s.step_id);
            apex_json.write('step_no', s.step_no);
            apex_json.write('step_name', s.step_name);
            apex_json.write('step_type', s.step_type);
            apex_json.write('actor_type', s.actor_type);
            apex_json.write('actor_id', l_eff_actor);
            apex_json.write('actor_emp_id', s.actor_emp_id);
            apex_json.write('actor_label', fmt_actor_label(s.actor_type, l_eff_actor));
            apex_json.write('action_required', s.action_required);
            apex_json.write('mandatory_yn', s.mandatory_yn);
            apex_json.write('can_review_yn', s.can_review_yn);
            apex_json.write('can_return_yn', s.can_return_yn);
            apex_json.write('can_reject_yn', s.can_reject_yn);
            apex_json.write('active_yn', s.active_yn);
            apex_json.write('condition_count', s.condition_count);
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_steps_array;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for a single workflow row from V_DF_WORKFLOW_ADMIN
    -- -------------------------------------------------------------------------
    procedure write_workflow_fields(
        p_rec           in v_df_workflow_admin%rowtype,
        p_include_rules in boolean default false
    ) is
    begin
        apex_json.write('workflow_id', p_rec.workflow_id);
        apex_json.write('workflow_code', p_rec.workflow_code);
        apex_json.write('workflow_name', p_rec.workflow_name);
        apex_json.write('type_id', p_rec.type_id);
        apex_json.write('type_code', p_rec.type_code);
        apex_json.write('type_name', p_rec.type_name);
        apex_json.write('is_purchase_yn', p_rec.is_purchase_yn);
        apex_json.write('company_id', p_rec.company_id);
        apex_json.write('company_code', p_rec.company_code);
        apex_json.write('unit_id', p_rec.unit_id);
        apex_json.write('unit_code', p_rec.unit_code);
        apex_json.write('location_id', p_rec.location_id);
        apex_json.write('location_code', p_rec.location_code);
        apex_json.write('department_id', p_rec.department_id);
        apex_json.write('department_code', p_rec.department_code);
        apex_json.write('version_no', p_rec.version_no);
        apex_json.write('effective_from', to_char(p_rec.effective_from, 'YYYY-MM-DD'));
        apex_json.write('effective_to', to_char(p_rec.effective_to, 'YYYY-MM-DD'));
        apex_json.write('effective_from_disp', to_char(p_rec.effective_from, 'DD-Mon-YYYY'));
        apex_json.write('effective_to_disp', case when p_rec.effective_to is null then 'Open-ended'
                                                  else to_char(p_rec.effective_to, 'DD-Mon-YYYY') end);
        apex_json.write('priority_no', p_rec.priority_no);
        apex_json.write('active_yn', p_rec.active_yn);
        apex_json.write('scope_specificity', p_rec.scope_specificity);
        apex_json.write('scope_summary', p_rec.scope_summary);
        apex_json.write('effective_status', p_rec.effective_status);
        apex_json.write('active_step_count', p_rec.active_step_count);
        apex_json.write('total_step_count', p_rec.total_step_count);
        apex_json.write('active_rule_count', p_rec.active_rule_count);
        apex_json.write('total_rule_count', p_rec.total_rule_count);
        apex_json.write('document_count', p_rec.document_count);
        apex_json.write('route_usage_count', p_rec.route_usage_count);
        apex_json.write('can_delete_yn', p_rec.can_delete_yn);
        apex_json.write('created_by', p_rec.created_by);
        apex_json.write('created_at', to_char(p_rec.created_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('steps_url',
            apex_page.get_url(
                p_page        => 111,
                p_clear_cache => '111',
                p_items       => 'P111_WORKFLOW_ID',
                p_values      => to_char(p_rec.workflow_id)
            ));
        apex_json.write('new_policy_url',
            apex_page.get_url(p_page => 108, p_clear_cache => '108') || '#wf=' || p_rec.workflow_id);

        write_steps_array(p_rec.workflow_id);

        if p_include_rules then
            apex_json.open_array('approval_rules');
            for r in (
                select rule_id, rule_name, min_amount, max_amount, active_yn
                  from df_approval_rule
                 where workflow_id = p_rec.workflow_id
                 order by active_yn desc, priority_no, rule_id
            ) loop
                apex_json.open_object;
                apex_json.write('rule_id', r.rule_id);
                apex_json.write('rule_name', r.rule_name);
                apex_json.write('min_amount', r.min_amount);
                apex_json.write('max_amount', r.max_amount);
                apex_json.write('active_yn', r.active_yn);
                apex_json.close_object;
            end loop;
            apex_json.close_array;
        end if;
    end write_workflow_fields;

    procedure write_workflow_row(
        p_rec           in v_df_workflow_admin%rowtype,
        p_include_rules in boolean default false
    ) is
    begin
        apex_json.open_object;
        write_workflow_fields(p_rec, p_include_rules);
        apex_json.close_object;
    end write_workflow_row;

    -- -------------------------------------------------------------------------
    -- Full Server-Side Workflow Validation
    -- -------------------------------------------------------------------------
    procedure validate_workflow(p_workflow_id in number) is
        l_wf         df_workflow%rowtype;
        l_type_cnt   number;
        l_overlap    number;
        l_same_code  number;
    begin
        select *
          into l_wf
          from df_workflow
         where workflow_id = p_workflow_id;

        if trim(l_wf.workflow_code) is null then
            raise_application_error(-20210, 'Workflow Code is required.');
        end if;
        if not regexp_like(l_wf.workflow_code, '^[A-Z0-9][A-Z0-9_-]{1,39}$') then
            raise_application_error(-20211,
                'Workflow Code must be 2-40 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;
        if trim(l_wf.workflow_name) is null then
            raise_application_error(-20212, 'Workflow Name is required.');
        end if;
        if l_wf.version_no is null or l_wf.version_no < 1 or l_wf.version_no <> trunc(l_wf.version_no) then
            raise_application_error(-20213, 'Version Number must be a positive whole number.');
        end if;
        if l_wf.priority_no is null or l_wf.priority_no < 1 then
            raise_application_error(-20214, 'Priority Number must be at least 1.');
        end if;
        if l_wf.effective_from is null then
            raise_application_error(-20215, 'Effective From date is required.');
        end if;
        if l_wf.effective_to is not null and l_wf.effective_to < l_wf.effective_from then
            raise_application_error(-20216, 'Effective To cannot be earlier than Effective From.');
        end if;
        if l_wf.active_yn not in ('Y', 'N') then
            raise_application_error(-20217, 'Active flag must be Y or N.');
        end if;

        select count(*)
          into l_type_cnt
          from df_document_type
         where type_id = l_wf.type_id;

        if l_type_cnt = 0 then
            raise_application_error(-20218, 'Selected Document Type does not exist.');
        end if;

        -- Prevent overlapping active versions of the same workflow code
        if l_wf.active_yn = 'Y' then
            select count(*)
              into l_same_code
              from df_workflow x
             where x.workflow_id <> l_wf.workflow_id
               and upper(x.workflow_code) = upper(l_wf.workflow_code)
               and x.active_yn = 'Y'
               and nvl(x.effective_to, date '2999-12-31') >= l_wf.effective_from
               and nvl(l_wf.effective_to, date '2999-12-31') >= x.effective_from;

            if l_same_code > 0 then
                raise_application_error(-20219,
                    'Another active version of workflow code "' || l_wf.workflow_code ||
                    '" overlaps these effective dates. Deactivate or end-date the older version first.');
            end if;

            -- Prevent ambiguous active workflows with identical type, exact scope, same priority, and overlapping dates
            select count(*)
              into l_overlap
              from df_workflow x
             where x.workflow_id <> l_wf.workflow_id
               and x.type_id = l_wf.type_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1) = nvl(l_wf.company_id, -1)
               and nvl(x.unit_id, -1) = nvl(l_wf.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_wf.location_id, -1)
               and nvl(x.department_id, -1) = nvl(l_wf.department_id, -1)
               and x.priority_no = l_wf.priority_no
               and nvl(x.effective_to, date '2999-12-31') >= l_wf.effective_from
               and nvl(l_wf.effective_to, date '2999-12-31') >= x.effective_from;

            if l_overlap > 0 then
                raise_application_error(-20220,
                    'Another active workflow already covers the same Document Type, exact organizational scope, priority, and overlapping dates.');
            end if;
        end if;
    exception
        when no_data_found then
            raise_application_error(-20221, 'Workflow not found: ' || p_workflow_id);
    end validate_workflow;

    -- -------------------------------------------------------------------------
    -- JSON Writers for Workflows List and Single Detail
    -- -------------------------------------------------------------------------
    procedure write_workflow_list_json is
        l_total    number := 0;
        l_current  number := 0;
        l_inactive number := 0;
        l_types    number := 0;
    begin
        select count(*),
               count(case when effective_status = 'CURRENT' then 1 end),
               count(case when effective_status = 'INACTIVE' then 1 end),
               count(distinct case when effective_status = 'CURRENT' then type_id end)
          into l_total, l_current, l_inactive, l_types
          from v_df_workflow_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total', l_total);
        apex_json.write('current', l_current);
        apex_json.write('inactive', l_inactive);
        apex_json.write('types_covered', l_types);
        apex_json.close_object;

        apex_json.open_array('workflows');
        for w in (
            select *
              from v_df_workflow_admin
             order by case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      type_name,
                      scope_specificity desc,
                      priority_no,
                      version_no desc,
                      workflow_id
        ) loop
            write_workflow_row(w, p_include_rules => false);
        end loop;
        apex_json.close_array;
    end write_workflow_list_json;

    procedure write_workflow_detail_json(p_workflow_id in number) is
        l_rec v_df_workflow_admin%rowtype;
    begin
        select *
          into l_rec
          from v_df_workflow_admin
         where workflow_id = p_workflow_id;

        apex_json.open_object('workflow');
        write_workflow_fields(l_rec, p_include_rules => true);
        apex_json.close_object;
    exception
        when no_data_found then
            raise_application_error(-20222, 'Workflow not found: ' || p_workflow_id);
    end write_workflow_detail_json;

    -- -------------------------------------------------------------------------
    -- Page 109 Bootstrap JSON Provider (LOVs + Initial Data + Today ISO Date)
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today', to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('steps_page_url', apex_page.get_url(p_page => 111));
        apex_json.write('policy_page_url', apex_page.get_url(p_page => 106));
        apex_json.write('preview_page_url', apex_page.get_url(p_page => 113));

        -- Workflows + KPIs
        write_workflow_list_json;

        -- Document Types LOV
        apex_json.open_array('doc_types');
        for dt in (
            select type_id, type_code, type_name, is_purchase_yn, active_yn
              from df_document_type
             where active_yn = 'Y'
                or type_id in (select type_id from df_workflow)
             order by type_name
        ) loop
            apex_json.open_object;
            apex_json.write('id', dt.type_id);
            apex_json.write('code', dt.type_code);
            apex_json.write('name', dt.type_name);
            apex_json.write('is_purchase_yn', dt.is_purchase_yn);
            apex_json.write('active_yn', dt.active_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs (sourced from COMPANY, BRANCH_DEPO, and DEPARTMENTS)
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

        apex_json.close_object;
        l_json_clob := replace(apex_json.get_clob_output, '</', '<\/');
        apex_json.free_output;
        return l_json_clob;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Atomic Save (Create or Update DF_WORKFLOW)
    -- -------------------------------------------------------------------------
    procedure save_workflow_json(
        p_payload     in  clob,
        p_workflow_id out number
    ) is
        l_root        json_object_t;
        l_wf_id       number;
        l_code        varchar2(40);
        l_name        varchar2(150);
        l_type_id     number;
        l_company_id  number;
        l_company_cd  varchar2(30);
        l_unit_id     number;
        l_unit_cd     varchar2(30);
        l_location_id number;
        l_location_cd varchar2(30);
        l_dept_id     number;
        l_dept_cd     varchar2(200);
        l_version_no  number;
        l_eff_from    date;
        l_eff_to      date;
        l_priority_no number;
        l_active_yn   varchar2(1);
        l_app_user    varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
        l_old_wf      df_workflow%rowtype;
        l_doc_cnt     number := 0;
    begin
        savepoint sp_save_workflow;

        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20230, 'Empty request payload.');
        end if;

        l_root        := json_object_t.parse(p_payload);
        l_wf_id       := json_num(l_root, 'workflow_id', 'Workflow ID');
        l_code        := upper(json_str(l_root, 'workflow_code'));
        l_name        := json_str(l_root, 'workflow_name');
        l_type_id     := json_num(l_root, 'type_id', 'Document Type');
        l_company_id  := json_num(l_root, 'company_id', 'Company');
        l_company_cd  := json_str(l_root, 'company_code');
        l_unit_id     := json_num(l_root, 'unit_id', 'Unit');
        l_unit_cd     := json_str(l_root, 'unit_code');
        l_location_id := json_num(l_root, 'location_id', 'Location');
        l_location_cd := json_str(l_root, 'location_code');
        l_dept_id     := json_num(l_root, 'department_id', 'Department');
        l_dept_cd     := json_str(l_root, 'department_code');
        l_version_no  := nvl(json_num(l_root, 'version_no', 'Version No'), 1);
        l_eff_from    := nvl(json_date(l_root, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to      := json_date(l_root, 'effective_to', 'Effective To');
        l_priority_no := nvl(json_num(l_root, 'priority_no', 'Priority No'), 100);
        l_active_yn   := case when upper(nvl(json_str(l_root, 'active_yn'), 'N')) = 'Y' then 'Y' else 'N' end;

        -- Resolve canonical HR display codes when numeric IDs are provided
        if l_company_id is null then
            l_company_cd := null;
        elsif l_company_cd is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_company_cd from company where id = l_company_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_unit_id is null then
            l_unit_cd := null;
        elsif l_unit_cd is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_unit_cd from branch_depo where id = l_unit_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_location_id is null then
            l_location_cd := null;
        elsif l_location_cd is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30) into l_location_cd from branch_depo where id = l_location_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_dept_id is null then
            l_dept_cd := null;
        elsif l_dept_cd is null then
            begin
                select substr(trim(dept_name), 1, 200) into l_dept_cd from departments where id = l_dept_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_code is null then
            raise_application_error(-20231, 'Workflow Code is required.');
        end if;
        if l_name is null then
            raise_application_error(-20232, 'Workflow Name is required.');
        end if;
        if l_type_id is null then
            raise_application_error(-20233, 'Document Type is required.');
        end if;

        if l_wf_id is null then
            insert into df_workflow (
                workflow_code, workflow_name, type_id,
                company_id, company_code,
                unit_id, unit_code,
                location_id, location_code,
                department_id, department_code,
                version_no, effective_from, effective_to,
                priority_no, active_yn, created_by
            ) values (
                l_code, l_name, l_type_id,
                l_company_id, l_company_cd,
                l_unit_id, l_unit_cd,
                l_location_id, l_location_cd,
                l_dept_id, l_dept_cd,
                l_version_no, l_eff_from, l_eff_to,
                l_priority_no, l_active_yn, l_app_user
            ) returning workflow_id into l_wf_id;
        else
            begin
                select * into l_old_wf from df_workflow where workflow_id = l_wf_id for update;
            exception
                when no_data_found then
                    raise_application_error(-20234, 'Workflow not found.');
            end;

            select count(*) into l_doc_cnt from df_document where workflow_id = l_wf_id;
            if l_doc_cnt > 0 then
                if upper(l_old_wf.workflow_code) <> l_code
                   or l_old_wf.type_id <> l_type_id
                   or l_old_wf.version_no <> l_version_no then
                    raise_application_error(-20235,
                        'Workflow Code, Document Type, and Version Number cannot be changed once documents have used this workflow. Create a New Version instead.');
                end if;
            end if;

            update df_workflow
               set workflow_code   = l_code,
                   workflow_name   = l_name,
                   type_id         = l_type_id,
                   company_id      = l_company_id,
                   company_code    = l_company_cd,
                   unit_id         = l_unit_id,
                   unit_code       = l_unit_cd,
                   location_id     = l_location_id,
                   location_code   = l_location_cd,
                   department_id   = l_dept_id,
                   department_code = l_dept_cd,
                   version_no      = l_version_no,
                   effective_from  = l_eff_from,
                   effective_to    = l_eff_to,
                   priority_no     = l_priority_no,
                   active_yn       = l_active_yn
             where workflow_id = l_wf_id;
        end if;

        validate_workflow(l_wf_id);
        p_workflow_id := l_wf_id;
    exception
        when dup_val_on_index then
            rollback to sp_save_workflow;
            raise_application_error(-20236,
                'A workflow with code "' || l_code || '" and version ' || l_version_no || ' already exists.');
        when others then
            rollback to sp_save_workflow;
            raise;
    end save_workflow_json;

    -- -------------------------------------------------------------------------
    -- Toggle Workflow Active Flag
    -- -------------------------------------------------------------------------
    procedure toggle_workflow_active(
        p_workflow_id in number,
        p_target_yn   in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        savepoint sp_toggle_workflow;

        if p_workflow_id is null or l_target not in ('Y', 'N') then
            raise_application_error(-20240, 'Invalid workflow status parameters.');
        end if;

        update df_workflow
           set active_yn = l_target
         where workflow_id = p_workflow_id;

        if sql%rowcount = 0 then
            raise_application_error(-20241, 'Workflow not found.');
        end if;

        if l_target = 'Y' then
            validate_workflow(p_workflow_id);
        end if;
    exception
        when others then
            rollback to sp_toggle_workflow;
            raise;
    end toggle_workflow_active;

    -- -------------------------------------------------------------------------
    -- Copy Workflow as Next Version (Inactive Draft + Optional Steps/Conditions)
    -- -------------------------------------------------------------------------
    procedure create_new_version(
        p_source_workflow_id in  number,
        p_copy_steps_yn      in  varchar2 default 'Y',
        p_new_workflow_id    out number
    ) is
        l_src          df_workflow%rowtype;
        l_next_ver     number;
        l_new_step_id  number;
        l_copy_steps   varchar2(1) := case when upper(nvl(trim(p_copy_steps_yn), 'Y')) = 'Y' then 'Y' else 'N' end;
        l_app_user     varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), user);
    begin
        savepoint sp_new_version;

        if p_source_workflow_id is null then
            raise_application_error(-20250, 'Source workflow ID is required.');
        end if;

        begin
            select *
              into l_src
              from df_workflow
             where workflow_id = p_source_workflow_id;
        exception
            when no_data_found then
                raise_application_error(-20251, 'Source workflow was not found.');
        end;

        select nvl(max(version_no), 0) + 1
          into l_next_ver
          from df_workflow
         where upper(workflow_code) = upper(l_src.workflow_code);

        insert into df_workflow (
            workflow_code, workflow_name, type_id,
            company_id, company_code,
            unit_id, unit_code,
            location_id, location_code,
            department_id, department_code,
            version_no, effective_from, effective_to,
            priority_no, active_yn, created_by
        ) values (
            l_src.workflow_code, l_src.workflow_name, l_src.type_id,
            l_src.company_id, l_src.company_code,
            l_src.unit_id, l_src.unit_code,
            l_src.location_id, l_src.location_code,
            l_src.department_id, l_src.department_code,
            l_next_ver, trunc(sysdate), null,
            l_src.priority_no, 'N', l_app_user
        ) returning workflow_id into p_new_workflow_id;

        if l_copy_steps = 'Y' then
            for s in (
                select *
                  from df_workflow_step
                 where workflow_id = p_source_workflow_id
                 order by step_no
            ) loop
                insert into df_workflow_step (
                    workflow_id, step_no, step_name, step_type,
                    actor_type, actor_id, actor_emp_id, action_required,
                    mandatory_yn, can_review_yn, can_return_yn,
                    can_reject_yn, active_yn, created_by
                ) values (
                    p_new_workflow_id, s.step_no, s.step_name, s.step_type,
                    s.actor_type, s.actor_id, s.actor_emp_id, s.action_required,
                    s.mandatory_yn, s.can_review_yn, s.can_return_yn,
                    s.can_reject_yn, s.active_yn, l_app_user
                ) returning step_id into l_new_step_id;

                insert into df_workflow_condition (
                    step_id, condition_no, field_name, operator_code,
                    value1, value2, active_yn
                )
                select l_new_step_id, c.condition_no, c.field_name, c.operator_code,
                       c.value1, c.value2, c.active_yn
                  from df_workflow_condition c
                 where c.step_id = s.step_id;
            end loop;
        end if;
    exception
        when others then
            rollback to sp_new_version;
            raise;
    end create_new_version;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Workflow (Only When No Documents/Rules/Routes Exist)
    -- -------------------------------------------------------------------------
    procedure delete_workflow(
        p_workflow_id in number,
        p_emp_id      in number default null
    ) is
        l_code      df_workflow.workflow_code%type;
        l_ver       df_workflow.version_no%type;
        l_doc_cnt   number;
        l_rule_cnt  number;
        l_route_cnt number;
        l_started   boolean := false;
    begin
        savepoint sp_delete_workflow;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete workflows');
        l_started := true;

        if p_workflow_id is null then
            raise_application_error(-20260, 'Workflow ID is required.');
        end if;

        begin
            select workflow_code, version_no
              into l_code, l_ver
              from df_workflow
             where workflow_id = p_workflow_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20241, 'Workflow not found.');
        end;

        select count(*) into l_doc_cnt from df_document where workflow_id = p_workflow_id;
        if l_doc_cnt > 0 then
            raise_application_error(-20261,
                'Cannot delete workflow "' || l_code || ' v' || l_ver || '" because ' || l_doc_cnt ||
                ' document transaction(s) reference it. Deactivate it instead.');
        end if;

        select count(*)
          into l_route_cnt
          from df_document_route dr
          join df_workflow_step s on s.step_id = dr.source_id
         where dr.source_type = 'WORKFLOW_STEP'
           and s.workflow_id = p_workflow_id;
        if l_route_cnt > 0 then
            raise_application_error(-20262,
                'Cannot delete workflow "' || l_code || ' v' || l_ver || '" because ' || l_route_cnt ||
                ' document route transaction(s) reference its steps. Deactivate it instead.');
        end if;

        select count(*) into l_rule_cnt from df_approval_rule where workflow_id = p_workflow_id;
        if l_rule_cnt > 0 then
            raise_application_error(-20263,
                'Cannot delete workflow "' || l_code || ' v' || l_ver || '" because ' || l_rule_cnt ||
                ' approval policy rule(s) are linked to it. Delete unused policies first.');
        end if;

        delete from df_workflow_condition
         where step_id in (select step_id from df_workflow_step where workflow_id = p_workflow_id);
        delete from df_workflow_step where workflow_id = p_workflow_id;
        delete from df_workflow where workflow_id = p_workflow_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_workflow;
            raise;
    end delete_workflow;

end pkg_df_workflow_api;
/
