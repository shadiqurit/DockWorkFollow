-- =============================================================================
-- Delegations Setup Studio API (Oracle 19c / APEX 21.2 - Page 114)
-- Objects created:
--   1. V_DF_DELEGATION_ADMIN  (enriched delegation view with From/To employee
--                              details, role scope, effective status, usage)
--   2. PKG_DF_DELEGATION_API  (pure DB validation, overlap/circularity checks,
--                              JSON providers, atomic DML, Super Admin delete)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_114_delegations/p114_delegations_html.sql.
--   - AJAX callbacks live in apex_page_114_delegations/p114_delegations_ajax.sql.
--   - Styles live in apex_page_114_delegations/p114_delegations.css.
--   - Client JS lives in apex_page_114_delegations/p114_delegations_global.js
--     and apex_page_114_delegations/p114_delegations_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_delegation_admin as
select dl.delegation_id,
       dl.from_emp_id,
       fe.employee_code from_emp_code,
       fe.employee_name from_emp_name,
       fe.designation_name from_designation,
       fe.department_name from_department,
       fe.active_yn from_active_yn,
       dl.to_emp_id,
       te.employee_code to_emp_code,
       te.employee_name to_emp_name,
       te.designation_name to_designation,
       te.department_name to_department,
       te.active_yn to_active_yn,
       dl.role_id,
       r.role_code,
       r.role_name,
       case when dl.role_id is null then 'All Roles (Global)' else r.role_name || ' (' || r.role_code || ')' end role_scope_label,
       dl.start_date,
       dl.end_date,
       (dl.end_date - dl.start_date) + 1 duration_days,
       dl.active_yn,
       dl.reason,
       case
           when dl.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < dl.start_date then 'UPCOMING'
           when trunc(sysdate) > dl.end_date then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       (select count(*)
          from df_document_route dr
         where dr.delegated_from_emp_id = dl.from_emp_id
           and dr.assigned_emp_id = dl.to_emp_id
           and (dl.role_id is null or dr.assigned_role_id = dl.role_id)) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                where dr.delegated_from_emp_id = dl.from_emp_id
                  and dr.assigned_emp_id = dl.to_emp_id
                  and (dl.role_id is null or dr.assigned_role_id = dl.role_id)
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       dl.created_by,
       dl.created_at
  from df_delegation dl
  left join v_df_employee fe on fe.employee_id = dl.from_emp_id
  left join v_df_employee te on te.employee_id = dl.to_emp_id
  left join df_role r on r.role_id = dl.role_id;

create or replace package pkg_df_delegation_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Server-side validation (dates, active employees, self-check, overlap, circularity)
    procedure validate_delegation(p_delegation_id in number);

    -- Page 114 initial bootstrap JSON
    function get_page_bootstrap_json return clob;

    -- JSON writer for APEX Ajax Callbacks
    procedure write_dashboard_data_json;

    -- Active employee autocomplete JSON writer
    procedure write_employee_search_json(p_term in varchar2);

    -- Atomic save (create or update DF_DELEGATION)
    procedure save_delegation_json(
        p_payload       in  clob,
        p_delegation_id out number
    );

    -- Toggle active status
    procedure toggle_delegation_active(
        p_delegation_id in number,
        p_target_yn     in varchar2
    );

    -- Super Admin physical delete (only when zero route transactions used it)
    procedure delete_delegation(
        p_delegation_id in number,
        p_emp_id        in number default null
    );
end pkg_df_delegation_api;
/

