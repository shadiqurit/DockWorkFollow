-- =============================================================================
-- Items and Item Experts Master Setup API (Oracle 19c / APEX 21.2 - Page 103)
-- Objects created:
--   1. V_DF_ITEM_ADMIN         (item master view with expert/usage counts)
--   2. V_DF_ITEM_EXPERT_ADMIN  (item expert view with specificity, status, HR status)
--   3. PKG_DF_ITEM_EXPERT_API  (pure DB validation, JSON providers, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_103_items_experts/p103_items_experts_html.sql.
--   - AJAX callbacks live in apex_page_103_items_experts/p103_items_experts_ajax.sql.
--   - Styles live in apex_page_103_items_experts/p103_items_experts.css.
--   - Client JS lives in apex_page_103_items_experts/p103_items_experts_global.js
--     and apex_page_103_items_experts/p103_items_experts_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_item_admin as
select i.item_id,
       i.item_code,
       i.item_name,
       i.category_id,
       i.category_code,
       i.department_id,
       coalesce(i.department_code, trim(dep.dept_name)) department_code,
       trim(dep.dept_name) department_name,
       i.company_id,
       coalesce(i.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       i.unit_id,
       coalesce(i.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       i.legacy_item_id,
       i.active_yn,
       case
           when i.company_id is null
            and i.unit_id is null
            and i.department_id is null
           then 'All Org Units'
           else ltrim(
               case when i.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), i.company_code, trim(co.name), to_char(i.company_id)) end ||
               case when i.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), i.unit_code, to_char(i.unit_id)) end ||
               case when i.department_id is not null
                    then ' / Dept:' || coalesce(trim(dep.dept_name), i.department_code, to_char(i.department_id)) end,
               ' /')
       end org_summary,
       (select count(*)
          from df_item_expert ie
         where ie.item_id = i.item_id
           and ie.active_yn = 'Y'
           and trunc(sysdate) between ie.effective_from and nvl(ie.effective_to, date '2999-12-31')) current_expert_count,
       (select count(*)
          from df_item_expert ie
         where ie.item_id = i.item_id
           and ie.active_yn = 'Y'
           and ie.primary_yn = 'Y'
           and trunc(sysdate) between ie.effective_from and nvl(ie.effective_to, date '2999-12-31')) current_primary_count,
       (select count(*)
          from df_item_expert ie
         where ie.item_id = i.item_id) total_expert_count,
       (select count(*)
          from df_approval_rule r
         where r.item_id = i.item_id) rule_count,
       ((select count(*) from df_purchase p where p.primary_item_id = i.item_id) +
        (select count(*) from df_purchase_item pi where pi.item_id = i.item_id)) purchase_usage_count,
       case
           when exists (select 1 from df_purchase p where p.primary_item_id = i.item_id)
             or exists (select 1 from df_purchase_item pi where pi.item_id = i.item_id)
             or exists (select 1 from df_approval_rule r where r.item_id = i.item_id)
             or exists (select 1 from df_item_expert ie where ie.item_id = i.item_id)
             or exists (select 1 from df_workflow_condition c
                         where c.field_name = 'ITEM_ID'
                           and (c.value1 = to_char(i.item_id)
                             or c.value2 = to_char(i.item_id)
                             or instr(',' || replace(c.value1, ' ', '') || ',', ',' || to_char(i.item_id) || ',') > 0))
           then 'N'
           else 'Y'
       end can_delete_yn,
       i.created_by,
       i.created_at
  from df_item i
  left join company co on co.id = i.company_id
  left join branch_depo br on br.id = i.unit_id
  left join departments dep on dep.id = i.department_id;

