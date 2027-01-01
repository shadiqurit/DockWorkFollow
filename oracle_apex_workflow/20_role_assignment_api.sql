-- =============================================================================
-- Roles and Role Assignments Master Setup API (Oracle 19c / APEX 21.2 - Pages 104 and 105)
-- Objects created:
--   1. V_DF_ROLE_ADMIN  (role master view with coverage, assignment, and workflow usage counts)
--   2. PKG_DF_ROLE_API  (pure DB validation, JSON providers, HR employee search, atomic DML)
--
-- Existing views leveraged (no breaking changes):
--   - V_DF_ROLE_ASSIGNMENT_ADMIN (from 07_apex_views.sql / df_role_assignment.sql)
--   - V_DF_COMPANY, V_DF_BRANCH_DEPO, V_DF_DEPARTMENT (from 07_apex_views.sql)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI files live under apex_pages_104_105_roles/.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_role_admin as
select r.role_id,
       r.role_code,
       r.role_name,
       r.active_yn,
       case
           when upper(r.role_code) in ('DEPT_HEAD', 'CONCERNED_ED') then 'Y'
           else 'N'
       end is_system_role_yn,
       (select count(*)
          from v_df_role_assignment_admin ra
         where ra.role_id = r.role_id
           and ra.effective_status = 'CURRENT'
           and ra.emp_active_yn = 'Y') current_assignment_count,
       (select count(*)
          from df_role_assignment ra
         where ra.role_id = r.role_id) total_assignment_count,
       (select count(*)
          from df_workflow_step ws
         where (ws.actor_type = 'ROLE' and upper(ws.actor_id) = upper(r.role_code))
            or (ws.actor_type = 'DEPT_HEAD' and upper(r.role_code) = 'DEPT_HEAD')
            or (ws.actor_type = 'CONCERNED_ED' and upper(r.role_code) = 'CONCERNED_ED')) workflow_step_usage_count,
       (select count(*)
          from df_approval_rule_step ars
         where (ars.actor_type = 'ROLE' and upper(ars.actor_id) = upper(r.role_code))
            or (ars.actor_type = 'DEPT_HEAD' and upper(r.role_code) = 'DEPT_HEAD')
            or (ars.actor_type = 'CONCERNED_ED' and upper(r.role_code) = 'CONCERNED_ED')) approval_step_usage_count,
       (select count(*)
          from df_document_route dr
         where dr.assigned_role_id = r.role_id) route_usage_count,
       case
           when upper(r.role_code) in ('DEPT_HEAD', 'CONCERNED_ED')
             or exists (select 1 from df_role_assignment ra where ra.role_id = r.role_id)
             or exists (select 1 from df_document_route dr where dr.assigned_role_id = r.role_id)
             or exists (select 1 from df_workflow_step ws
                         where ws.actor_type = 'ROLE' and upper(ws.actor_id) = upper(r.role_code))
             or exists (select 1 from df_approval_rule_step ars
                         where ars.actor_type = 'ROLE' and upper(ars.actor_id) = upper(r.role_code))
           then 'Y'
           else 'N'
       end code_locked_yn,
       case
           when r.active_yn = 'N' then 'INACTIVE'
           when not exists (
               select 1
                 from v_df_role_assignment_admin ra
                where ra.role_id = r.role_id
                  and ra.effective_status = 'CURRENT'
                  and ra.emp_active_yn = 'Y'
           ) then 'UNASSIGNED'
           else 'COVERED'
       end coverage_status,
       case
           when upper(r.role_code) in ('DEPT_HEAD', 'CONCERNED_ED')
             or exists (select 1 from df_role_assignment ra where ra.role_id = r.role_id)
             or exists (select 1 from df_delegation dl where dl.role_id = r.role_id)
             or exists (select 1 from df_document_route dr where dr.assigned_role_id = r.role_id)
             or exists (select 1 from df_workflow_step ws
                         where ws.actor_type = 'ROLE' and upper(ws.actor_id) = upper(r.role_code))
             or exists (select 1 from df_approval_rule_step ars
                         where ars.actor_type = 'ROLE' and upper(ars.actor_id) = upper(r.role_code))
           then 'N'
           else 'Y'
       end can_delete_yn,
       r.created_by,
       r.created_at
  from df_role r;

