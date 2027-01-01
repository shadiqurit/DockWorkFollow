-- =============================================================================
-- HR / Organization Reference Views, Security Package, and APEX Reporting Views
-- Master tables referenced:
--   EMPLOYEES, COMPANY, DEPARTMENTS, DESIGNATIONS, BRANCH_DEPO
--   (Both EMPLOYEES.BRANCH_ID [unit] and EMPLOYEES.LOC_ID [location] -> BRANCH_DEPO.ID)
-- =============================================================================

create or replace view v_df_company as
select c.id company_id,
       trim(c.code) company_code,
       trim(c.name) company_name,
       case
           when trim(c.code) is not null and trim(c.name) is not null
           then trim(c.code) || ' - ' || trim(c.name)
           else coalesce(trim(c.name), trim(c.code), 'Company ' || c.id)
       end display_label
  from company c;

create or replace view v_df_department as
select d.id department_id,
       trim(d.dept_name) department_name,
       d.com_id company_id,
       trim(c.code) company_code,
       trim(c.name) company_name,
       case
           when trim(c.code) is not null and trim(d.dept_name) is not null
           then trim(d.dept_name) || ' (' || trim(c.code) || ')'
           else coalesce(trim(d.dept_name), 'Department ' || d.id)
       end display_label
  from departments d
  left join company c on c.id = d.com_id;

create or replace view v_df_designation as
select g.id designation_id,
       trim(g.code) designation_code,
       trim(g.designation) designation_name,
       g.cata,
       g.grade,
       g.sl
  from designations g;

create or replace view v_df_branch_depo as
select b.id branch_depo_id,
       trim(b.code) branch_code,
       trim(b.name) branch_name,
       nvl(b.is_depo, 0) is_depo,
       case when nvl(b.is_depo, 0) = 1 then 'Depo' else 'Branch' end branch_type,
       case
           when trim(b.code) is not null and trim(b.name) is not null
           then trim(b.code) || ' - ' || trim(b.name)
           else coalesce(trim(b.name), trim(b.code), 'Branch ' || b.id)
       end display_label
  from branch_depo b;

create or replace view v_df_employee as
select e.employee_id,
       e.employee_code,
       e.employee_name,
       e.email,
       e.mobile,
       e.department_id,
       trim(dep.dept_name) department_name,
       e.unit_id,
       trim(br.code) unit_code,
       trim(br.name) unit_name,
       e.company_id,
       trim(co.code) company_code,
       trim(co.name) company_name,
       e.location_id,
       trim(loc.code) location_code,
       trim(loc.name) location_name,
       e.designation_id,
       trim(des.code) designation_code,
       trim(des.designation) designation_name,
       e.job_id,
       e.status,
       e.active_yn
  from (
        select e.id employee_id,
               upper(e.emp_id) employee_code,
               trim(e.f_name || ' ' || e.l_name) employee_name,
               e.email, e.mobile, e.dept_id department_id,
               e.branch_id unit_id, e.com_id company_id, e.loc_id location_id,
               e.desig_id designation_id, e.job_id, e.status,
               case when nvl(e.status,0) = 1 then 'Y' else 'N' end active_yn,
               row_number() over(
                   partition by upper(e.emp_id)
                   order by case when nvl(e.status,0) = 1 then 0 else 1 end,
                            e.upd_date desc nulls last, e.id desc) rn
          from employees e
         where e.emp_id is not null
       ) e
  left join company co on co.id = e.company_id
  left join departments dep on dep.id = e.department_id
  left join branch_depo br on br.id = e.unit_id
  left join branch_depo loc on loc.id = e.location_id
  left join designations des on des.id = e.designation_id
 where e.rn = 1;