create or replace view v_df_item_expert_admin as
select ie.item_expert_id,
       ie.item_id,
       i.item_code,
       i.item_name,
       i.category_id,
       i.category_code,
       i.active_yn item_active_yn,
       ie.emp_id,
       upper(e.emp_id) emp_code,
       trim(e.f_name || ' ' || e.l_name) employee_name,
       trim(des.designation) designation_name,
       trim(edep.dept_name) emp_department_name,
       e.email,
       e.mobile,
       case when nvl(e.status, 0) = 1 then 'Y' else 'N' end emp_active_yn,
       ie.company_id,
       coalesce(ie.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       ie.unit_id,
       coalesce(ie.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       ie.location_id,
       coalesce(ie.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       ie.primary_yn,
       ie.priority_no,
       ie.effective_from,
       ie.effective_to,
       ie.active_yn,
       (case when ie.company_id is not null then 1 else 0 end +
        case when ie.unit_id is not null then 1 else 0 end +
        case when ie.location_id is not null then 1 else 0 end) scope_specificity,
       case
           when ie.company_id is null
            and ie.unit_id is null
            and ie.location_id is null
           then 'Global (All Locations)'
           else ltrim(
               case when ie.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), ie.company_code, trim(co.name), to_char(ie.company_id)) end ||
               case when ie.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), ie.unit_code, to_char(ie.unit_id)) end ||
               case when ie.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), ie.location_code, to_char(ie.location_id)) end,
               ' /')
       end scope_summary,
       case
           when ie.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < ie.effective_from then 'FUTURE'
           when ie.effective_to is not null and trunc(sysdate) > ie.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          join df_purchase p on p.document_id = d.document_id
         where p.primary_item_id = ie.item_id
           and (dr.assigned_emp_id = ie.emp_id or dr.delegated_from_emp_id = ie.emp_id)
           and (ie.company_id is null or ie.company_id = d.company_id)
           and (ie.unit_id is null or ie.unit_id = d.unit_id)
           and (ie.location_id is null or ie.location_id = d.location_id)) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                 join df_document d on d.document_id = dr.document_id
                 join df_purchase p on p.document_id = d.document_id
                where p.primary_item_id = ie.item_id
                  and (dr.assigned_emp_id = ie.emp_id or dr.delegated_from_emp_id = ie.emp_id)
                  and (ie.company_id is null or ie.company_id = d.company_id)
                  and (ie.unit_id is null or ie.unit_id = d.unit_id)
                  and (ie.location_id is null or ie.location_id = d.location_id)
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       ie.created_by,
       ie.created_at
  from df_item_expert ie
  join df_item i on i.item_id = ie.item_id
  left join employees e on e.id = ie.emp_id
  left join designations des on des.id = e.desig_id
  left join departments edep on edep.id = e.dept_id
  left join company co on co.id = ie.company_id
  left join branch_depo br on br.id = ie.unit_id
  left join branch_depo loc on loc.id = ie.location_id;

create or replace package pkg_df_item_expert_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Server-side validations
    procedure validate_item(p_item_id in number);
    procedure validate_item_expert(p_item_expert_id in number);

    -- Page 103 initial bootstrap JSON (KPIs, items, experts, LOVs, URLs)
    function get_page_bootstrap_json return clob;

    -- JSON writers for APEX Ajax Callbacks
    procedure write_dashboard_data_json;
    procedure write_employee_search_json(p_query in varchar2);

    -- Transactional Item operations
    procedure save_item_json(
        p_payload in  clob,
        p_item_id out number
    );

    procedure toggle_item_active(
        p_item_id   in number,
        p_target_yn in varchar2
    );

    procedure delete_item(
        p_item_id in number,
        p_emp_id  in number default null
    );

    -- Transactional Item Expert operations
    procedure save_item_expert_json(
        p_payload        in  clob,
        p_item_expert_id out number
    );

    procedure toggle_item_expert_active(
        p_item_expert_id in number,
        p_target_yn      in varchar2
    );

    procedure promote_expert_primary(
        p_item_expert_id in number
    );

    procedure delete_item_expert(
        p_item_expert_id in number,
        p_emp_id         in number default null
    );
end pkg_df_item_expert_api;
/