create or replace package pkg_df_role_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Server-side validations
    procedure validate_role(p_role_id in number);
    procedure validate_role_assignment(p_assignment_id in number);

    -- Page 104 (Roles Master) bootstrap and JSON writer
    function get_roles_bootstrap_json return clob;
    procedure write_roles_data_json;

    -- Page 105 (Role Assignments) bootstrap, JSON writer, and HR employee search
    function get_role_assignments_bootstrap_json(p_filter_role_id in number default null) return clob;
    procedure write_role_assignments_data_json;
    procedure write_employee_search_json(p_query in varchar2);

    -- Transactional Role operations (Page 104)
    procedure save_role_json(
        p_payload in  clob,
        p_role_id out number
    );

    procedure toggle_role_active(
        p_role_id   in number,
        p_target_yn in varchar2
    );

    procedure delete_role(
        p_role_id in number,
        p_emp_id  in number default null
    );

    -- Transactional Role Assignment operations (Page 105)
    procedure save_role_assignment_json(
        p_payload       in  clob,
        p_assignment_id out number
    );

    procedure toggle_assignment_active(
        p_assignment_id in number,
        p_target_yn     in varchar2
    );

    procedure delete_role_assignment(
        p_assignment_id in number,
        p_emp_id        in number default null
    );

    -- Super Admin delete helpers for Delegations and App User aliases
    procedure delete_delegation(
        p_delegation_id in number,
        p_emp_id        in number default null
    );

    procedure delete_app_user(
        p_app_user_id in number,
        p_emp_id      in number default null
    );
end pkg_df_role_api;
/

