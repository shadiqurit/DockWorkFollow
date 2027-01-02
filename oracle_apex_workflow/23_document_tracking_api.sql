-- =============================================================================
-- Document List and Live Tracking Studio API (Oracle 19c / APEX 21.2 - Page 133)
-- Objects created:
--   1. V_DF_TRACKING_LIST        (enriched document list with current holder,
--                                 active reviewer, step progress, wait hours,
--                                 and role-scoped visibility flags)
--   2. PKG_DF_TRACKING_API       (pure DB JSON providers for Page 133 bootstrap,
--                                 filtered list refresh, and single-document
--                                 route + timeline + detail inspection)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_133_document_tracking/p133_document_tracking_html.sql.
--   - AJAX callbacks live in apex_page_133_document_tracking/p133_document_tracking_ajax.sql.
--   - Styles live in apex_page_133_document_tracking/p133_document_tracking.css.
--   - Client JS lives in apex_page_133_document_tracking/p133_document_tracking_global.js
--     and apex_page_133_document_tracking/p133_document_tracking_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_tracking_list as
select d.document_id,
       d.document_no,
       d.type_id,
       dt.type_code,
       dt.type_name,
       dt.is_purchase_yn,
       d.subject,
       d.document_date,
       d.priority_code,
       d.confidentiality_level,
       d.current_status,
       d.version_no,
       d.total_amount,
       d.currency_code,
       d.creator_emp_id,
       ce.employee_code creator_emp_code,
       ce.employee_name creator_name,
       ce.designation_name creator_designation,
       d.department_id,
       coalesce(trim(dep.dept_name), d.department_code) department_name,
       d.company_id,
       coalesce(trim(co.code), d.company_code) company_code,
       trim(co.name) company_name,
       d.unit_id,
       coalesce(trim(br.name), d.unit_code) unit_name,
       d.location_id,
       coalesce(trim(loc.name), d.location_code) location_name,
       d.current_route_id,
       r.step_no current_step_no,
       r.step_name current_step_name,
       r.action_required current_action_required,
       d.current_assignee_emp_id,
       ae.employee_code current_assignee_emp_code,
       ae.employee_name current_assignee_name,
       ae.designation_name current_assignee_designation,
       t.assigned_at pending_since,
       case
           when d.current_status in ('IN_PROCESS', 'UNDER_REVIEW', 'RETURNED')
            and t.assigned_at is not null
           then round((cast(systimestamp as date) - cast(t.assigned_at as date)) * 24, 2)
           when d.current_status = 'RETURNED' and d.current_route_id is null
           then round((cast(systimestamp as date) - cast(nvl(d.updated_at, d.created_at) as date)) * 24, 2)
           else null
       end elapsed_hours,
       -- Active review info (when status = UNDER_REVIEW)
       rev.assigned_to_emp_id active_reviewer_emp_id,
       re.employee_code active_reviewer_code,
       re.employee_name active_reviewer_name,
       rev.assigned_at review_since,
       -- Step progress for current route version
       (select count(*)
          from df_document_route dr
         where dr.document_id = d.document_id
           and dr.route_version_no = d.version_no
           and dr.status <> 'CANCELLED') total_steps,
       (select count(*)
          from df_document_route dr
         where dr.document_id = d.document_id
           and dr.route_version_no = d.version_no
           and dr.status = 'COMPLETED') completed_steps,
       -- Attachment and purchase counts
       (select count(*)
          from df_document_attachment da
         where da.document_id = d.document_id) attachment_count,
       p.primary_item_id,
       it.item_name primary_item_name,
       -- Flags relative to current logged-in user
       case when d.creator_emp_id = pkg_df_security.current_emp_id then 'Y' else 'N' end is_mine_yn,
       case
           when exists (
               select 1
                 from df_task ut
                where ut.document_id = d.document_id
                  and ut.status = 'PENDING'
                  and ut.assigned_to_emp_id = pkg_df_security.current_emp_id
           )
           or (d.current_status = 'RETURNED'
               and d.current_route_id is null
               and d.creator_emp_id = pkg_df_security.current_emp_id)
           then 'Y'
           else 'N'
       end action_needed_yn,
       case
           when d.creator_emp_id = pkg_df_security.current_emp_id
            and (d.current_status = 'DRAFT'
                 or (d.current_status = 'RETURNED' and d.current_route_id is null))
           then 'Y'
           else 'N'
       end can_edit_yn,
       d.created_at,
       d.updated_at,
       d.submitted_at,
       d.approved_at,
       d.closed_at
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join df_document_route r on r.route_id = d.current_route_id
  left join df_task t
         on t.route_id = d.current_route_id
        and t.task_type = 'WORKFLOW'
        and t.status in ('PENDING', 'WAITING_REVIEW')
  left join df_task rev
         on rev.document_id = d.document_id
        and rev.task_type = 'REVIEW'
        and rev.status = 'PENDING'
  left join df_purchase p on p.document_id = d.document_id
  left join df_item it on it.item_id = p.primary_item_id
  left join v_df_employee ce on ce.employee_id = d.creator_emp_id
  left join v_df_employee ae on ae.employee_id = d.current_assignee_emp_id
  left join v_df_employee re on re.employee_id = rev.assigned_to_emp_id
  left join company co on co.id = d.company_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo br on br.id = d.unit_id
  left join branch_depo loc on loc.id = d.location_id
 where pkg_df_security.is_super_admin = 'Y'
    or pkg_df_security.can_view_document(d.document_id, pkg_df_security.current_emp_id) = 'Y';