create or replace package body pkg_df_item_expert_api as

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
                    raise_application_error(-20401, p_field_name || ' must be a valid number.');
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
            raise_application_error(-20402, p_field_name || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    -- -------------------------------------------------------------------------
    -- Safe CLOB streaming helper
    -- -------------------------------------------------------------------------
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
    -- Server-side Item Validation
    -- -------------------------------------------------------------------------
    procedure validate_item(p_item_id in number) is
        l_item df_item%rowtype;
        l_dup  number;
    begin
        select *
          into l_item
          from df_item
         where item_id = p_item_id;

        if trim(l_item.item_code) is null then
            raise_application_error(-20410, 'Item Code is required.');
        end if;

        if not regexp_like(l_item.item_code, '^[A-Z0-9][A-Z0-9_./-]{1,59}$') then
            raise_application_error(-20411,
                'Item Code must be 2-60 characters using uppercase letters, digits, underscore (_), hyphen (-), slash (/), or dot (.).');
        end if;

        if trim(l_item.item_name) is null then
            raise_application_error(-20412, 'Item Name is required.');
        end if;

        if l_item.active_yn not in ('Y', 'N') then
            raise_application_error(-20413, 'Item Active flag must be Y or N.');
        end if;

        select count(*)
          into l_dup
          from df_item x
         where x.item_id <> l_item.item_id
           and upper(x.item_code) = upper(l_item.item_code);

        if l_dup > 0 then
            raise_application_error(-20414,
                'Another item already uses Item Code "' || l_item.item_code || '".');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20415, 'Item not found: ' || p_item_id);
    end validate_item;

    -- -------------------------------------------------------------------------
    -- Server-side Item Expert Validation
    -- Mirrors PKG_DF_ACTOR.GET_ITEM_EXPERT resolution rules:
    --   specificity DESC -> primary_yn DESC -> priority_no ASC -> effective_from DESC
    -- -------------------------------------------------------------------------
    procedure validate_item_expert(p_item_expert_id in number) is
        l_ie        df_item_expert%rowtype;
        l_item_cnt  number;
        l_emp_cnt   number;
        l_same_emp  number;
        l_tie_cnt   number;
    begin
        select *
          into l_ie
          from df_item_expert
         where item_expert_id = p_item_expert_id;

        if l_ie.item_id is null then
            raise_application_error(-20420, 'Item is required.');
        end if;

        select count(*)
          into l_item_cnt
          from df_item
         where item_id = l_ie.item_id;

        if l_item_cnt = 0 then
            raise_application_error(-20421, 'Selected Item does not exist.');
        end if;

        if l_ie.emp_id is null then
            raise_application_error(-20422, 'Expert Employee is required.');
        end if;

        if l_ie.primary_yn not in ('Y', 'N') then
            raise_application_error(-20423, 'Primary flag must be Y or N.');
        end if;

        if l_ie.priority_no is null or l_ie.priority_no < 1 or l_ie.priority_no <> trunc(l_ie.priority_no) then
            raise_application_error(-20424, 'Priority Number must be a whole number of at least 1.');
        end if;

        if l_ie.effective_from is null then
            raise_application_error(-20425, 'Effective From date is required.');
        end if;

        if l_ie.effective_to is not null and l_ie.effective_to < l_ie.effective_from then
            raise_application_error(-20426, 'Effective To cannot be earlier than Effective From.');
        end if;

        if l_ie.active_yn not in ('Y', 'N') then
            raise_application_error(-20427, 'Active flag must be Y or N.');
        end if;

        -- Validate active HR employee (matches DF_ITEM_EXPERT_EMPLOYEE_CK trigger)
        select count(*)
          into l_emp_cnt
          from employees e
         where e.id = l_ie.emp_id
           and nvl(e.status, 0) = 1;

        if l_emp_cnt <> 1 then
            raise_application_error(-20428,
                'Employee ID "' || l_ie.emp_id || '" must match one active row in EMPLOYEES.');
        end if;

        if l_ie.active_yn = 'Y' then
            -- Guard 1: Same employee cannot be assigned twice to the same item, exact scope, and overlapping dates
            select count(*)
              into l_same_emp
              from df_item_expert x
             where x.item_expert_id <> l_ie.item_expert_id
               and x.item_id = l_ie.item_id
               and x.emp_id = l_ie.emp_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1)  = nvl(l_ie.company_id, -1)
               and nvl(x.unit_id, -1)     = nvl(l_ie.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_ie.location_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ie.effective_from
               and nvl(l_ie.effective_to, date '2999-12-31') >= x.effective_from;

            if l_same_emp > 0 then
                raise_application_error(-20429,
                    'Employee ID "' || l_ie.emp_id ||
                    '" already has an overlapping active assignment for this item and exact organizational scope.');
            end if;

            -- Guard 2: Prevent ambiguous resolution ties (same item, exact scope, same Primary/Backup tier, same Priority, overlapping dates)
            select count(*)
              into l_tie_cnt
              from df_item_expert x
             where x.item_expert_id <> l_ie.item_expert_id
               and x.item_id = l_ie.item_id
               and x.active_yn = 'Y'
               and x.primary_yn = l_ie.primary_yn
               and x.priority_no = l_ie.priority_no
               and nvl(x.company_id, -1)  = nvl(l_ie.company_id, -1)
               and nvl(x.unit_id, -1)     = nvl(l_ie.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_ie.location_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ie.effective_from
               and nvl(l_ie.effective_to, date '2999-12-31') >= x.effective_from;

            if l_tie_cnt > 0 then
                if l_ie.primary_yn = 'Y' then
                    raise_application_error(-20430,
                        'Another active Primary expert already exists for this exact scope, priority (' ||
                        l_ie.priority_no || '), and overlapping dates. Mark one as Backup, adjust Priority, or end-date the previous assignment.');
                else
                    raise_application_error(-20431,
                        'Another active Backup expert already exists for this exact scope, priority (' ||
                        l_ie.priority_no || '), and overlapping dates. Use a distinct Priority number (e.g. 110, 120).');
                end if;
            end if;
        end if;
    exception
        when no_data_found then
            raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
    end validate_item_expert;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for KPIs, Items, Experts, and Categories
    -- -------------------------------------------------------------------------
    procedure write_dashboard_data_json is
        l_total_items       number := 0;
        l_active_items      number := 0;
        l_uncovered_items   number := 0;
        l_current_experts   number := 0;
        l_primary_experts   number := 0;
        l_non_curr_experts  number := 0;
    begin
        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when active_yn = 'Y' and current_expert_count = 0 then 1 end)
          into l_total_items, l_active_items, l_uncovered_items
          from v_df_item_admin;

        select count(case when effective_status = 'CURRENT' then 1 end),
               count(case when effective_status = 'CURRENT' and primary_yn = 'Y' then 1 end),
               count(case when effective_status <> 'CURRENT' then 1 end)
          into l_current_experts, l_primary_experts, l_non_curr_experts
          from v_df_item_expert_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_items',       l_total_items);
        apex_json.write('active_items',      l_active_items);
        apex_json.write('uncovered_items',   l_uncovered_items);
        apex_json.write('current_experts',   l_current_experts);
        apex_json.write('primary_experts',   l_primary_experts);
        apex_json.write('non_curr_experts',  l_non_curr_experts);
        apex_json.close_object;

        -- Distinct Categories LOV (derived from DF_ITEM + DF_APPROVAL_RULE)
        apex_json.open_array('categories');
        for cat in (
            select category_id, max(category_code) category_code
              from (
                    select category_id, category_code
                      from df_item
                     where category_id is not null
                    union all
                    select item_category_id, item_category_code
                      from df_approval_rule
                     where item_category_id is not null
                   )
             group by category_id
             order by category_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    cat.category_id);
            apex_json.write('code',  cat.category_code);
            apex_json.write('label', case when cat.category_code is not null
                                          then cat.category_code || ' (ID ' || cat.category_id || ')'
                                          else 'Category ' || cat.category_id end);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Items list
        apex_json.open_array('items');
        for it in (
            select *
              from v_df_item_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      upper(item_name),
                      item_id
        ) loop
            apex_json.open_object;
            apex_json.write('item_id',               it.item_id);
            apex_json.write('item_code',             it.item_code);
            apex_json.write('item_name',             it.item_name);
            apex_json.write('category_id',           it.category_id);
            apex_json.write('category_code',         it.category_code);
            apex_json.write('department_id',         it.department_id);
            apex_json.write('department_code',       it.department_code);
            apex_json.write('company_id',            it.company_id);
            apex_json.write('company_code',          it.company_code);
            apex_json.write('unit_id',               it.unit_id);
            apex_json.write('unit_code',             it.unit_code);
            apex_json.write('legacy_item_id',        it.legacy_item_id);
            apex_json.write('active_yn',             it.active_yn);
            apex_json.write('org_summary',           it.org_summary);
            apex_json.write('current_expert_count',  it.current_expert_count);
            apex_json.write('current_primary_count', it.current_primary_count);
            apex_json.write('total_expert_count',    it.total_expert_count);
            apex_json.write('rule_count',            it.rule_count);
            apex_json.write('purchase_usage_count',  it.purchase_usage_count);
            apex_json.write('can_delete_yn',         it.can_delete_yn);
            apex_json.write('created_by',            it.created_by);
            apex_json.write('created_at',            to_char(it.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- All Item Experts (ordered by runtime resolution precedence)
        apex_json.open_array('experts');
        for ex in (
            select *
              from v_df_item_expert_admin
             order by item_id,
                      case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      scope_specificity desc,
                      primary_yn desc,
                      priority_no asc,
                      effective_from desc,
                      item_expert_id asc
        ) loop
            apex_json.open_object;
            apex_json.write('item_expert_id',      ex.item_expert_id);
            apex_json.write('item_id',             ex.item_id);
            apex_json.write('item_code',           ex.item_code);
            apex_json.write('item_name',           ex.item_name);
            apex_json.write('item_active_yn',      ex.item_active_yn);
            apex_json.write('emp_id',              ex.emp_id);
            apex_json.write('emp_code',            nvl(ex.emp_code, to_char(ex.emp_id)));
            apex_json.write('employee_name',       nvl(ex.employee_name, nvl(ex.emp_code, to_char(ex.emp_id))));
            apex_json.write('designation_name',    ex.designation_name);
            apex_json.write('emp_department_name', ex.emp_department_name);
            apex_json.write('email',               ex.email);
            apex_json.write('mobile',              ex.mobile);
            apex_json.write('emp_active_yn',       ex.emp_active_yn);
            apex_json.write('company_id',          ex.company_id);
            apex_json.write('company_code',        ex.company_code);
            apex_json.write('unit_id',             ex.unit_id);
            apex_json.write('unit_code',           ex.unit_code);
            apex_json.write('location_id',         ex.location_id);
            apex_json.write('location_code',       ex.location_code);
            apex_json.write('primary_yn',          ex.primary_yn);
            apex_json.write('priority_no',         ex.priority_no);
            apex_json.write('effective_from',      to_char(ex.effective_from, 'YYYY-MM-DD'));
            apex_json.write('effective_to',        to_char(ex.effective_to, 'YYYY-MM-DD'));
            apex_json.write('effective_from_disp', to_char(ex.effective_from, 'DD-Mon-YYYY'));
            apex_json.write('effective_to_disp',   case when ex.effective_to is null then 'Open-ended'
                                                        else to_char(ex.effective_to, 'DD-Mon-YYYY') end);
            apex_json.write('active_yn',           ex.active_yn);
            apex_json.write('scope_specificity',   ex.scope_specificity);
            apex_json.write('scope_summary',       ex.scope_summary);
            apex_json.write('effective_status',    ex.effective_status);
            apex_json.write('tx_usage_count',      ex.tx_usage_count);
            apex_json.write('can_delete_yn',       ex.can_delete_yn);
            apex_json.write('created_by',          ex.created_by);
            apex_json.write('created_at',          to_char(ex.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_dashboard_data_json;

    -- -------------------------------------------------------------------------
    -- Fast Active Employee Search (capped at 25 rows, includes Designation and Dept)
    -- -------------------------------------------------------------------------
    procedure write_employee_search_json(p_query in varchar2) is
        l_q varchar2(120) := upper(trim(p_query));
    begin
        apex_json.open_array('employees');
        if l_q is not null and length(l_q) >= 1 then
            for e in (
                select emp.id employee_id,
                       upper(emp.emp_id) emp_code,
                       trim(emp.f_name || ' ' || emp.l_name) employee_name,
                       trim(des.designation) designation_name,
                       trim(dep.dept_name) department_name,
                       emp.email,
                       emp.com_id company_id,
                       trim(co.code) company_code,
                       emp.branch_id unit_id,
                       trim(br.code) unit_code,
                       emp.loc_id location_id,
                       trim(loc.code) location_code,
                       emp.dept_id department_id
                  from employees emp
                  left join designations des on des.id = emp.desig_id
                  left join departments dep on dep.id = emp.dept_id
                  left join company co on co.id = emp.com_id
                  left join branch_depo br on br.id = emp.branch_id
                  left join branch_depo loc on loc.id = emp.loc_id
                 where nvl(emp.status, 0) = 1
                   and (to_char(emp.id) = l_q
                     or upper(emp.emp_id) like '%' || l_q || '%'
                     or upper(trim(emp.f_name || ' ' || emp.l_name)) like '%' || l_q || '%'
                     or upper(nvl(des.designation, ' ')) like '%' || l_q || '%'
                     or upper(nvl(dep.dept_name, ' ')) like '%' || l_q || '%'
                     or upper(nvl(emp.email, ' ')) like '%' || l_q || '%')
                 order by case when upper(emp.emp_id) like l_q || '%' or to_char(emp.id) = l_q then 0 else 1 end,
                          trim(emp.f_name || ' ' || emp.l_name),
                          emp.id
                 fetch first 25 rows only
            ) loop
                apex_json.open_object;
                apex_json.write('id',               e.employee_id);
                apex_json.write('code',             nvl(e.emp_code, to_char(e.employee_id)));
                apex_json.write('name',             nvl(e.employee_name, nvl(e.emp_code, to_char(e.employee_id))));
                apex_json.write('designation_name', e.designation_name);
                apex_json.write('department_name',  e.department_name);
                apex_json.write('email',            e.email);
                apex_json.write('company_id',       e.company_id);
                apex_json.write('company_code',     e.company_code);
                apex_json.write('unit_id',          e.unit_id);
                apex_json.write('unit_code',        e.unit_code);
                apex_json.write('location_id',      e.location_id);
                apex_json.write('location_code',    e.location_code);
                apex_json.write('department_id',    e.department_id);
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;
    end write_employee_search_json;

    -- -------------------------------------------------------------------------
    -- Page 103 Bootstrap JSON Provider (Sourced from COMPANY, BRANCH_DEPO, DEPARTMENTS)
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today',        to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('page113_url',  apex_page.get_url(p_page => 113));
        apex_json.write('page106_url',  apex_page.get_url(p_page => 106));

        -- KPIs, Categories, Items, and Item Experts
        write_dashboard_data_json;

        -- Organization LOVs sourced directly from HR master tables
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
    -- Atomic Save: Create or Update DF_ITEM
    -- -------------------------------------------------------------------------
    procedure save_item_json(
        p_payload in  clob,
        p_item_id out number
    ) is
        l_root       json_object_t;
        l_item_id    number;
        l_code       varchar2(60);
        l_name       varchar2(200);
        l_cat_id     number;
        l_cat_code   varchar2(60);
        l_dept_id    number;
        l_dept_code  varchar2(200);
        l_comp_id    number;
        l_comp_code  varchar2(30);
        l_unit_id    number;
        l_unit_code  varchar2(30);
        l_active_yn  varchar2(1);
        l_old_code   df_item.item_code%type;
        l_usage_cnt  number;
        l_user       varchar2(255) := coalesce(
                         sys_context('APEX$SESSION', 'APP_USER'),
                         sys_context('USERENV', 'SESSION_USER'),
                         user);
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20440, 'Empty item save payload.');
        end if;

        l_root := json_object_t.parse(p_payload);

        l_item_id   := json_num(l_root, 'item_id', 'Item ID');
        l_code      := upper(substr(json_str(l_root, 'item_code'), 1, 60));
        l_name      := substr(json_str(l_root, 'item_name'), 1, 200);
        l_cat_id    := json_num(l_root, 'category_id', 'Category ID');
        l_cat_code  := upper(substr(json_str(l_root, 'category_code'), 1, 60));
        l_dept_id   := json_num(l_root, 'department_id', 'Department ID');
        l_dept_code := substr(json_str(l_root, 'department_code'), 1, 200);
        l_comp_id   := json_num(l_root, 'company_id', 'Company ID');
        l_comp_code := substr(json_str(l_root, 'company_code'), 1, 30);
        l_unit_id   := json_num(l_root, 'unit_id', 'Unit ID');
        l_unit_code := substr(json_str(l_root, 'unit_code'), 1, 30);
        l_active_yn := nvl(upper(json_str(l_root, 'active_yn')), 'Y');

        if l_cat_id is null then l_cat_code := null; end if;
        if l_dept_id is null then l_dept_code := null; end if;
        if l_comp_id is null then l_comp_code := null; end if;
        if l_unit_id is null then l_unit_code := null; end if;

        savepoint sp_save_item;

        if l_item_id is null then
            insert into df_item(
                item_code, item_name,
                category_id, category_code,
                department_id, department_code,
                company_id, company_code,
                unit_id, unit_code,
                active_yn, created_by)
            values (
                l_code, l_name,
                l_cat_id, l_cat_code,
                l_dept_id, l_dept_code,
                l_comp_id, l_comp_code,
                l_unit_id, l_unit_code,
                l_active_yn, l_user)
            returning item_id into l_item_id;
        else
            begin
                select item_code
                  into l_old_code
                  from df_item
                 where item_id = l_item_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20415, 'Item not found: ' || l_item_id);
            end;

            -- Protect item_code once procurement documents reference this item
            select (select count(*) from df_purchase where primary_item_id = l_item_id) +
                   (select count(*) from df_purchase_item where item_id = l_item_id)
              into l_usage_cnt
              from dual;

            if l_usage_cnt > 0 and upper(l_code) <> upper(l_old_code) then
                raise_application_error(-20441,
                    'Item Code cannot be changed because ' || l_usage_cnt ||
                    ' procurement record(s) already reference this item.');
            end if;

            update df_item
               set item_code       = l_code,
                   item_name       = l_name,
                   category_id     = l_cat_id,
                   category_code   = l_cat_code,
                   department_id   = l_dept_id,
                   department_code = l_dept_code,
                   company_id      = l_comp_id,
                   company_code    = l_comp_code,
                   unit_id         = l_unit_id,
                   unit_code       = l_unit_code,
                   active_yn       = l_active_yn
             where item_id = l_item_id;
        end if;

        validate_item(l_item_id);
        p_item_id := l_item_id;
    exception
        when dup_val_on_index then
            rollback to sp_save_item;
            raise_application_error(-20414,
                'Item Code "' || l_code || '" already exists.');
        when others then
            rollback to sp_save_item;
            raise;
    end save_item_json;

    -- -------------------------------------------------------------------------
    -- Toggle Item Active Status
    -- -------------------------------------------------------------------------
    procedure toggle_item_active(
        p_item_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20413, 'Target active status must be Y or N.');
        end if;

        savepoint sp_toggle_item;

        update df_item
           set active_yn = l_target
         where item_id = p_item_id;

        if sql%rowcount = 0 then
            raise_application_error(-20415, 'Item not found: ' || p_item_id);
        end if;

        validate_item(p_item_id);
    exception
        when others then
            rollback to sp_toggle_item;
            raise;
    end toggle_item_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Item (Only When No Purchases/Rules/Experts/Conditions)
    -- -------------------------------------------------------------------------
    procedure delete_item(
        p_item_id in number,
        p_emp_id  in number default null
    ) is
        l_code      df_item.item_code%type;
        l_pur_cnt   number;
        l_rule_cnt  number;
        l_exp_cnt   number;
        l_cond_cnt  number;
        l_started   boolean := false;
    begin
        savepoint sp_delete_item;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete items');
        l_started := true;

        begin
            select item_code
              into l_code
              from df_item
             where item_id = p_item_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20415, 'Item not found: ' || p_item_id);
        end;

        select (select count(*) from df_purchase where primary_item_id = p_item_id) +
               (select count(*) from df_purchase_item where item_id = p_item_id)
          into l_pur_cnt
          from dual;
        if l_pur_cnt > 0 then
            raise_application_error(-20445,
                'Cannot delete item "' || l_code || '" because ' || l_pur_cnt ||
                ' procurement transaction(s) reference it. Deactivate it instead.');
        end if;

        select count(*) into l_rule_cnt from df_approval_rule where item_id = p_item_id;
        if l_rule_cnt > 0 then
            raise_application_error(-20446,
                'Cannot delete item "' || l_code || '" because ' || l_rule_cnt ||
                ' approval policy rule(s) reference it. Delete unused policies first.');
        end if;

        select count(*)
          into l_cond_cnt
          from df_workflow_condition
         where field_name = 'ITEM_ID'
           and (value1 = to_char(p_item_id)
             or value2 = to_char(p_item_id)
             or instr(',' || replace(value1, ' ', '') || ',', ',' || to_char(p_item_id) || ',') > 0);
        if l_cond_cnt > 0 then
            raise_application_error(-20447,
                'Cannot delete item "' || l_code || '" because ' || l_cond_cnt ||
                ' workflow step condition(s) reference it.');
        end if;

        select count(*) into l_exp_cnt from df_item_expert where item_id = p_item_id;
        if l_exp_cnt > 0 then
            raise_application_error(-20448,
                'Cannot delete item "' || l_code || '" because ' || l_exp_cnt ||
                ' item expert assignment(s) exist. Delete unused expert assignments first.');
        end if;

        delete from df_item where item_id = p_item_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_item;
            raise;
    end delete_item;

    -- -------------------------------------------------------------------------
    -- Atomic Save: Create or Update DF_ITEM_EXPERT
    -- -------------------------------------------------------------------------
    procedure save_item_expert_json(
        p_payload        in  clob,
        p_item_expert_id out number
    ) is
        l_root       json_object_t;
        l_ie_id      number;
        l_item_id    number;
        l_emp_raw    varchar2(60);
        l_emp_id     number;
        l_comp_id    number;
        l_comp_code  varchar2(30);
        l_unit_id    number;
        l_unit_code  varchar2(30);
        l_loc_id     number;
        l_loc_code   varchar2(30);
        l_primary_yn varchar2(1);
        l_priority   number;
        l_eff_from   date;
        l_eff_to     date;
        l_active_yn  varchar2(1);
        l_user       varchar2(255) := coalesce(
                         sys_context('APEX$SESSION', 'APP_USER'),
                         sys_context('USERENV', 'SESSION_USER'),
                         user);
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20442, 'Empty item expert save payload.');
        end if;

        l_root := json_object_t.parse(p_payload);

        l_ie_id      := json_num(l_root, 'item_expert_id', 'Item Expert ID');
        l_item_id    := json_num(l_root, 'item_id', 'Item');
        l_emp_raw    := trim(json_str(l_root, 'emp_id'));
        if l_emp_raw is not null then
            if regexp_like(l_emp_raw, '^\d+$') then
                l_emp_id := to_number(l_emp_raw);
            else
                begin
                    select e.id into l_emp_id
                      from employees e
                     where upper(e.emp_id) = upper(l_emp_raw)
                       and nvl(e.status, 0) = 1
                       and rownum = 1;
                exception
                    when no_data_found then
                        raise_application_error(-20428,
                            'Employee "' || upper(l_emp_raw) || '" was not found as an active row in EMPLOYEES.');
                end;
            end if;
        end if;
        l_comp_id    := json_num(l_root, 'company_id', 'Company ID');
        l_comp_code  := substr(json_str(l_root, 'company_code'), 1, 30);
        l_unit_id    := json_num(l_root, 'unit_id', 'Unit ID');
        l_unit_code  := substr(json_str(l_root, 'unit_code'), 1, 30);
        l_loc_id     := json_num(l_root, 'location_id', 'Location ID');
        l_loc_code   := substr(json_str(l_root, 'location_code'), 1, 30);
        l_primary_yn := nvl(upper(json_str(l_root, 'primary_yn')), 'Y');
        l_priority   := nvl(json_num(l_root, 'priority_no', 'Priority Number'), 100);
        l_eff_from   := nvl(json_date(l_root, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to     := json_date(l_root, 'effective_to', 'Effective To');
        l_active_yn  := nvl(upper(json_str(l_root, 'active_yn')), 'Y');

        if l_comp_id is null then l_comp_code := null; end if;
        if l_unit_id is null then l_unit_code := null; end if;
        if l_loc_id  is null then l_loc_code  := null; end if;

        savepoint sp_save_item_expert;

        if l_ie_id is null then
            insert into df_item_expert(
                item_id, emp_id,
                company_id, company_code,
                unit_id, unit_code,
                location_id, location_code,
                primary_yn, priority_no,
                effective_from, effective_to,
                active_yn, created_by)
            values (
                l_item_id, l_emp_id,
                l_comp_id, l_comp_code,
                l_unit_id, l_unit_code,
                l_loc_id, l_loc_code,
                l_primary_yn, l_priority,
                l_eff_from, l_eff_to,
                l_active_yn, l_user)
            returning item_expert_id into l_ie_id;
        else
            update df_item_expert
               set item_id        = l_item_id,
                   emp_id         = l_emp_id,
                   company_id     = l_comp_id,
                   company_code   = l_comp_code,
                   unit_id        = l_unit_id,
                   unit_code      = l_unit_code,
                   location_id    = l_loc_id,
                   location_code  = l_loc_code,
                   primary_yn     = l_primary_yn,
                   priority_no    = l_priority,
                   effective_from = l_eff_from,
                   effective_to   = l_eff_to,
                   active_yn      = l_active_yn
             where item_expert_id = l_ie_id;

            if sql%rowcount = 0 then
                raise_application_error(-20432, 'Item expert assignment not found: ' || l_ie_id);
            end if;
        end if;

        validate_item_expert(l_ie_id);
        p_item_expert_id := l_ie_id;
    exception
        when others then
            rollback to sp_save_item_expert;
            raise;
    end save_item_expert_json;

    -- -------------------------------------------------------------------------
    -- Toggle Item Expert Active Status (Re-validates conflicts on Activation)
    -- -------------------------------------------------------------------------
    procedure toggle_item_expert_active(
        p_item_expert_id in number,
        p_target_yn      in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20427, 'Target active status must be Y or N.');
        end if;

        savepoint sp_toggle_item_expert;

        update df_item_expert
           set active_yn = l_target
         where item_expert_id = p_item_expert_id;

        if sql%rowcount = 0 then
            raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
        end if;

        validate_item_expert(p_item_expert_id);
    exception
        when others then
            rollback to sp_toggle_item_expert;
            raise;
    end toggle_item_expert_active;

    -- -------------------------------------------------------------------------
    -- Promote a Backup Expert to Primary (Atomically demotes conflicting
    -- active Primary expert in the exact same scope and priority window)
    -- -------------------------------------------------------------------------
    procedure promote_expert_primary(
        p_item_expert_id in number
    ) is
        l_ie df_item_expert%rowtype;
    begin
        savepoint sp_promote_expert;

        begin
            select *
              into l_ie
              from df_item_expert
             where item_expert_id = p_item_expert_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
        end;

        -- Demote any active primary expert that shares the exact same item, scope, priority, and overlapping dates
        for dup in (
            select x.item_expert_id, x.priority_no
              from df_item_expert x
             where x.item_expert_id <> l_ie.item_expert_id
               and x.item_id = l_ie.item_id
               and x.active_yn = 'Y'
               and x.primary_yn = 'Y'
               and x.priority_no = l_ie.priority_no
               and nvl(x.company_id, -1)  = nvl(l_ie.company_id, -1)
               and nvl(x.unit_id, -1)     = nvl(l_ie.unit_id, -1)
               and nvl(x.location_id, -1) = nvl(l_ie.location_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ie.effective_from
               and nvl(l_ie.effective_to, date '2999-12-31') >= x.effective_from
        ) loop
            declare
                l_next_prio number;
            begin
                select greatest(dup.priority_no, nvl(max(b.priority_no), dup.priority_no - 10)) + 10
                  into l_next_prio
                  from df_item_expert b
                 where b.item_id = l_ie.item_id
                   and b.active_yn = 'Y'
                   and b.primary_yn = 'N'
                   and nvl(b.company_id, -1)  = nvl(l_ie.company_id, -1)
                   and nvl(b.unit_id, -1)     = nvl(l_ie.unit_id, -1)
                   and nvl(b.location_id, -1) = nvl(l_ie.location_id, -1);

                update df_item_expert
                   set primary_yn  = 'N',
                       priority_no = l_next_prio
                 where item_expert_id = dup.item_expert_id;
            end;
        end loop;

        update df_item_expert
           set primary_yn = 'Y'
         where item_expert_id = l_ie.item_expert_id;

        validate_item_expert(l_ie.item_expert_id);
    exception
        when others then
            rollback to sp_promote_expert;
            raise;
    end promote_expert_primary;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Item Expert (Only When No Route Transactions Used It)
    -- -------------------------------------------------------------------------
    procedure delete_item_expert(
        p_item_expert_id in number,
        p_emp_id         in number default null
    ) is
        l_ie      df_item_expert%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_delete_item_expert;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete item expert assignments');
        l_started := true;

        begin
            select *
              into l_ie
              from df_item_expert
             where item_expert_id = p_item_expert_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20432, 'Item expert assignment not found: ' || p_item_expert_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          join df_purchase p on p.document_id = d.document_id
         where p.primary_item_id = l_ie.item_id
           and (dr.assigned_emp_id = l_ie.emp_id or dr.delegated_from_emp_id = l_ie.emp_id)
           and (l_ie.company_id is null or l_ie.company_id = d.company_id)
           and (l_ie.unit_id is null or l_ie.unit_id = d.unit_id)
           and (l_ie.location_id is null or l_ie.location_id = d.location_id);

        if l_tx_cnt > 0 then
            raise_application_error(-20449,
                'Cannot delete item expert assignment because ' || l_tx_cnt ||
                ' document route transaction(s) have already used this expert for this item. Deactivate or end-date it instead.');
        end if;

        delete from df_item_expert where item_expert_id = p_item_expert_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_delete_item_expert;
            raise;
    end delete_item_expert;

end pkg_df_item_expert_api;
/
