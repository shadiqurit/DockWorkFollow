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
select e.id employee_id,
       upper(e.emp_id) employee_code,
       trim(e.f_name || ' ' || e.l_name) employee_name,
       e.email,
       e.mobile,
       e.dept_id department_id,
       trim(dep.dept_name) department_name,
       e.branch_id unit_id,
       trim(br.code) unit_code,
       trim(br.name) unit_name,
       e.com_id company_id,
       trim(co.code) company_code,
       trim(co.name) company_name,
       e.loc_id location_id,
       trim(loc.code) location_code,
       trim(loc.name) location_name,
       e.desig_id designation_id,
       trim(des.code) designation_code,
       trim(des.designation) designation_name,
       e.job_id,
       e.user_grp,
       case when nvl(e.user_grp, 0) = 1 then 'Y' else 'N' end is_super_admin_yn,
       e.status,
       case when nvl(e.status,0) = 1 then 'Y' else 'N' end active_yn
  from employees e
  left join company co on co.id = e.com_id
  left join departments dep on dep.id = e.dept_id
  left join branch_depo br on br.id = e.branch_id
  left join branch_depo loc on loc.id = e.loc_id
  left join designations des on des.id = e.desig_id;

create or replace view v_df_role_assignment_admin as
select ra.assignment_id,
       ra.role_id,
       r.role_code,
       r.role_name,
       ra.emp_id,
       upper(e.emp_id) emp_code,
       trim(e.f_name || ' ' || e.l_name) employee_name,
       trim(des.designation) designation_name,
       e.email,
       case when nvl(e.status, 0) = 1 then 'Y' else 'N' end emp_active_yn,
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
       (select count(*)
          from df_document_route dr
          join df_document d on d.document_id = dr.document_id
          left join employees ce on ce.id = d.creator_emp_id
         where dr.assigned_role_id = ra.role_id
           and (dr.assigned_emp_id = ra.emp_id or dr.delegated_from_emp_id = ra.emp_id)
           and (ra.company_id is null or ra.company_id = nvl(d.company_id, ce.com_id))
           and (ra.unit_id is null or ra.unit_id = nvl(d.unit_id, ce.branch_id))
           and (ra.location_id is null or ra.location_id = nvl(d.location_id, ce.loc_id))
           and (ra.department_id is null or ra.department_id = d.department_id or ra.department_id = ce.dept_id)) tx_usage_count,
       case
           when exists (
               select 1
                 from df_document_route dr
                 join df_document d on d.document_id = dr.document_id
                 left join employees ce on ce.id = d.creator_emp_id
                where dr.assigned_role_id = ra.role_id
                  and (dr.assigned_emp_id = ra.emp_id or dr.delegated_from_emp_id = ra.emp_id)
                  and (ra.company_id is null or ra.company_id = nvl(d.company_id, ce.com_id))
                  and (ra.unit_id is null or ra.unit_id = nvl(d.unit_id, ce.branch_id))
                  and (ra.location_id is null or ra.location_id = nvl(d.location_id, ce.loc_id))
                  and (ra.department_id is null or ra.department_id = d.department_id or ra.department_id = ce.dept_id)
           ) then 'N'
           else 'Y'
       end can_delete_yn,
       ra.created_by,
       ra.created_at
  from df_role_assignment ra
  join df_role r on r.role_id = ra.role_id
  left join employees e on e.id = ra.emp_id
  left join designations des on des.id = e.desig_id
  left join company co on co.id = ra.company_id
  left join branch_depo br on br.id = ra.unit_id
  left join branch_depo loc on loc.id = ra.location_id
  left join departments dep on dep.id = ra.department_id;

-- PKG_DF_SECURITY is defined in 03_core_packages.sql so core document/workflow
-- packages and all APEX views/APIs share one canonical security package.

create or replace view v_df_my_inbox as
select t.task_id, t.document_id, t.route_id, d.document_no, d.subject,
       dt.type_name, r.step_name, r.action_required, d.priority_code,
       d.current_status, t.assigned_at, t.due_at,
       d.creator_emp_id, ce.employee_code creator_emp_code,
       ce.employee_name creator_name,
       ce.designation_name creator_designation,
       coalesce(trim(dep.dept_name), d.department_code) department_name,
       coalesce(trim(loc.name), d.location_code) location_name,
       round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2) elapsed_hours
  from df_task t
  join df_document d on d.document_id = t.document_id
  join df_document_type dt on dt.type_id = d.type_id
  join df_document_route r on r.route_id = t.route_id
  left join v_df_employee ce on ce.employee_id = d.creator_emp_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo loc on loc.id = d.location_id
 where t.task_type = 'WORKFLOW' and t.status = 'PENDING'
   and t.assigned_to_emp_id = pkg_df_security.current_emp_id;

create or replace view v_df_review_inbox as
select t.task_id, t.document_id, t.parent_task_id, d.document_no, d.subject,
       dt.type_name, t.assigned_by_emp_id requested_by_emp_id,
       re.employee_code requested_by_emp_code,
       re.employee_name requested_by_name,
       re.designation_name requested_by_designation,
       t.instruction, t.assigned_at, t.due_at
  from df_task t
  join df_document d on d.document_id = t.document_id
  join df_document_type dt on dt.type_id = d.type_id
  left join v_df_employee re on re.employee_id = t.assigned_by_emp_id
 where t.task_type = 'REVIEW' and t.status = 'PENDING'
   and t.assigned_to_emp_id = pkg_df_security.current_emp_id;