create or replace view v_df_role_assignment_admin as
select ra.assignment_id,
       ra.role_id,
       r.role_code,
       r.role_name,
       upper(ra.emp_id) emp_id,
       emp.employee_name,
       emp.designation_name,
       emp.email,
       nvl(emp.active_yn, 'N') emp_active_yn,
       ra.company_id,
       coalesce(ra.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       ra.unit_id,
       coalesce(ra.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       ra.location_id,
       coalesce(ra.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       ra.department_id,
       coalesce(ra.department_code, trim(dep.dept_name)) department_code,
       trim(dep.dept_name) department_name,
       (case when ra.company_id is not null then 1 else 0 end +
        case when ra.unit_id is not null then 1 else 0 end +
        case when ra.location_id is not null then 1 else 0 end +
        case when ra.department_id is not null then 1 else 0 end) scope_specificity,
       case
           when ra.company_id is null
            and ra.unit_id is null
            and ra.location_id is null
            and ra.department_id is null
           then 'Global (All Scopes)'
           else ltrim(
               case when ra.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), ra.company_code, trim(co.name), to_char(ra.company_id)) end ||
               case when ra.unit_id is not null
                    then ' / Br:' || coalesce(trim(br.name), trim(br.code), ra.unit_code, to_char(ra.unit_id)) end ||
               case when ra.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), ra.location_code, to_char(ra.location_id)) end ||
               case when ra.department_id is not null
                    then ' / Dept:' || coalesce(trim(dep.dept_name), ra.department_code, to_char(ra.department_id)) end,
               ' /')
       end scope_summary,
       ra.priority_no,
       ra.effective_from,
       ra.effective_to,
       ra.active_yn,
       case
           when ra.active_yn = 'N' then 'INACTIVE'
           when trunc(sysdate) < ra.effective_from then 'FUTURE'
           when ra.effective_to is not null and trunc(sysdate) > ra.effective_to then 'EXPIRED'
           else 'CURRENT'
       end effective_status,
       ra.created_by,
       ra.created_at
  from df_role_assignment ra
  join df_role r on r.role_id = ra.role_id
  left join company co on co.id = ra.company_id
  left join branch_depo br on br.id = ra.unit_id
  left join branch_depo loc on loc.id = ra.location_id
  left join departments dep on dep.id = ra.department_id
  outer apply (
      select trim(e.f_name || ' ' || e.l_name) employee_name,
             trim(des.designation) designation_name,
             e.email,
             case when nvl(e.status, 0) = 1 then 'Y' else 'N' end active_yn
        from employees e
        left join designations des on des.id = e.desig_id
       where upper(e.emp_id) = upper(ra.emp_id)
       order by case when nvl(e.status, 0) = 1 then 0 else 1 end,
                e.upd_date desc nulls last,
                e.id desc
       fetch first 1 row only
  ) emp;

create or replace package pkg_df_security authid definer as
    function current_emp_id return varchar2;
    function has_pending_workflow_task(p_document_id number, p_emp_id varchar2 default null) return varchar2;
    function has_pending_review(p_document_id number, p_emp_id varchar2 default null) return varchar2;
    function can_view_document(p_document_id number, p_emp_id varchar2 default null) return varchar2;
end pkg_df_security;
/

create or replace package body pkg_df_security as
    function current_emp_id return varchar2 is
        l_emp_id varchar2(30);
        l_user varchar2(255) := coalesce(sys_context('APEX$SESSION','APP_USER'),
                                         sys_context('USERENV','SESSION_USER'));
    begin
        -- Optional alias mapping: use this when APP_USER is not EMPLOYEES.EMP_ID.
        begin
            select upper(a.emp_id)
              into l_emp_id
              from df_app_user a
              join employees e on upper(e.emp_id) = upper(a.emp_id)
             where upper(a.app_username) = upper(trim(l_user))
               and a.active_yn = 'Y'
               and nvl(e.status,0) = 1
               and rownum = 1;

            return l_emp_id;
        exception
            when no_data_found then
                null;
        end;

        -- Page 9999 authenticates with EMPLOYEES.EMP_ID, so no alias row is required.
        select upper(e.emp_id)
          into l_emp_id
          from employees e
         where upper(e.emp_id) = upper(trim(l_user))
           and nvl(e.status,0) = 1
           and rownum = 1;

        return l_emp_id;
    exception
        when no_data_found then
            return null;
    end;

    function has_pending_workflow_task(p_document_id number, p_emp_id varchar2 default null) return varchar2 is
        l_count number;
        l_emp varchar2(30) := nvl(upper(trim(p_emp_id)), current_emp_id);
    begin
        select count(*) into l_count from df_task
         where document_id = p_document_id and task_type = 'WORKFLOW'
           and status = 'PENDING' and upper(assigned_to_emp_id) = l_emp;
        return case when l_count > 0 then 'Y' else 'N' end;
    end;

    function has_pending_review(p_document_id number, p_emp_id varchar2 default null) return varchar2 is
        l_count number;
        l_emp varchar2(30) := nvl(upper(trim(p_emp_id)), current_emp_id);
    begin
        select count(*) into l_count from df_task
         where document_id = p_document_id and task_type = 'REVIEW'
           and status = 'PENDING' and upper(assigned_to_emp_id) = l_emp;
        return case when l_count > 0 then 'Y' else 'N' end;
    end;

    function can_view_document(p_document_id number, p_emp_id varchar2 default null) return varchar2 is
        l_count number;
        l_emp varchar2(30) := nvl(upper(trim(p_emp_id)), current_emp_id);
    begin
        if l_emp is null then return 'N'; end if;
        select count(*) into l_count
          from dual
         where exists (select 1 from df_document d
                        where d.document_id = p_document_id and upper(d.creator_emp_id) = l_emp)
            or exists (select 1 from df_task t
                        where t.document_id = p_document_id and upper(t.assigned_to_emp_id) = l_emp)
            or exists (select 1 from df_distribution x
                        where x.document_id = p_document_id and x.recipient_type = 'EMPLOYEE'
                          and upper(x.recipient_emp_id) = l_emp)
            or exists (select 1 from df_distribution x
                         join v_df_employee e on e.employee_code = l_emp
                        where x.document_id = p_document_id
                          and x.recipient_type = 'DEPARTMENT'
                          and x.recipient_dept_id = e.department_id);
        return case when l_count > 0 then 'Y' else 'N' end;
    end;