create or replace package pkg_df_tracking_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Page 133 initial bootstrap JSON (user info, KPIs, document types, list, URLs)
    function get_page_bootstrap_json return clob;

    -- Writes filtered document list + KPI summary JSON for AJAX refresh
    procedure write_tracking_list_json(
        p_scope   in varchar2 default 'MY_DOCS',
        p_status  in varchar2 default 'ALL',
        p_type_id in number   default null,
        p_search  in varchar2 default null
    );

    -- Writes full tracking details for one document (header, route steps, timeline, purchase, attachments)
    procedure write_document_tracking_json(p_document_id in number);
end pkg_df_tracking_api;
/

create or replace package body pkg_df_tracking_api as

    function current_emp_required return number is
        l_emp_id number := pkg_df_security.current_emp_id;
    begin
        if l_emp_id is null then
            raise_application_error(-20080,
                'Your login is not mapped to an active employee. Contact Workflow Administration.');
        end if;
        return l_emp_id;
    end current_emp_required;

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

    procedure write_kpis_object(p_scope in varchar2) is
        l_scope        varchar2(20) := upper(nvl(trim(p_scope), 'MY_DOCS'));
        l_total        number := 0;
        l_draft        number := 0;
        l_in_process   number := 0;
        l_under_review number := 0;
        l_returned     number := 0;
        l_approved     number := 0;
        l_rejected     number := 0;
        l_cancelled    number := 0;
        l_action_cnt   number := 0;
    begin
        select count(*),
               count(case when current_status = 'DRAFT' then 1 end),
               count(case when current_status in ('SUBMITTED', 'IN_PROCESS') then 1 end),
               count(case when current_status = 'UNDER_REVIEW' then 1 end),
               count(case when current_status = 'RETURNED' then 1 end),
               count(case when current_status in ('APPROVED', 'CLOSED') then 1 end),
               count(case when current_status = 'REJECTED' then 1 end),
               count(case when current_status = 'CANCELLED' then 1 end),
               count(case when action_needed_yn = 'Y' then 1 end)
          into l_total, l_draft, l_in_process, l_under_review,
               l_returned, l_approved, l_rejected, l_cancelled, l_action_cnt
          from v_df_tracking_list
         where (l_scope = 'ALL_VISIBLE')
            or (l_scope = 'MY_DOCS' and is_mine_yn = 'Y')
            or (l_scope = 'ACTION_NEEDED' and action_needed_yn = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total',        l_total);
        apex_json.write('draft',        l_draft);
        apex_json.write('in_process',   l_in_process);
        apex_json.write('under_review', l_under_review);
        apex_json.write('pending_all',  l_in_process + l_under_review);
        apex_json.write('returned',     l_returned);
        apex_json.write('approved',     l_approved);
        apex_json.write('rejected',     l_rejected);
        apex_json.write('cancelled',    l_cancelled);
        apex_json.write('action_needed', l_action_cnt);
        apex_json.close_object;
    end write_kpis_object;

    procedure write_tracking_list_json(
        p_scope   in varchar2 default 'MY_DOCS',
        p_status  in varchar2 default 'ALL',
        p_type_id in number   default null,
        p_search  in varchar2 default null
    ) is
        l_emp_id number       := current_emp_required;
        l_scope  varchar2(20) := upper(nvl(trim(p_scope), 'MY_DOCS'));
        l_status varchar2(30) := upper(nvl(trim(p_status), 'ALL'));
        l_q      varchar2(200) := lower(trim(p_search));
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
    begin
        if l_emp_id is null then
            return;
        end if;

        write_kpis_object(l_scope);

        apex_json.open_array('documents');
        for r in (
            select *
              from v_df_tracking_list v
             where ((l_scope = 'ALL_VISIBLE')
                    or (l_scope = 'MY_DOCS' and v.is_mine_yn = 'Y')
                    or (l_scope = 'ACTION_NEEDED' and v.action_needed_yn = 'Y'))
               and (l_status = 'ALL'
                    or (l_status = 'PENDING_ALL' and v.current_status in ('SUBMITTED', 'IN_PROCESS', 'UNDER_REVIEW'))
                    or v.current_status = l_status)
               and (p_type_id is null or v.type_id = p_type_id)
               and (l_q is null
                    or instr(lower(nvl(v.document_no, '')), l_q) > 0
                    or instr(lower(nvl(v.subject, '')), l_q) > 0
                    or instr(lower(nvl(v.type_name, '')), l_q) > 0
                    or instr(lower(nvl(v.creator_name, '')), l_q) > 0
                    or instr(lower(nvl(v.current_assignee_name, '')), l_q) > 0
                    or instr(lower(nvl(v.current_step_name, '')), l_q) > 0
                    or instr(lower(nvl(v.department_name, '')), l_q) > 0)
             order by case when v.action_needed_yn = 'Y' then 0 else 1 end,
                      case v.current_status
                          when 'RETURNED'     then 1
                          when 'UNDER_REVIEW' then 2
                          when 'IN_PROCESS'   then 3
                          when 'SUBMITTED'    then 4
                          when 'DRAFT'        then 5
                          when 'APPROVED'     then 6
                          else 7
                      end,
                      nvl(v.updated_at, v.created_at) desc,
                      v.document_id desc
             fetch first 300 rows only
        ) loop
            apex_json.open_object;
            apex_json.write('document_id',                   r.document_id);
            apex_json.write('document_no',                   r.document_no);
            apex_json.write('type_id',                       r.type_id);
            apex_json.write('type_code',                     r.type_code);
            apex_json.write('type_name',                     r.type_name);
            apex_json.write('is_purchase_yn',                r.is_purchase_yn);
            apex_json.write('subject',                       r.subject);
            apex_json.write('document_date',                 to_char(r.document_date, 'DD-Mon-YYYY'));
            apex_json.write('priority_code',                 r.priority_code);
            apex_json.write('confidentiality_level',         r.confidentiality_level);
            apex_json.write('current_status',                r.current_status);
            apex_json.write('version_no',                    r.version_no);
            apex_json.write('total_amount',                  r.total_amount);
            apex_json.write('currency_code',                 nvl(r.currency_code, 'BDT'));
            apex_json.write('creator_emp_code',              r.creator_emp_code);
            apex_json.write('creator_name',                  r.creator_name);
            apex_json.write('department_name',               r.department_name);
            apex_json.write('company_code',                  r.company_code);
            apex_json.write('location_name',                 r.location_name);
            apex_json.write('current_step_no',               r.current_step_no);
            apex_json.write('current_step_name',             r.current_step_name);
            apex_json.write('current_action_required',       r.current_action_required);
            apex_json.write('current_assignee_emp_code',     r.current_assignee_emp_code);
            apex_json.write('current_assignee_name',         r.current_assignee_name);
            apex_json.write('current_assignee_designation',  r.current_assignee_designation);
            apex_json.write('pending_since',                 to_char(r.pending_since, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('elapsed_hours',                 r.elapsed_hours);
            apex_json.write('active_reviewer_code',          r.active_reviewer_code);
            apex_json.write('active_reviewer_name',          r.active_reviewer_name);
            apex_json.write('review_since',                  to_char(r.review_since, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('total_steps',                   r.total_steps);
            apex_json.write('completed_steps',               r.completed_steps);
            apex_json.write('attachment_count',              r.attachment_count);
            apex_json.write('primary_item_name',             r.primary_item_name);
            apex_json.write('is_mine_yn',                    r.is_mine_yn);
            apex_json.write('action_needed_yn',              r.action_needed_yn);
            apex_json.write('can_edit_yn',                   r.can_edit_yn);
            apex_json.write('submitted_at',                  to_char(r.submitted_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('approved_at',                   to_char(r.approved_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('updated_at',                    to_char(nvl(r.updated_at, r.created_at), 'DD-Mon-YYYY HH24:MI'));
            if l_app_id is not null then
                apex_json.write('detail_url',
                    apex_page.get_url(
                        p_application => l_app_id,
                        p_page        => 121,
                        p_session     => l_sess,
                        p_items       => 'P121_DOCUMENT_ID',
                        p_values      => to_char(r.document_id)));
                apex_json.write('print_url',
                    apex_page.get_url(
                        p_application => l_app_id,
                        p_page        => 150,
                        p_session     => l_sess,
                        p_items       => 'P150_DOCUMENT_ID',
                        p_values      => to_char(r.document_id)));
                if r.can_edit_yn = 'Y' then
                    apex_json.write('edit_url',
                        apex_page.get_url(
                            p_application => l_app_id,
                            p_page        => 120,
                            p_session     => l_sess,
                            p_items       => 'P120_DOCUMENT_ID',
                            p_values      => to_char(r.document_id)));
                end if;
            end if;
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_tracking_list_json;

    procedure write_document_tracking_json(p_document_id in number) is
        l_emp_id number := current_emp_required;
        l_row    v_df_tracking_list%rowtype;
        l_body   clob;
        l_pur    df_purchase%rowtype;
        l_has_p  boolean := false;
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
    begin
        begin
            select *
              into l_row
              from v_df_tracking_list
             where document_id = p_document_id;
        exception
            when no_data_found then
                raise_application_error(-20081,
                    'Document not found or you do not have permission to view it.');
        end;

        select body_clob into l_body from df_document where document_id = p_document_id;

        begin
            select * into l_pur from df_purchase where document_id = p_document_id;
            l_has_p := true;
        exception
            when no_data_found then l_has_p := false;
        end;

        apex_json.open_object('document');
        apex_json.write('document_id',                  l_row.document_id);
        apex_json.write('document_no',                  l_row.document_no);
        apex_json.write('type_code',                    l_row.type_code);
        apex_json.write('type_name',                    l_row.type_name);
        apex_json.write('is_purchase_yn',               l_row.is_purchase_yn);
        apex_json.write('subject',                      l_row.subject);
        apex_json.write('body_clob',                    l_body);
        apex_json.write('document_date',                to_char(l_row.document_date, 'DD-Mon-YYYY'));
        apex_json.write('priority_code',                l_row.priority_code);
        apex_json.write('confidentiality_level',        l_row.confidentiality_level);
        apex_json.write('current_status',               l_row.current_status);
        apex_json.write('version_no',                   l_row.version_no);
        apex_json.write('total_amount',                 l_row.total_amount);
        apex_json.write('currency_code',                nvl(l_row.currency_code, 'BDT'));
        apex_json.write('creator_emp_code',             l_row.creator_emp_code);
        apex_json.write('creator_name',                 l_row.creator_name);
        apex_json.write('creator_designation',          l_row.creator_designation);
        apex_json.write('company_code',                 l_row.company_code);
        apex_json.write('company_name',                 l_row.company_name);
        apex_json.write('unit_name',                    l_row.unit_name);
        apex_json.write('location_name',                l_row.location_name);
        apex_json.write('department_name',              l_row.department_name);
        apex_json.write('current_step_no',              l_row.current_step_no);
        apex_json.write('current_step_name',            l_row.current_step_name);
        apex_json.write('current_action_required',      l_row.current_action_required);
        apex_json.write('current_assignee_emp_code',    l_row.current_assignee_emp_code);
        apex_json.write('current_assignee_name',        l_row.current_assignee_name);
        apex_json.write('current_assignee_designation', l_row.current_assignee_designation);
        apex_json.write('pending_since',                to_char(l_row.pending_since, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('elapsed_hours',                l_row.elapsed_hours);
        apex_json.write('active_reviewer_code',         l_row.active_reviewer_code);
        apex_json.write('active_reviewer_name',         l_row.active_reviewer_name);
        apex_json.write('review_since',                 to_char(l_row.review_since, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('total_steps',                  l_row.total_steps);
        apex_json.write('completed_steps',              l_row.completed_steps);
        apex_json.write('can_edit_yn',                  l_row.can_edit_yn);
        apex_json.write('action_needed_yn',             l_row.action_needed_yn);
        apex_json.write('primary_item_name',            l_row.primary_item_name);
        apex_json.write('submitted_at',                 to_char(l_row.submitted_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('approved_at',                  to_char(l_row.approved_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('created_at',                   to_char(l_row.created_at, 'DD-Mon-YYYY HH24:MI'));
        if l_app_id is not null then
            apex_json.write('detail_url',
                apex_page.get_url(
                    p_application => l_app_id,
                    p_page        => 121,
                    p_session     => l_sess,
                    p_items       => 'P121_DOCUMENT_ID',
                    p_values      => to_char(l_row.document_id)));
            apex_json.write('print_url',
                apex_page.get_url(
                    p_application => l_app_id,
                    p_page        => 150,
                    p_session     => l_sess,
                    p_items       => 'P150_DOCUMENT_ID',
                    p_values      => to_char(l_row.document_id)));
            if l_row.can_edit_yn = 'Y' then
                apex_json.write('edit_url',
                    apex_page.get_url(
                        p_application => l_app_id,
                        p_page        => 120,
                        p_session     => l_sess,
                        p_items       => 'P120_DOCUMENT_ID',
                        p_values      => to_char(l_row.document_id)));
            end if;
        end if;

        if l_has_p then
            apex_json.open_object('purchase');
            apex_json.write('purchase_type', l_pur.purchase_type);
            apex_json.write('total_amount',  l_pur.total_amount);
            apex_json.write('currency_code', l_pur.currency_code);
            apex_json.write('purpose',       l_pur.purpose);
            apex_json.write('required_date', to_char(l_pur.required_date, 'DD-Mon-YYYY'));
            apex_json.close_object;
        end if;

        apex_json.open_array('purchase_items');
        for pi in (
            select it.item_code, it.item_name, pi.description, pi.qty, pi.unit_price, pi.total_amount
              from df_purchase_item pi
              join df_item it on it.item_id = pi.item_id
             where pi.document_id = p_document_id
             order by pi.purchase_item_id
        ) loop
            apex_json.open_object;
            apex_json.write('item_code',    pi.item_code);
            apex_json.write('item_name',    pi.item_name);
            apex_json.write('description',  pi.description);
            apex_json.write('qty',          pi.qty);
            apex_json.write('unit_price',   pi.unit_price);
            apex_json.write('total_amount', pi.total_amount);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('attachments');
        for att in (
            select attachment_id, version_no, file_name, mime_type, file_size,
                   attachment_type, uploaded_by, uploaded_at
              from df_document_attachment
             where document_id = p_document_id
             order by version_no desc, attachment_id desc
        ) loop
            apex_json.open_object;
            apex_json.write('attachment_id',   att.attachment_id);
            apex_json.write('version_no',      att.version_no);
            apex_json.write('file_name',       att.file_name);
            apex_json.write('file_size',       att.file_size);
            apex_json.write('attachment_type', att.attachment_type);
            apex_json.write('uploaded_by',     att.uploaded_by);
            apex_json.write('uploaded_at',     to_char(att.uploaded_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Current Route Steps (from V_DF_ROUTE_STATUS)
        apex_json.open_array('route_steps');
        for st in (
            select *
              from v_df_route_status
             where document_id = p_document_id
             order by step_no
        ) loop
            apex_json.open_object;
            apex_json.write('route_id',               st.route_id);
            apex_json.write('step_no',                st.step_no);
            apex_json.write('step_name',              st.step_name);
            apex_json.write('step_type',              st.step_type);
            apex_json.write('action_required',        st.action_required);
            apex_json.write('assigned_emp_code',      st.assigned_emp_code);
            apex_json.write('assigned_employee_name', st.assigned_employee_name);
            apex_json.write('assigned_designation',   st.assigned_designation);
            apex_json.write('role_code',              st.role_code);
            apex_json.write('role_name',              st.role_name);
            apex_json.write('delegated_from_name',    st.delegated_from_name);
            apex_json.write('status',                 st.status);
            apex_json.write('is_final_yn',            st.is_final_yn);
            apex_json.write('started_at',             to_char(st.started_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('completed_at',           to_char(st.completed_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Activity Timeline (from V_DF_DOCUMENT_TIMELINE)
        apex_json.open_array('timeline');
        for tl in (
            select *
              from v_df_document_timeline
             where document_id = p_document_id
             order by action_at desc, action_id desc
        ) loop
            apex_json.open_object;
            apex_json.write('action_id',             tl.action_id);
            apex_json.write('action_at',             to_char(tl.action_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('action_type',           tl.action_type);
            apex_json.write('action_by_emp_code',    tl.action_by_emp_code);
            apex_json.write('action_by_name',        tl.action_by_name);
            apex_json.write('action_by_designation', tl.action_by_designation);
            apex_json.write('action_to_emp_code',    tl.action_to_emp_code);
            apex_json.write('action_to_name',        tl.action_to_name);
            apex_json.write('from_status',           tl.from_status);
            apex_json.write('to_status',             tl.to_status);
            apex_json.write('step_no',               tl.step_no);
            apex_json.write('step_name',             tl.step_name);
            apex_json.write('comments',              tl.comments);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
    end write_document_tracking_json;

    function get_page_bootstrap_json return clob is
        l_emp_id number := current_emp_required;
        l_emp    v_df_employee%rowtype;
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
        l_clob   clob;
    begin
        select * into l_emp from v_df_employee where employee_id = l_emp_id;

        apex_json.initialize_clob_output(p_preserve => false);
        apex_json.open_object;
        apex_json.write('ok', true);

        apex_json.open_object('current_user');
        apex_json.write('emp_id',            l_emp.employee_id);
        apex_json.write('emp_code',          l_emp.employee_code);
        apex_json.write('emp_name',          l_emp.employee_name);
        apex_json.write('is_super_admin_yn', l_emp.is_super_admin_yn);
        apex_json.close_object;

        apex_json.open_array('document_types');
        for r in (select type_id, type_code, type_name from df_document_type where active_yn = 'Y' order by type_name) loop
            apex_json.open_object;
            apex_json.write('type_id',   r.type_id);
            apex_json.write('type_code', r.type_code);
            apex_json.write('type_name', r.type_name);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Default scope: MY_DOCS
        write_tracking_list_json(p_scope => 'MY_DOCS', p_status => 'ALL');

        -- Action-needed count across all visible docs (for tab badge)
        declare
            l_my_cnt     number;
            l_action_cnt number;
            l_all_cnt    number;
        begin
            select count(case when is_mine_yn = 'Y' then 1 end),
                   count(case when action_needed_yn = 'Y' then 1 end),
                   count(*)
              into l_my_cnt, l_action_cnt, l_all_cnt
              from v_df_tracking_list;

            apex_json.open_object('tab_counts');
            apex_json.write('my_docs',       l_my_cnt);
            apex_json.write('action_needed', l_action_cnt);
            apex_json.write('all_visible',   l_all_cnt);
            apex_json.close_object;
        end;

        apex_json.open_object('urls');
        if l_app_id is not null then
            apex_json.write('p120_create',
                apex_page.get_url(p_application => l_app_id, p_page => 120, p_session => l_sess));
            apex_json.write('p120_edit_tpl',
                apex_page.get_url(
                    p_application => l_app_id,
                    p_page        => 120,
                    p_session     => l_sess,
                    p_items       => 'P120_DOCUMENT_ID',
                    p_values      => '__DOC_ID__'));
            apex_json.write('p121_detail_tpl',
                apex_page.get_url(
                    p_application => l_app_id,
                    p_page        => 121,
                    p_session     => l_sess,
                    p_items       => 'P121_DOCUMENT_ID',
                    p_values      => '__DOC_ID__'));
            apex_json.write('p150_print_tpl',
                apex_page.get_url(
                    p_application => l_app_id,
                    p_page        => 150,
                    p_session     => l_sess,
                    p_items       => 'P150_DOCUMENT_ID',
                    p_values      => '__DOC_ID__'));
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

end pkg_df_tracking_api;
/