create or replace package body pkg_df_role_api as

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
                    raise_application_error(-20601, p_field_name || ' must be a valid number.');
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
            raise_application_error(-20602, p_field_name || ' must be a valid date (YYYY-MM-DD).');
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
    -- Server-side Role Validation
    -- -------------------------------------------------------------------------
    procedure validate_role(p_role_id in number) is
        l_role df_role%rowtype;
        l_dup  number;
    begin
        select *
          into l_role
          from df_role
         where role_id = p_role_id;

        if trim(l_role.role_code) is null then
            raise_application_error(-20610, 'Role Code is required.');
        end if;

        if not regexp_like(l_role.role_code, '^[A-Z0-9][A-Z0-9_-]{1,39}$') then
            raise_application_error(-20611,
                'Role Code must be 2-40 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if trim(l_role.role_name) is null then
            raise_application_error(-20612, 'Role Name is required.');
        end if;

        if l_role.active_yn not in ('Y', 'N') then
            raise_application_error(-20613, 'Role Active flag must be Y or N.');
        end if;

        select count(*)
          into l_dup
          from df_role x
         where x.role_id <> l_role.role_id
           and upper(x.role_code) = upper(l_role.role_code);

        if l_dup > 0 then
            raise_application_error(-20614,
                'Another role already uses Role Code "' || l_role.role_code || '".');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20615, 'Role not found: ' || p_role_id);
    end validate_role;

    -- -------------------------------------------------------------------------
    -- Server-side Role Assignment Validation
    -- Mirrors PKG_DF_ACTOR.GET_ROLE_EMPLOYEE resolution rules:
    --   specificity (0..4) DESC -> priority_no ASC -> effective_from DESC -> assignment_id
    -- -------------------------------------------------------------------------
    procedure validate_role_assignment(p_assignment_id in number) is
        l_ra       df_role_assignment%rowtype;
        l_role_cnt number;
        l_emp_cnt  number;
        l_same_emp number;
        l_tie_cnt  number;
    begin
        select *
          into l_ra
          from df_role_assignment
         where assignment_id = p_assignment_id;

        if l_ra.role_id is null then
            raise_application_error(-20620, 'Role is required.');
        end if;

        select count(*)
          into l_role_cnt
          from df_role
         where role_id = l_ra.role_id;

        if l_role_cnt = 0 then
            raise_application_error(-20621, 'Selected Role does not exist.');
        end if;

        if l_ra.emp_id is null then
            raise_application_error(-20622, 'Employee is required.');
        end if;

        if l_ra.priority_no is null
           or l_ra.priority_no < 1
           or l_ra.priority_no <> trunc(l_ra.priority_no) then
            raise_application_error(-20623, 'Priority Number must be a whole number of at least 1.');
        end if;

        if l_ra.effective_from is null then
            raise_application_error(-20624, 'Effective From date is required.');
        end if;

        if l_ra.effective_to is not null and l_ra.effective_to < l_ra.effective_from then
            raise_application_error(-20625, 'Effective To cannot be earlier than Effective From.');
        end if;

        if l_ra.active_yn not in ('Y', 'N') then
            raise_application_error(-20626, 'Active flag must be Y or N.');
        end if;

        -- Validate active HR employee (matches DF_ROLE_ASSIGNMENT_EMPLOYEE_CK trigger)
        select count(*)
          into l_emp_cnt
          from employees e
         where e.id = l_ra.emp_id
           and nvl(e.status, 0) = 1;

        if l_emp_cnt <> 1 then
            raise_application_error(-20627,
                'Employee ID "' || l_ra.emp_id || '" must match one active row in EMPLOYEES.');
        end if;

        if l_ra.active_yn = 'Y' then
            -- Guard 1: Same employee cannot hold overlapping active assignments for the exact same role + scope
            select count(*)
              into l_same_emp
              from df_role_assignment x
             where x.assignment_id <> l_ra.assignment_id
               and x.role_id = l_ra.role_id
               and x.emp_id = l_ra.emp_id
               and x.active_yn = 'Y'
               and nvl(x.company_id, -1)    = nvl(l_ra.company_id, -1)
               and nvl(x.unit_id, -1)       = nvl(l_ra.unit_id, -1)
               and nvl(x.location_id, -1)   = nvl(l_ra.location_id, -1)
               and nvl(x.department_id, -1) = nvl(l_ra.department_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ra.effective_from
               and nvl(l_ra.effective_to, date '2999-12-31') >= x.effective_from;

            if l_same_emp > 0 then
                raise_application_error(-20628,
                    'Employee ID "' || l_ra.emp_id ||
                    '" already has an overlapping active assignment for this role and exact organizational scope.');
            end if;

            -- Guard 2: Prevent ambiguous resolution ties (same role, exact scope, same priority, overlapping dates)
            select count(*)
              into l_tie_cnt
              from df_role_assignment x
             where x.assignment_id <> l_ra.assignment_id
               and x.role_id = l_ra.role_id
               and x.active_yn = 'Y'
               and x.priority_no = l_ra.priority_no
               and nvl(x.company_id, -1)    = nvl(l_ra.company_id, -1)
               and nvl(x.unit_id, -1)       = nvl(l_ra.unit_id, -1)
               and nvl(x.location_id, -1)   = nvl(l_ra.location_id, -1)
               and nvl(x.department_id, -1) = nvl(l_ra.department_id, -1)
               and nvl(x.effective_to, date '2999-12-31') >= l_ra.effective_from
               and nvl(l_ra.effective_to, date '2999-12-31') >= x.effective_from;

            if l_tie_cnt > 0 then
                raise_application_error(-20629,
                    'Another active assignment already exists for this role, exact scope, priority (' ||
                    l_ra.priority_no || '), and overlapping dates. Use a distinct Priority number or end-date the previous assignment.');
            end if;
        end if;
    exception
        when no_data_found then
            raise_application_error(-20630, 'Role assignment not found: ' || p_assignment_id);
    end validate_role_assignment;

    -- -------------------------------------------------------------------------
    -- Page 104 JSON Data Writer (KPIs + Roles)
    -- -------------------------------------------------------------------------
    procedure write_roles_data_json is
        l_total_roles       number := 0;
        l_active_roles      number := 0;
        l_covered_roles     number := 0;
        l_unassigned_roles  number := 0;
        l_curr_assignments  number := 0;
    begin
        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when coverage_status = 'COVERED' then 1 end),
               count(case when coverage_status = 'UNASSIGNED' then 1 end),
               nvl(sum(current_assignment_count), 0)
          into l_total_roles, l_active_roles, l_covered_roles, l_unassigned_roles, l_curr_assignments
          from v_df_role_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_roles',        l_total_roles);
        apex_json.write('active_roles',       l_active_roles);
        apex_json.write('covered_roles',      l_covered_roles);
        apex_json.write('unassigned_roles',   l_unassigned_roles);
        apex_json.write('curr_assignments',   l_curr_assignments);
        apex_json.close_object;

        apex_json.open_array('roles');
        for r in (
            select *
              from v_df_role_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      case when is_system_role_yn = 'Y' then 0 else 1 end,
                      upper(role_name),
                      role_id
        ) loop
            apex_json.open_object;
            apex_json.write('role_id',                   r.role_id);
            apex_json.write('role_code',                 r.role_code);
            apex_json.write('role_name',                 r.role_name);
            apex_json.write('active_yn',                 r.active_yn);
            apex_json.write('is_system_role_yn',         r.is_system_role_yn);
            apex_json.write('current_assignment_count',  r.current_assignment_count);
            apex_json.write('total_assignment_count',    r.total_assignment_count);
            apex_json.write('workflow_step_usage_count', r.workflow_step_usage_count);
            apex_json.write('approval_step_usage_count', r.approval_step_usage_count);
            apex_json.write('route_usage_count',         r.route_usage_count);
            apex_json.write('code_locked_yn',            r.code_locked_yn);
            apex_json.write('coverage_status',           r.coverage_status);
            apex_json.write('can_delete_yn',             r.can_delete_yn);
            apex_json.write('created_by',                r.created_by);
            apex_json.write('created_at',                to_char(r.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_roles_data_json;

    function get_roles_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('page105_url', apex_page.get_url(p_page => 105));
        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page113_url', apex_page.get_url(p_page => 113));
        write_roles_data_json;
        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_roles_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Page 105 JSON Data Writer (KPIs + Roles summary + Role Assignments)
    -- -------------------------------------------------------------------------
    procedure write_role_assignments_data_json is
        l_total_asg        number := 0;
        l_curr_asg         number := 0;
        l_non_curr_asg     number := 0;
        l_hr_alerts        number := 0;
        l_unassigned_roles number := 0;
    begin
        select count(*),
               count(case when effective_status = 'CURRENT' then 1 end),
               count(case when effective_status <> 'CURRENT' then 1 end),
               count(case when effective_status = 'CURRENT' and emp_active_yn <> 'Y' then 1 end)
          into l_total_asg, l_curr_asg, l_non_curr_asg, l_hr_alerts
          from v_df_role_assignment_admin;

        select count(*)
          into l_unassigned_roles
          from v_df_role_admin
         where coverage_status = 'UNASSIGNED';

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_assignments',    l_total_asg);
        apex_json.write('current_assignments',  l_curr_asg);
        apex_json.write('non_curr_assignments', l_non_curr_asg);
        apex_json.write('hr_alerts',            l_hr_alerts);
        apex_json.write('unassigned_roles',     l_unassigned_roles);
        apex_json.close_object;

        -- Roles summary (for filters, dropdowns, and uncovered role alerts)
        apex_json.open_array('roles');
        for r in (
            select role_id, role_code, role_name, active_yn,
                   current_assignment_count, coverage_status
              from v_df_role_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      upper(role_name),
                      role_id
        ) loop
            apex_json.open_object;
            apex_json.write('role_id',                  r.role_id);
            apex_json.write('role_code',                r.role_code);
            apex_json.write('role_name',                r.role_name);
            apex_json.write('active_yn',                r.active_yn);
            apex_json.write('current_assignment_count', r.current_assignment_count);
            apex_json.write('coverage_status',          r.coverage_status);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Role Assignments (ordered by runtime resolution precedence within role)
        apex_json.open_array('assignments');
        for a in (
            select *
              from v_df_role_assignment_admin
             order by upper(role_code),
                      case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      scope_specificity desc,
                      priority_no asc,
                      effective_from desc,
                      assignment_id asc
        ) loop
            apex_json.open_object;
            apex_json.write('assignment_id',       a.assignment_id);
            apex_json.write('role_id',             a.role_id);
            apex_json.write('role_code',           a.role_code);
            apex_json.write('role_name',           a.role_name);
            apex_json.write('emp_id',              a.emp_id);
            apex_json.write('emp_code',            nvl(a.emp_code, to_char(a.emp_id)));
            apex_json.write('employee_name',       nvl(a.employee_name, nvl(a.emp_code, to_char(a.emp_id))));
            apex_json.write('designation_name',    a.designation_name);
            apex_json.write('email',               a.email);
            apex_json.write('emp_active_yn',       a.emp_active_yn);
            apex_json.write('company_id',          a.company_id);
            apex_json.write('company_code',        a.company_code);
            apex_json.write('unit_id',             a.unit_id);
            apex_json.write('unit_code',           a.unit_code);
            apex_json.write('location_id',         a.location_id);
            apex_json.write('location_code',       a.location_code);
            apex_json.write('department_id',       a.department_id);
            apex_json.write('department_code',     a.department_code);
            apex_json.write('scope_specificity',   a.scope_specificity);
            apex_json.write('scope_summary',       a.scope_summary);
            apex_json.write('priority_no',         a.priority_no);
            apex_json.write('effective_from',      to_char(a.effective_from, 'YYYY-MM-DD'));
            apex_json.write('effective_to',        to_char(a.effective_to, 'YYYY-MM-DD'));
            apex_json.write('effective_from_disp', to_char(a.effective_from, 'DD-Mon-YYYY'));
            apex_json.write('effective_to_disp',   case when a.effective_to is null then 'Open-ended'
                                                        else to_char(a.effective_to, 'DD-Mon-YYYY') end);
            apex_json.write('active_yn',           a.active_yn);
            apex_json.write('effective_status',    a.effective_status);
            apex_json.write('tx_usage_count',      a.tx_usage_count);
            apex_json.write('can_delete_yn',       a.can_delete_yn);
            apex_json.write('created_by',          a.created_by);
            apex_json.write('created_at',          to_char(a.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_role_assignments_data_json;

    -- -------------------------------------------------------------------------
    -- Fast Active HR Employee Search (capped at 25 rows, includes org scope IDs)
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
    -- Page 105 Bootstrap JSON Provider (HRMS COMPANY, BRANCH_DEPO, DEPARTMENTS)
    -- -------------------------------------------------------------------------
    function get_role_assignments_bootstrap_json(p_filter_role_id in number default null) return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today',          to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('filter_role_id', p_filter_role_id);
        apex_json.write('page104_url',    apex_page.get_url(p_page => 104));
        apex_json.write('page109_url',    apex_page.get_url(p_page => 109));
        apex_json.write('page113_url',    apex_page.get_url(p_page => 113));

        write_role_assignments_data_json;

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
            select department_id, department_name, company_id, display_label
              from v_df_department
             order by display_label, department_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',         d.department_id);
            apex_json.write('code',       d.department_name);
            apex_json.write('company_id', d.company_id);
            apex_json.write('label',      d.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_role_assignments_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Role (DF_ROLE)
    -- -------------------------------------------------------------------------
    procedure save_role_json(
        p_payload in  clob,
        p_role_id out number
    ) is
        l_obj       json_object_t;
        l_role_id   number;
        l_role_code varchar2(40);
        l_role_name varchar2(120);
        l_active_yn varchar2(1);
        l_existing  v_df_role_admin%rowtype;
        l_actor     varchar2(255) := coalesce(
            sys_context('APEX$SESSION', 'APP_USER'),
            sys_context('USERENV', 'SESSION_USER')
        );
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20603, 'Empty role payload.');
        end if;

        l_obj       := json_object_t.parse(p_payload);
        l_role_id   := json_num(l_obj, 'role_id', 'Role ID');
        l_role_code := upper(substr(json_str(l_obj, 'role_code'), 1, 40));
        l_role_name := substr(json_str(l_obj, 'role_name'), 1, 120);
        l_active_yn := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');

        savepoint sp_df_save_role;

        if l_role_id is null then
            insert into df_role (
                role_code,
                role_name,
                active_yn,
                created_by
            ) values (
                l_role_code,
                l_role_name,
                l_active_yn,
                l_actor
            ) returning role_id into l_role_id;
        else
            begin
                select *
                  into l_existing
                  from v_df_role_admin
                 where role_id = l_role_id;
            exception
                when no_data_found then
                    raise_application_error(-20615, 'Role not found: ' || l_role_id);
            end;

            if l_existing.code_locked_yn = 'Y'
               and upper(nvl(l_role_code, '~')) <> upper(l_existing.role_code) then
                raise_application_error(-20616,
                    'Role Code "' || l_existing.role_code ||
                    '" is locked because it is a system role or already referenced by assignments, workflows, or routes.');
            end if;

            update df_role
               set role_code = l_role_code,
                   role_name = l_role_name,
                   active_yn = l_active_yn
             where role_id = l_role_id;
        end if;

        validate_role(l_role_id);
        p_role_id := l_role_id;
    exception
        when dup_val_on_index then
            rollback to sp_df_save_role;
            raise_application_error(-20614, 'Another role already uses Role Code "' || l_role_code || '".');
        when others then
            rollback to sp_df_save_role;
            raise;
    end save_role_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Role
    -- -------------------------------------------------------------------------
    procedure toggle_role_active(
        p_role_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20613, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_role;

        update df_role
           set active_yn = l_target
         where role_id = p_role_id;

        if sql%rowcount = 0 then
            raise_application_error(-20615, 'Role not found: ' || p_role_id);
        end if;

        validate_role(p_role_id);
    exception
        when others then
            rollback to sp_df_toggle_role;
            raise;
    end toggle_role_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Role (Only When Non-System and Zero References/Routes)
    -- -------------------------------------------------------------------------
    procedure delete_role(
        p_role_id in number,
        p_emp_id  in number default null
    ) is
        l_role      df_role%rowtype;
        l_cnt       number;
        l_started   boolean := false;
    begin
        savepoint sp_df_del_role;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete workflow roles');
        l_started := true;

        begin
            select *
              into l_role
              from df_role
             where role_id = p_role_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20615, 'Role not found: ' || p_role_id);
        end;

        if upper(l_role.role_code) in ('DEPT_HEAD', 'CONCERNED_ED') then
            raise_application_error(-20635,
                'System role "' || l_role.role_code || '" cannot be deleted.');
        end if;

        select count(*) into l_cnt from df_document_route where assigned_role_id = p_role_id;
        if l_cnt > 0 then
            raise_application_error(-20636,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' document route transaction(s) reference it. Deactivate it instead.');
        end if;

        select count(*) into l_cnt from df_role_assignment where role_id = p_role_id;
        if l_cnt > 0 then
            raise_application_error(-20637,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' role assignment(s) exist. Delete unused assignments first.');
        end if;

        select count(*) into l_cnt from df_delegation where role_id = p_role_id;
        if l_cnt > 0 then
            raise_application_error(-20638,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' delegation(s) reference it.');
        end if;

        select (select count(*) from df_workflow_step
                 where actor_type = 'ROLE' and upper(actor_id) = upper(l_role.role_code)) +
               (select count(*) from df_approval_rule_step
                 where actor_type = 'ROLE' and upper(actor_id) = upper(l_role.role_code))
          into l_cnt
          from dual;
        if l_cnt > 0 then
            raise_application_error(-20639,
                'Cannot delete role "' || l_role.role_code || '" because ' || l_cnt ||
                ' workflow or approval policy step(s) reference it.');
        end if;

        delete from df_role where role_id = p_role_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_role;
            raise;
    end delete_role;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Role Assignment (DF_ROLE_ASSIGNMENT)
    -- -------------------------------------------------------------------------
    procedure save_role_assignment_json(
        p_payload       in  clob,
        p_assignment_id out number
    ) is
        l_obj            json_object_t;
        l_asg_id         number;
        l_role_id        number;
        l_emp_raw        varchar2(60);
        l_emp_id         number;
        l_company_id     number;
        l_company_code   varchar2(30);
        l_unit_id        number;
        l_unit_code      varchar2(30);
        l_location_id    number;
        l_location_code  varchar2(30);
        l_department_id  number;
        l_department_cd  varchar2(200);
        l_priority_no    number;
        l_eff_from       date;
        l_eff_to         date;
        l_active_yn      varchar2(1);
        l_actor          varchar2(255) := coalesce(
            sys_context('APEX$SESSION', 'APP_USER'),
            sys_context('USERENV', 'SESSION_USER')
        );
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20604, 'Empty role assignment payload.');
        end if;

        l_obj           := json_object_t.parse(p_payload);
        l_asg_id        := json_num(l_obj, 'assignment_id', 'Assignment ID');
        l_role_id       := json_num(l_obj, 'role_id', 'Role');
        l_emp_raw       := trim(json_str(l_obj, 'emp_id'));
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
                        raise_application_error(-20627,
                            'Employee "' || upper(l_emp_raw) || '" was not found as an active row in EMPLOYEES.');
                end;
            end if;
        end if;
        l_company_id    := json_num(l_obj, 'company_id', 'Company');
        l_company_code  := substr(json_str(l_obj, 'company_code'), 1, 30);
        l_unit_id       := json_num(l_obj, 'unit_id', 'Unit');
        l_unit_code     := substr(json_str(l_obj, 'unit_code'), 1, 30);
        l_location_id   := json_num(l_obj, 'location_id', 'Location');
        l_location_code := substr(json_str(l_obj, 'location_code'), 1, 30);
        l_department_id := json_num(l_obj, 'department_id', 'Department');
        l_department_cd := substr(json_str(l_obj, 'department_code'), 1, 200);
        l_priority_no   := nvl(json_num(l_obj, 'priority_no', 'Priority Number'), 100);
        l_eff_from      := nvl(json_date(l_obj, 'effective_from', 'Effective From'), trunc(sysdate));
        l_eff_to        := json_date(l_obj, 'effective_to', 'Effective To');
        l_active_yn     := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');

        -- Resolve canonical organization display codes from HR master tables
        if l_company_id is null then
            l_company_code := null;
        elsif l_company_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_company_code
                  from company
                 where id = l_company_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_unit_id is null then
            l_unit_code := null;
        elsif l_unit_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_unit_code
                  from branch_depo
                 where id = l_unit_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_location_id is null then
            l_location_code := null;
        elsif l_location_code is null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into l_location_code
                  from branch_depo
                 where id = l_location_id;
            exception when no_data_found then null;
            end;
        end if;

        if l_department_id is null then
            l_department_cd := null;
        elsif l_department_cd is null then
            begin
                select substr(trim(dept_name), 1, 200)
                  into l_department_cd
                  from departments
                 where id = l_department_id;
            exception when no_data_found then null;
            end;
        end if;

        savepoint sp_df_save_role_asg;

        if l_asg_id is null then
            insert into df_role_assignment (
                role_id,
                emp_id,
                company_id,
                company_code,
                unit_id,
                unit_code,
                location_id,
                location_code,
                department_id,
                department_code,
                priority_no,
                effective_from,
                effective_to,
                active_yn,
                created_by
            ) values (
                l_role_id,
                l_emp_id,
                l_company_id,
                l_company_code,
                l_unit_id,
                l_unit_code,
                l_location_id,
                l_location_code,
                l_department_id,
                l_department_cd,
                l_priority_no,
                l_eff_from,
                l_eff_to,
                l_active_yn,
                l_actor
            ) returning assignment_id into l_asg_id;
        else
            update df_role_assignment
               set role_id         = l_role_id,
                   emp_id          = l_emp_id,
                   company_id      = l_company_id,
                   company_code    = l_company_code,
                   unit_id         = l_unit_id,
                   unit_code       = l_unit_code,
                   location_id     = l_location_id,
                   location_code   = l_location_code,
                   department_id   = l_department_id,
                   department_code = l_department_cd,
                   priority_no     = l_priority_no,
                   effective_from  = l_eff_from,
                   effective_to    = l_eff_to,
                   active_yn       = l_active_yn
             where assignment_id = l_asg_id;

            if sql%rowcount = 0 then
                raise_application_error(-20630, 'Role assignment not found: ' || l_asg_id);
            end if;
        end if;

        validate_role_assignment(l_asg_id);
        p_assignment_id := l_asg_id;
    exception
        when others then
            rollback to sp_df_save_role_asg;
            raise;
    end save_role_assignment_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Role Assignment
    -- -------------------------------------------------------------------------
    procedure toggle_assignment_active(
        p_assignment_id in number,
        p_target_yn     in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20626, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_role_asg;

        update df_role_assignment
           set active_yn = l_target
         where assignment_id = p_assignment_id;

        if sql%rowcount = 0 then
            raise_application_error(-20630, 'Role assignment not found: ' || p_assignment_id);
        end if;

        validate_role_assignment(p_assignment_id);
    exception
        when others then
            rollback to sp_df_toggle_role_asg;
            raise;
    end toggle_assignment_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Role Assignment (Only When No Route Transactions Used It)
    -- -------------------------------------------------------------------------
    procedure delete_role_assignment(
        p_assignment_id in number,
        p_emp_id        in number default null
    ) is
        l_ra      df_role_assignment%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_df_del_role_asg;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete role assignments');
        l_started := true;

        begin
            select *
              into l_ra
              from df_role_assignment
             where assignment_id = p_assignment_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20630, 'Role assignment not found: ' || p_assignment_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          left join employees ce on ce.id = d.creator_emp_id
         where dr.assigned_role_id = l_ra.role_id
           and (dr.assigned_emp_id = l_ra.emp_id or dr.delegated_from_emp_id = l_ra.emp_id)
           and (l_ra.company_id is null or l_ra.company_id = nvl(d.company_id, ce.com_id))
           and (l_ra.unit_id is null or l_ra.unit_id = nvl(d.unit_id, ce.branch_id))
           and (l_ra.location_id is null or l_ra.location_id = nvl(d.location_id, ce.loc_id))
           and (l_ra.department_id is null or l_ra.department_id = d.department_id or l_ra.department_id = ce.dept_id);

        if l_tx_cnt > 0 then
            raise_application_error(-20640,
                'Cannot delete role assignment because ' || l_tx_cnt ||
                ' document route transaction(s) have already used this assignment. Deactivate or end-date it instead.');
        end if;

        delete from df_role_assignment where assignment_id = p_assignment_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_role_asg;
            raise;
    end delete_role_assignment;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Delegation (Only When No Route Used This Delegation)
    -- -------------------------------------------------------------------------
    procedure delete_delegation(
        p_delegation_id in number,
        p_emp_id        in number default null
    ) is
        l_dl      df_delegation%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_df_del_delegation;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete delegations');
        l_started := true;

        begin
            select *
              into l_dl
              from df_delegation
             where delegation_id = p_delegation_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20641, 'Delegation not found: ' || p_delegation_id);
        end;

        select count(*)
          into l_tx_cnt
          from df_document_route dr
         where dr.delegated_from_emp_id = l_dl.from_emp_id
           and dr.assigned_emp_id = l_dl.to_emp_id
           and (l_dl.role_id is null or dr.assigned_role_id = l_dl.role_id);

        if l_tx_cnt > 0 then
            raise_application_error(-20642,
                'Cannot delete delegation because ' || l_tx_cnt ||
                ' document route transaction(s) were delegated through it. Deactivate it instead.');
        end if;

        delete from df_delegation where delegation_id = p_delegation_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_delegation;
            raise;
    end delete_delegation;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete App User Alias (Only When No Document/History Used It)
    -- -------------------------------------------------------------------------
    procedure delete_app_user(
        p_app_user_id in number,
        p_emp_id      in number default null
    ) is
        l_au      df_app_user%rowtype;
        l_tx_cnt  number;
        l_started boolean := false;
    begin
        savepoint sp_df_del_app_user;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete app user mappings');
        l_started := true;

        begin
            select *
              into l_au
              from df_app_user
             where app_user_id = p_app_user_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20643, 'App user mapping not found: ' || p_app_user_id);
        end;

        select (select count(*) from df_document where upper(created_by) = upper(l_au.app_username)) +
               (select count(*) from df_action_history where upper(app_user) = upper(l_au.app_username))
          into l_tx_cnt
          from dual;

        if l_tx_cnt > 0 then
            raise_application_error(-20644,
                'Cannot delete app user mapping "' || l_au.app_username || '" because ' || l_tx_cnt ||
                ' document or history transaction(s) reference this username. Deactivate it instead.');
        end if;

        delete from df_app_user where app_user_id = p_app_user_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_app_user;
            raise;
    end delete_app_user;

end pkg_df_role_api;
/