end pkg_df_security;
/

create or replace view v_df_my_inbox as
select t.task_id, t.document_id, t.route_id, d.document_no, d.subject,
       dt.type_name, r.step_name, r.action_required, d.priority_code,
       d.current_status, t.assigned_at, t.due_at,
       d.creator_emp_id, ce.employee_name creator_name,
       ce.designation_name creator_designation,
       coalesce(trim(dep.dept_name), d.department_code) department_name,
       coalesce(trim(loc.name), d.location_code) location_name,
       round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2) elapsed_hours
  from df_task t
  join df_document d on d.document_id = t.document_id
  join df_document_type dt on dt.type_id = d.type_id
  join df_document_route r on r.route_id = t.route_id
  left join v_df_employee ce on ce.employee_code = upper(d.creator_emp_id)
  left join departments dep on dep.id = d.department_id
  left join branch_depo loc on loc.id = d.location_id
 where t.task_type = 'WORKFLOW' and t.status = 'PENDING'
   and upper(t.assigned_to_emp_id) = pkg_df_security.current_emp_id;

create or replace view v_df_review_inbox as
select t.task_id, t.document_id, t.parent_task_id, d.document_no, d.subject,
       dt.type_name, t.assigned_by_emp_id requested_by_emp_id,
       re.employee_name requested_by_name,
       re.designation_name requested_by_designation,
       t.instruction, t.assigned_at, t.due_at
  from df_task t
  join df_document d on d.document_id = t.document_id
  join df_document_type dt on dt.type_id = d.type_id
  left join v_df_employee re on re.employee_code = upper(t.assigned_by_emp_id)
 where t.task_type = 'REVIEW' and t.status = 'PENDING'
   and upper(t.assigned_to_emp_id) = pkg_df_security.current_emp_id;

create or replace view v_df_my_submitted as
select d.document_id, d.document_no, d.subject, dt.type_name,
       d.current_status, d.current_assignee_emp_id,
       ae.employee_name current_assignee_name,
       d.total_amount, d.currency_code, d.document_date, d.submitted_at, d.approved_at
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join v_df_employee ae on ae.employee_code = upper(d.current_assignee_emp_id)
 where upper(d.creator_emp_id) = pkg_df_security.current_emp_id;