create or replace view v_df_my_submitted as
select d.document_id, d.document_no, d.subject, dt.type_name,
       d.current_status, d.current_assignee_emp_id,
       ae.employee_code current_assignee_emp_code,
       ae.employee_name current_assignee_name,
       d.total_amount, d.currency_code, d.document_date, d.submitted_at, d.approved_at
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join v_df_employee ae on ae.employee_id = d.current_assignee_emp_id
 where d.creator_emp_id = pkg_df_security.current_emp_id;

create or replace view v_df_document_tracking as
select d.document_id, d.document_no, d.subject, dt.type_name,
       d.current_status, d.current_assignee_emp_id,
       ae.employee_code current_assignee_emp_code,
       ae.employee_name current_assignee_name,
       ae.designation_name current_assignee_designation,
       r.step_name current_step_name,
       t.assigned_at pending_since,
       round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2) elapsed_hours,
       d.creator_emp_id,
       ce.employee_code creator_emp_code,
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
  left join v_df_employee ce on ce.employee_id = d.creator_emp_id
  left join v_df_employee ae on ae.employee_id = d.current_assignee_emp_id
  left join company co on co.id = d.company_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo br on br.id = d.unit_id
  left join branch_depo loc on loc.id = d.location_id;

create or replace view v_df_document_timeline as
select h.action_id, h.document_id, h.action_at, h.action_type,
       h.action_by_emp_id, by_emp.employee_code action_by_emp_code,
       by_emp.employee_name action_by_name,
       by_emp.designation_name action_by_designation,
       h.action_to_emp_id, to_emp.employee_code action_to_emp_code,
       to_emp.employee_name action_to_name,
       to_emp.designation_name action_to_designation,
       h.comments,
       h.from_status, h.to_status, r.step_no, r.step_name
  from df_action_history h
  left join df_document_route r on r.route_id = h.route_id
  left join v_df_employee by_emp on by_emp.employee_id = h.action_by_emp_id
  left join v_df_employee to_emp on to_emp.employee_id = h.action_to_emp_id;

create or replace view v_df_route_status as
select r.route_id, r.document_id, r.route_version_no, r.step_no, r.step_name, r.step_type,
       r.action_required, r.assigned_emp_id, e.employee_code assigned_emp_code,
       e.employee_name assigned_employee_name,
       e.designation_name assigned_designation,
       ro.role_code, ro.role_name,
       r.delegated_from_emp_id, de.employee_code delegated_from_emp_code,
       de.employee_name delegated_from_name,
       r.status, r.is_final_yn,
       r.started_at, r.completed_at
  from df_document_route r
  join df_document d on d.document_id = r.document_id
                     and r.route_version_no = d.version_no
  left join df_role ro on ro.role_id = r.assigned_role_id
  left join v_df_employee e on e.employee_id = r.assigned_emp_id
  left join v_df_employee de on de.employee_id = r.delegated_from_emp_id;

create or replace view v_df_route_history as
select r.route_id, r.document_id, r.route_version_no, r.step_no, r.step_name, r.step_type,
       r.action_required, r.assigned_emp_id, e.employee_code assigned_emp_code,
       e.employee_name assigned_employee_name,
       e.designation_name assigned_designation,
       ro.role_code, ro.role_name,
       r.delegated_from_emp_id, de.employee_code delegated_from_emp_code,
       de.employee_name delegated_from_name,
       r.status, r.is_final_yn,
       case when r.route_version_no = d.version_no then 'Y' else 'N' end is_current_version_yn,
       r.started_at, r.completed_at
  from df_document_route r
  join df_document d on d.document_id = r.document_id
  left join df_role ro on ro.role_id = r.assigned_role_id
  left join v_df_employee e on e.employee_id = r.assigned_emp_id
  left join v_df_employee de on de.employee_id = r.delegated_from_emp_id;

create or replace view v_df_received_documents as
select x.distribution_id, x.document_id, d.document_no, d.subject,
       dt.type_name, x.recipient_type, x.recipient_dept_id,
       coalesce(x.recipient_dept_code, trim(dep.dept_name)) recipient_dept_code,
       trim(dep.dept_name) recipient_dept_name,
       x.sent_by_emp_id, se.employee_code sent_by_emp_code,
       se.employee_name sent_by_name,
       x.sent_at, x.delivery_status,
       x.viewed_at, x.acknowledged_at, x.message
  from df_distribution x
  join df_document d on d.document_id = x.document_id
  join df_document_type dt on dt.type_id = d.type_id
  left join departments dep on dep.id = x.recipient_dept_id
  left join v_df_employee se on se.employee_id = x.sent_by_emp_id
 where (x.recipient_type = 'EMPLOYEE'
        and x.recipient_emp_id = pkg_df_security.current_emp_id)
    or (x.recipient_type = 'DEPARTMENT'
        and x.recipient_dept_id = (
            select e.department_id
              from v_df_employee e
             where e.employee_id = pkg_df_security.current_emp_id));

create or replace view v_df_dashboard_counts as
select
    (select count(*) from df_task where task_type = 'WORKFLOW' and status = 'PENDING'
      and assigned_to_emp_id = pkg_df_security.current_emp_id) my_pending,
    (select count(*) from df_task where task_type = 'REVIEW' and status = 'PENDING'
      and assigned_to_emp_id = pkg_df_security.current_emp_id) review_requests,
    (select count(*) from df_document where current_status = 'RETURNED'
      and current_assignee_emp_id = pkg_df_security.current_emp_id) returned_documents,
    (select count(*) from df_document where current_status = 'DRAFT'
      and creator_emp_id = pkg_df_security.current_emp_id) my_drafts,
    (select count(*) from df_document where current_status = 'APPROVED'
      and approved_at >= trunc(systimestamp)) approved_today
from dual;