create or replace package body pkg_df_delegation_api as

    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if p_obj is null or not p_obj.has(p_key) then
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

    function json_num(p_obj in json_object_t, p_key in varchar2, p_label in varchar2) return number is
        l_elem json_element_t;
        l_raw  varchar2(100);
    begin
        if p_obj is null or not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(p_obj.get_string(p_key));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw);
    exception
        when value_error then
            raise_application_error(-20751, p_label || ' must be a valid number.');
    end json_num;

    function json_date(p_obj in json_object_t, p_key in varchar2, p_label in varchar2) return date is
        l_raw varchar2(40) := json_str(p_obj, p_key);
    begin
        if l_raw is null then
            return null;
        end if;
        return to_date(substr(l_raw, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20752, p_label || ' must be a valid date (YYYY-MM-DD).');
    end json_date;

    procedure emit_clob(p_clob in clob) is
        l_len   pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_pos   pls_integer := 1;
        l_chunk pls_integer := 8000;
    begin
        while l_pos <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_pos));
            l_pos := l_pos + l_chunk;
        end loop;
    end emit_clob;

    procedure write_employee_search_json(p_term in varchar2) is
    begin
        pkg_df_step_preview_api.write_employee_search_json(p_term);
    end write_employee_search_json;

    -- -------------------------------------------------------------------------
    -- Validation
    -- -------------------------------------------------------------------------
    procedure validate_delegation(p_delegation_id in number) is
        l_dl      df_delegation%rowtype;
        l_cnt     number;
    begin
        select *
          into l_dl
          from df_delegation
         where delegation_id = p_delegation_id;

        if l_dl.from_emp_id is null or l_dl.to_emp_id is null then
            raise_application_error(-20753, 'Both Delegator (From) and Acting Delegate (To) are required.');
        end if;

        if l_dl.from_emp_id = l_dl.to_emp_id then
            raise_application_error(-20754, 'An employee cannot delegate authority to themselves.');
        end if;

        if l_dl.start_date is null or l_dl.end_date is null then
            raise_application_error(-20755, 'Start Date and End Date are required.');
        end if;

        if l_dl.end_date < l_dl.start_date then
            raise_application_error(-20756, 'End Date cannot be earlier than Start Date.');
        end if;

        if l_dl.active_yn = 'Y' then
            if pkg_df_actor.is_active_employee(l_dl.from_emp_id) <> 'Y' then
                raise_application_error(-20757, 'Delegator (From) employee is inactive or missing.');
            end if;
            if pkg_df_actor.is_active_employee(l_dl.to_emp_id) <> 'Y' then
                raise_application_error(-20758, 'Acting Delegate (To) employee is inactive or missing.');
            end if;

            -- Prevent overlapping active delegations for the same delegator + role scope
            select count(*)
              into l_cnt
              from df_delegation x
             where x.delegation_id <> l_dl.delegation_id
               and x.from_emp_id = l_dl.from_emp_id
               and nvl(x.role_id, -1) = nvl(l_dl.role_id, -1)
               and x.active_yn = 'Y'
               and x.end_date >= l_dl.start_date
               and l_dl.end_date >= x.start_date;

            if l_cnt > 0 then
                raise_application_error(-20759,
                    'Another active delegation already exists for this employee and role scope during the overlapping dates.');
            end if;

            -- Prevent circular A -> B and B -> A active delegation in overlapping dates
            select count(*)
              into l_cnt
              from df_delegation x
             where x.delegation_id <> l_dl.delegation_id
               and x.from_emp_id = l_dl.to_emp_id
               and x.to_emp_id   = l_dl.from_emp_id
               and x.active_yn   = 'Y'
               and (x.role_id is null or l_dl.role_id is null or x.role_id = l_dl.role_id)
               and x.end_date >= l_dl.start_date
               and l_dl.end_date >= x.start_date;

            if l_cnt > 0 then
                raise_application_error(-20760,
                    'Circular delegation detected: the selected delegate is already delegating back to this employee during those dates.');
            end if;
        end if;
    end validate_delegation;

    -- -------------------------------------------------------------------------
    -- JSON Writers
    -- -------------------------------------------------------------------------
    procedure write_dashboard_data_json is
        l_total    number := 0;
        l_current  number := 0;
        l_upcoming number := 0;
        l_expired  number := 0;
        l_inactive number := 0;
    begin
        apex_json.open_array('delegations');
        for r in (
            select *
              from v_df_delegation_admin
             order by case effective_status
                          when 'CURRENT'  then 1
                          when 'UPCOMING' then 2
                          when 'EXPIRED'  then 3
                          else 4
                      end,
                      start_date desc,
                      delegation_id desc
        ) loop
            l_total := l_total + 1;
            if r.effective_status = 'CURRENT' then l_current := l_current + 1;
            elsif r.effective_status = 'UPCOMING' then l_upcoming := l_upcoming + 1;
            elsif r.effective_status = 'EXPIRED' then l_expired := l_expired + 1;
            else l_inactive := l_inactive + 1;
            end if;

            apex_json.open_object;
            apex_json.write('delegation_id',    r.delegation_id);
            apex_json.write('from_emp_id',      r.from_emp_id);
            apex_json.write('from_emp_code',    r.from_emp_code);
            apex_json.write('from_emp_name',    r.from_emp_name);
            apex_json.write('from_designation', r.from_designation);
            apex_json.write('from_department',  r.from_department);
            apex_json.write('from_active_yn',   r.from_active_yn);
            apex_json.write('to_emp_id',        r.to_emp_id);
            apex_json.write('to_emp_code',      r.to_emp_code);
            apex_json.write('to_emp_name',      r.to_emp_name);
            apex_json.write('to_designation',   r.to_designation);
            apex_json.write('to_department',    r.to_department);
            apex_json.write('to_active_yn',     r.to_active_yn);
            apex_json.write('role_id',          r.role_id);
            apex_json.write('role_code',        r.role_code);
            apex_json.write('role_name',        r.role_name);
            apex_json.write('role_scope_label', r.role_scope_label);
            apex_json.write('start_date',       to_char(r.start_date, 'YYYY-MM-DD'));
            apex_json.write('end_date',         to_char(r.end_date, 'YYYY-MM-DD'));
            apex_json.write('start_display',    to_char(r.start_date, 'DD-Mon-YYYY'));
            apex_json.write('end_display',      to_char(r.end_date, 'DD-Mon-YYYY'));
            apex_json.write('duration_days',    r.duration_days);
            apex_json.write('active_yn',        r.active_yn);
            apex_json.write('effective_status', r.effective_status);
            apex_json.write('reason',           r.reason);
            apex_json.write('tx_usage_count',   r.tx_usage_count);
            apex_json.write('can_delete_yn',    r.can_delete_yn);
            apex_json.write('created_by',       r.created_by);
            apex_json.write('created_at',       to_char(r.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_object('kpis');
        apex_json.write('total',    l_total);
        apex_json.write('current',  l_current);
        apex_json.write('upcoming', l_upcoming);
        apex_json.write('expired',  l_expired);
        apex_json.write('inactive', l_inactive);
        apex_json.close_object;
    end write_dashboard_data_json;

    function get_page_bootstrap_json return clob is
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
        l_clob   clob;
    begin
        apex_json.initialize_clob_output(p_preserve => false);
        apex_json.open_object;
        apex_json.write('ok', true);
        apex_json.write('today', to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('is_super_admin_yn', pkg_df_security.is_super_admin);

        write_dashboard_data_json;

        apex_json.open_array('roles');
        for r in (select role_id, role_code, role_name from df_role where active_yn = 'Y' order by role_name) loop
            apex_json.open_object;
            apex_json.write('role_id',   r.role_id);
            apex_json.write('role_code', r.role_code);
            apex_json.write('role_name', r.role_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_object('urls');
        if l_app_id is not null then
            apex_json.write('p104_roles',
                apex_page.get_url(p_application => l_app_id, p_page => 104, p_session => l_sess));
            apex_json.write('p113_preview',
                apex_page.get_url(p_application => l_app_id, p_page => 113, p_session => l_sess));
        end if;
        apex_json.close_object;

        apex_json.close_object;
        l_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Atomic DML
    -- -------------------------------------------------------------------------
    procedure save_delegation_json(
        p_payload       in  clob,
        p_delegation_id out number
    ) is
        l_obj       json_object_t;
        l_id        number;
        l_from_emp  number;
        l_to_emp    number;
        l_role_id   number;
        l_start_dt  date;
        l_end_dt    date;
        l_active_yn varchar2(1);
        l_reason    varchar2(1000);
        l_user      varchar2(255) := coalesce(
                        sys_context('APEX$SESSION', 'APP_USER'),
                        sys_context('USERENV', 'SESSION_USER'),
                        user);
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20750, 'Empty delegation payload.');
        end if;

        l_obj       := json_object_t.parse(p_payload);
        l_id        := json_num(l_obj,  'delegation_id', 'Delegation ID');
        l_from_emp  := json_num(l_obj,  'from_emp_id',   'Delegator (From)');
        l_to_emp    := json_num(l_obj,  'to_emp_id',     'Acting Delegate (To)');
        l_role_id   := json_num(l_obj,  'role_id',       'Role Scope');
        l_start_dt  := json_date(l_obj, 'start_date',    'Start Date');
        l_end_dt    := json_date(l_obj, 'end_date',      'End Date');
        l_active_yn := upper(nvl(json_str(l_obj, 'active_yn'), 'Y'));
        l_reason    := substr(json_str(l_obj, 'reason'), 1, 1000);

        savepoint sp_save_delegation;

        if l_id is null then
            insert into df_delegation(
                from_emp_id, to_emp_id, role_id,
                start_date, end_date, active_yn, reason, created_by)
            values (
                l_from_emp, l_to_emp, l_role_id,
                l_start_dt, l_end_dt, l_active_yn, l_reason, l_user)
            returning delegation_id into l_id;
        else
            update df_delegation
               set from_emp_id = l_from_emp,
                   to_emp_id   = l_to_emp,
                   role_id     = l_role_id,
                   start_date  = l_start_dt,
                   end_date    = l_end_dt,
                   active_yn   = l_active_yn,
                   reason      = l_reason
             where delegation_id = l_id;

            if sql%rowcount = 0 then
                raise_application_error(-20761, 'Delegation record not found: ' || l_id);
            end if;
        end if;

        validate_delegation(l_id);
        p_delegation_id := l_id;
    exception
        when others then
            rollback to sp_save_delegation;
            raise;
    end save_delegation_json;

    procedure toggle_delegation_active(
        p_delegation_id in number,
        p_target_yn     in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20762, 'Active status must be Y or N.');
        end if;

        savepoint sp_toggle_delegation;

        update df_delegation
           set active_yn = l_target
         where delegation_id = p_delegation_id;

        if sql%rowcount = 0 then
            raise_application_error(-20761, 'Delegation record not found: ' || p_delegation_id);
        end if;

        validate_delegation(p_delegation_id);
    exception
        when others then
            rollback to sp_toggle_delegation;
            raise;
    end toggle_delegation_active;

    procedure delete_delegation(
        p_delegation_id in number,
        p_emp_id        in number default null
    ) is
        l_started boolean := false;
    begin
        savepoint sp_del_delegation;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete delegations');
        l_started := true;

        delete from df_delegation where delegation_id = p_delegation_id;
        if sql%rowcount = 0 then
            raise_application_error(-20761, 'Delegation record not found: ' || p_delegation_id);
        end if;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_del_delegation;
            raise;
    end delete_delegation;

end pkg_df_delegation_api;
/