create or replace view v_df_document_tracking as
select d.document_id, d.document_no, d.subject, dt.type_name,
       d.current_status, d.current_assignee_emp_id,
       ae.employee_name current_assignee_name,
       ae.designation_name current_assignee_designation,
       r.step_name current_step_name,
       t.assigned_at pending_since,
       round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2) elapsed_hours,
       d.creator_emp_id,
       ce.employee_name creator_name,
       d.department_id, coalesce(d.department_code, trim(dep.dept_name)) department_code,
       trim(dep.dept_name) department_name,
       d.company_id, coalesce(d.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       d.unit_id, coalesce(d.unit_code, trim(br.code)) unit_code,
       trim(br.name) unit_name,
       d.location_id, coalesce(d.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       d.total_amount, d.currency_code
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join df_document_route r on r.route_id = d.current_route_id
  left join df_task t on t.route_id = d.current_route_id
       and t.task_type = 'WORKFLOW' and t.status in ('PENDING','WAITING_REVIEW')
  left join v_df_employee ce on ce.employee_code = upper(d.creator_emp_id)
  left join v_df_employee ae on ae.employee_code = upper(d.current_assignee_emp_id)
  left join company co on co.id = d.company_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo br on br.id = d.unit_id
  left join branch_depo loc on loc.id = d.location_id;

create or replace view v_df_document_timeline as
select h.action_id, h.document_id, h.action_at, h.action_type,
       h.action_by_emp_id, by_emp.employee_name action_by_name,
       by_emp.designation_name action_by_designation,
       h.action_to_emp_id, to_emp.employee_name action_to_name,
       to_emp.designation_name action_to_designation,
       h.comments,
       h.from_status, h.to_status, r.step_no, r.step_name
  from df_action_history h
  left join df_document_route r on r.route_id = h.route_id
  left join v_df_employee by_emp on by_emp.employee_code = upper(h.action_by_emp_id)
  left join v_df_employee to_emp on to_emp.employee_code = upper(h.action_to_emp_id);

create or replace view v_df_route_status as
select r.route_id, r.document_id, r.route_version_no, r.step_no, r.step_name, r.step_type,
       r.action_required, r.assigned_emp_id, e.employee_name assigned_employee_name,
       e.designation_name assigned_designation,
       ro.role_code, ro.role_name,
       r.delegated_from_emp_id, r.status, r.is_final_yn,
       r.started_at, r.completed_at
  from df_document_route r
  join df_document d on d.document_id = r.document_id
                     and r.route_version_no = d.version_no
  left join df_role ro on ro.role_id = r.assigned_role_id
  left join v_df_employee e on e.employee_code = upper(r.assigned_emp_id);

create or replace view v_df_route_history as
select r.route_id, r.document_id, r.route_version_no, r.step_no, r.step_name, r.step_type,
       r.action_required, r.assigned_emp_id, e.employee_name assigned_employee_name,
       e.designation_name assigned_designation,
       ro.role_code, ro.role_name,
       r.delegated_from_emp_id, r.status, r.is_final_yn,
       case when r.route_version_no = d.version_no then 'Y' else 'N' end is_current_version_yn,
       r.started_at, r.completed_at
  from df_document_route r
  join df_document d on d.document_id = r.document_id
  left join df_role ro on ro.role_id = r.assigned_role_id
  left join v_df_employee e on e.employee_code = upper(r.assigned_emp_id);

create or replace view v_df_received_documents as
select x.distribution_id, x.document_id, d.document_no, d.subject,
       dt.type_name, x.recipient_type, x.recipient_dept_id,
       coalesce(x.recipient_dept_code, trim(dep.dept_name)) recipient_dept_code,
       trim(dep.dept_name) recipient_dept_name,
       x.sent_by_emp_id, se.employee_name sent_by_name,
       x.sent_at, x.delivery_status,
       x.viewed_at, x.acknowledged_at, x.message
  from df_distribution x
  join df_document d on d.document_id = x.document_id
  join df_document_type dt on dt.type_id = d.type_id
  left join departments dep on dep.id = x.recipient_dept_id
  left join v_df_employee se on se.employee_code = upper(x.sent_by_emp_id)
 where (x.recipient_type = 'EMPLOYEE'
        and upper(x.recipient_emp_id) = pkg_df_security.current_emp_id)
    or (x.recipient_type = 'DEPARTMENT'
        and x.recipient_dept_id = (
            select e.department_id
              from v_df_employee e
             where e.employee_code = pkg_df_security.current_emp_id));

create or replace view v_df_dashboard_counts as
select
    (select count(*) from df_task where task_type = 'WORKFLOW' and status = 'PENDING'
      and upper(assigned_to_emp_id) = pkg_df_security.current_emp_id) my_pending,
    (select count(*) from df_task where task_type = 'REVIEW' and status = 'PENDING'
      and upper(assigned_to_emp_id) = pkg_df_security.current_emp_id) review_requests,
    (select count(*) from df_document where current_status = 'RETURNED'
      and upper(current_assignee_emp_id) = pkg_df_security.current_emp_id) returned_documents,
    (select count(*) from df_document where current_status = 'DRAFT'
      and upper(creator_emp_id) = pkg_df_security.current_emp_id) my_drafts,
    (select count(*) from df_document where current_status = 'APPROVED'
      and approved_at >= trunc(systimestamp)) approved_today
from dual;
