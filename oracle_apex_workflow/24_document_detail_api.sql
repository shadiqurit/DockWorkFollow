-- =============================================================================
-- Document Detail and Approval Action Bar API (Oracle 19c / APEX 21.2 - Page 121)
-- Objects created:
--   1. PKG_DF_DOCUMENT_DETAIL_API (pure DB security checks, JSON detail payload,
--                                  workflow actions, return, review request/complete,
--                                  post-approval distribution, attachment download)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_121_document_detail/p121_document_detail_html.sql.
--   - AJAX callbacks live in apex_page_121_document_detail/p121_document_detail_ajax.sql.
--   - Styles live in apex_page_121_document_detail/p121_document_detail.css.
--   - Client JS lives in apex_page_121_document_detail/p121_document_detail_global.js
--     and apex_page_121_document_detail/p121_document_detail_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace package pkg_df_document_detail_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Page 121 initial bootstrap JSON
    function get_page_bootstrap_json(p_document_id in number) return clob;

    -- Writes full document detail + permissions + tabs JSON for AJAX refresh
    procedure write_document_detail_json(p_document_id in number);

    -- Active employee autocomplete for Reviewer / Distribution Recipient
    procedure write_employee_search_json(p_term in varchar2);

    -- Workflow task actions: FORWARD | RECOMMEND | APPROVE | REJECT
    procedure do_workflow_action(
        p_document_id in number,
        p_action      in varchar2,
        p_comments    in varchar2 default null
    );

    -- Return action: PREVIOUS | CREATOR | SPECIFIC
    procedure do_return_document(
        p_document_id     in number,
        p_return_mode     in varchar2,
        p_return_route_id in number default null,
        p_comments        in varchar2
    );

    -- Review actions
    procedure do_request_review(
        p_document_id     in number,
        p_reviewer_emp_id in number,
        p_instruction     in varchar2,
        p_due_date        in varchar2 default null
    );

    procedure do_complete_review(
        p_document_id in number,
        p_comments    in varchar2
    );

    -- Post-approval distribution actions
    procedure do_distribute_document(
        p_document_id       in number,
        p_recipient_type    in varchar2,
        p_recipient_emp_id  in number default null,
        p_recipient_dept_id in number default null,
        p_message           in varchar2 default null
    );

    procedure do_acknowledge_distribution(p_distribution_id in number);

    -- Secure attachment download / inline preview
    procedure download_attachment(
        p_attachment_id in number,
        p_inline_yn     in varchar2 default 'N'
    );
end pkg_df_document_detail_api;
/

create or replace package body pkg_df_document_detail_api as

    function current_emp_required return number is
        l_emp_id number := pkg_df_security.current_emp_id;
    begin
        if l_emp_id is null then
            raise_application_error(-20080,
                'Your login is not mapped to an active employee. Contact Workflow Administration.');
        end if;
        return l_emp_id;
    end current_emp_required;

    procedure assert_can_view(p_document_id in number, p_emp_id in number) is
    begin
        if p_document_id is null then
            raise_application_error(-20012, 'Document ID is required.');
        end if;
        if pkg_df_security.is_super_admin(p_emp_id) <> 'Y'
           and pkg_df_security.can_view_document(p_document_id, p_emp_id) <> 'Y' then
            raise_application_error(-20081,
                'Access denied: You do not have permission to view Document #' || p_document_id || '.');
        end if;
    end assert_can_view;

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
    -- Core JSON writer for Document Detail + Permissions + All 6 Tabs
    -- -------------------------------------------------------------------------
    procedure write_document_detail_json(p_document_id in number) is
        l_emp_id          number := current_emp_required;
        l_row             v_df_tracking_list%rowtype;
        l_body            clob;
        l_allow_review    varchar2(1);
        l_allow_return    varchar2(1);
        l_allow_dist      varchar2(1);
        l_pur             df_purchase%rowtype;
        l_has_pur         boolean := false;

        -- Active workflow task permissions (strictly task-based)
        l_has_wf_task     varchar2(1) := 'N';
        l_wf_task_id      number;
        l_wf_route_id     number;
        l_wf_step_no      number;
        l_wf_step_name    varchar2(150);
        l_wf_action_req   varchar2(20);
        l_wf_is_final     varchar2(1) := 'N';
        l_wf_can_review   varchar2(1) := 'N';
        l_wf_can_return   varchar2(1) := 'N';
        l_wf_can_reject   varchar2(1) := 'N';
        l_wf_assigned_at  varchar2(60);

        -- Active review task permissions
        l_has_rev_task    varchar2(1) := 'N';
        l_rev_task_id     number;
        l_rev_instruction varchar2(2000);
        l_rev_by_name     varchar2(255);
        l_rev_due_at      varchar2(60);
        l_rev_assigned_at varchar2(60);

        -- Direct employee distribution status for current user
        l_my_dist_id      number;
        l_my_dist_status  varchar2(20);
    begin
        assert_can_view(p_document_id, l_emp_id);

        begin
            select *
              into l_row
              from v_df_tracking_list
             where document_id = p_document_id;
        exception
            when no_data_found then
                raise_application_error(-20012, 'Document not found: ' || p_document_id);
        end;

        select d.body_clob, dt.allow_review_yn, dt.allow_return_yn, dt.allow_distribution_yn
          into l_body, l_allow_review, l_allow_return, l_allow_dist
          from df_document d
          join df_document_type dt on dt.type_id = d.type_id
         where d.document_id = p_document_id;

        begin
            select * into l_pur from df_purchase where document_id = p_document_id;
            l_has_pur := true;
        exception
            when no_data_found then l_has_pur := false;
        end;

        -- Check pending WORKFLOW task for current user
        if pkg_df_security.has_pending_workflow_task(p_document_id, l_emp_id) = 'Y' then
            begin
                select t.task_id, t.route_id, r.step_no, r.step_name, r.action_required,
                       r.is_final_yn, r.can_review_yn, r.can_return_yn, r.can_reject_yn,
                       to_char(t.assigned_at, 'DD-Mon-YYYY HH24:MI')
                  into l_wf_task_id, l_wf_route_id, l_wf_step_no, l_wf_step_name, l_wf_action_req,
                       l_wf_is_final, l_wf_can_review, l_wf_can_return, l_wf_can_reject,
                       l_wf_assigned_at
                  from df_task t
                  join df_document_route r on r.route_id = t.route_id
                 where t.document_id = p_document_id
                   and t.task_type = 'WORKFLOW'
                   and t.status = 'PENDING'
                   and t.assigned_to_emp_id = l_emp_id
                 fetch first 1 row only;
                l_has_wf_task := 'Y';
            exception
                when no_data_found then l_has_wf_task := 'N';
            end;
        end if;

        -- Check pending REVIEW task for current user
        if pkg_df_security.has_pending_review(p_document_id, l_emp_id) = 'Y' then
            begin
                select t.task_id, t.instruction,
                       trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')',
                       to_char(t.due_at, 'DD-Mon-YYYY'),
                       to_char(t.assigned_at, 'DD-Mon-YYYY HH24:MI')
                  into l_rev_task_id, l_rev_instruction, l_rev_by_name,
                       l_rev_due_at, l_rev_assigned_at
                  from df_task t
                  left join employees e on e.id = t.assigned_by_emp_id
                 where t.document_id = p_document_id
                   and t.task_type = 'REVIEW'
                   and t.status = 'PENDING'
                   and t.assigned_to_emp_id = l_emp_id
                 fetch first 1 row only;
                l_has_rev_task := 'Y';
            exception
                when no_data_found then l_has_rev_task := 'N';
            end;
        end if;

        -- Check if current user has a direct EMPLOYEE distribution row
        begin
            select distribution_id, delivery_status
              into l_my_dist_id, l_my_dist_status
              from df_distribution
             where document_id = p_document_id
               and recipient_type = 'EMPLOYEE'
               and recipient_emp_id = l_emp_id
             order by sent_at desc, distribution_id desc
             fetch first 1 row only;
        exception
            when no_data_found then
                l_my_dist_id     := null;
                l_my_dist_status := null;
        end;

        -- Emit main document object
        apex_json.open_object('document');
        apex_json.write('document_id',                  l_row.document_id);
        apex_json.write('document_no',                  l_row.document_no);
        apex_json.write('type_id',                      l_row.type_id);
        apex_json.write('type_code',                    l_row.type_code);
        apex_json.write('type_name',                    l_row.type_name);
        apex_json.write('is_purchase_yn',               l_row.is_purchase_yn);
        apex_json.write('allow_review_yn',              l_allow_review);
        apex_json.write('allow_return_yn',              l_allow_return);
        apex_json.write('allow_distribution_yn',        l_allow_dist);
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
        apex_json.write('primary_item_name',            l_row.primary_item_name);
        apex_json.write('created_at',                   to_char(l_row.created_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('submitted_at',                 to_char(l_row.submitted_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('approved_at',                  to_char(l_row.approved_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('closed_at',                    to_char(l_row.closed_at, 'DD-Mon-YYYY HH24:MI'));

        -- Action Permissions Object
        apex_json.open_object('permissions');
        apex_json.write('can_edit_yn',         l_row.can_edit_yn);
        apex_json.write('has_workflow_task',   l_has_wf_task);
        apex_json.write('wf_task_id',          l_wf_task_id);
        apex_json.write('wf_step_no',          l_wf_step_no);
        apex_json.write('wf_step_name',        l_wf_step_name);
        apex_json.write('wf_action_required',  l_wf_action_req);
        apex_json.write('wf_is_final_yn',      l_wf_is_final);
        apex_json.write('wf_can_review_yn',
            case when l_has_wf_task = 'Y' and l_wf_can_review = 'Y' and l_allow_review = 'Y' then 'Y' else 'N' end);
        apex_json.write('wf_can_return_yn',
            case when l_has_wf_task = 'Y' and l_wf_can_return = 'Y' and l_allow_return = 'Y' then 'Y' else 'N' end);
        apex_json.write('wf_can_reject_yn',
            case when l_has_wf_task = 'Y' and l_wf_can_reject = 'Y' then 'Y' else 'N' end);
        apex_json.write('wf_assigned_at',      l_wf_assigned_at);
        apex_json.write('has_review_task',     l_has_rev_task);
        apex_json.write('rev_task_id',         l_rev_task_id);
        apex_json.write('rev_instruction',     l_rev_instruction);
        apex_json.write('rev_requested_by',    l_rev_by_name);
        apex_json.write('rev_due_at',          l_rev_due_at);
        apex_json.write('rev_assigned_at',     l_rev_assigned_at);
        apex_json.write('can_distribute_yn',
            case when l_row.current_status in ('APPROVED', 'CLOSED') and l_allow_dist = 'Y' then 'Y' else 'N' end);
        apex_json.write('my_distribution_id',  l_my_dist_id);
        apex_json.write('my_delivery_status',  l_my_dist_status);
        apex_json.close_object;

        -- Earlier route steps for Return (SPECIFIC mode)
        apex_json.open_array('return_targets');
        if l_has_wf_task = 'Y' and l_wf_step_no is not null then
            for rt in (
                select r.route_id, r.step_no, r.step_name,
                       e.employee_name, e.employee_code
                  from df_document_route r
                  left join v_df_employee e on e.employee_id = r.assigned_emp_id
                 where r.document_id = p_document_id
                   and r.route_version_no = l_row.version_no
                   and r.step_no < l_wf_step_no
                 order by r.step_no desc
            ) loop
                apex_json.open_object;
                apex_json.write('route_id', rt.route_id);
                apex_json.write('step_no',  rt.step_no);
                apex_json.write('label',
                    'Step ' || rt.step_no || ' - ' || rt.step_name ||
                    case when rt.employee_name is not null
                         then ' (' || rt.employee_name || ')' end);
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;

        -- Purchase header and lines
        if l_has_pur then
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

        -- Attachments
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
            apex_json.write('mime_type',       att.mime_type);
            apex_json.write('file_size',       att.file_size);
            apex_json.write('attachment_type', att.attachment_type);
            apex_json.write('uploaded_by',     att.uploaded_by);
            apex_json.write('uploaded_at',     to_char(att.uploaded_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Approval Route (Current Version)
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

        -- Activity Timeline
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

        -- Document Versions
        apex_json.open_array('versions');
        for v in (
            select version_id, version_no, subject, body_clob, total_amount,
                   change_reason, created_by, created_at
              from df_document_version
             where document_id = p_document_id
             order by version_no desc
        ) loop
            apex_json.open_object;
            apex_json.write('version_id',    v.version_id);
            apex_json.write('version_no',    v.version_no);
            apex_json.write('subject',       v.subject);
            apex_json.write('body_clob',     v.body_clob);
            apex_json.write('total_amount',  v.total_amount);
            apex_json.write('change_reason', v.change_reason);
            apex_json.write('created_by',    v.created_by);
            apex_json.write('created_at',    to_char(v.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Post-Approval Distributions
        apex_json.open_array('distributions');
        for dist in (
            select x.distribution_id, x.recipient_type,
                   re.employee_code recipient_emp_code,
                   re.employee_name recipient_emp_name,
                   coalesce(trim(dep.dept_name), x.recipient_dept_code) recipient_dept_name,
                   se.employee_name sent_by_name,
                   x.sent_at, x.delivery_status, x.viewed_at, x.acknowledged_at, x.message
              from df_distribution x
              left join v_df_employee re on re.employee_id = x.recipient_emp_id
              left join departments dep on dep.id = x.recipient_dept_id
              left join v_df_employee se on se.employee_id = x.sent_by_emp_id
             where x.document_id = p_document_id
             order by x.sent_at desc, x.distribution_id desc
        ) loop
            apex_json.open_object;
            apex_json.write('distribution_id',     dist.distribution_id);
            apex_json.write('recipient_type',      dist.recipient_type);
            apex_json.write('recipient_emp_code',  dist.recipient_emp_code);
            apex_json.write('recipient_emp_name',  dist.recipient_emp_name);
            apex_json.write('recipient_dept_name', dist.recipient_dept_name);
            apex_json.write('sent_by_name',        dist.sent_by_name);
            apex_json.write('sent_at',             to_char(dist.sent_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('delivery_status',     dist.delivery_status);
            apex_json.write('viewed_at',           to_char(dist.viewed_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('acknowledged_at',     to_char(dist.acknowledged_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('message',             dist.message);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
    end write_document_detail_json;

    -- -------------------------------------------------------------------------
    -- Page 121 Bootstrap JSON
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json(p_document_id in number) return clob is
        l_emp_id number := current_emp_required;
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
        l_clob   clob;
    begin
        apex_json.initialize_clob_output(p_preserve => false);
        apex_json.open_object;

        if p_document_id is null then
            apex_json.write('ok', false);
            apex_json.write('error_msg', 'No Document ID was provided. Open a document from Page 133 (Tracking) or My Inbox.');
        else
            begin
                apex_json.write('ok', true);
                write_document_detail_json(p_document_id);

                -- Departments LOV for Post-Approval Distribution
                apex_json.open_array('departments');
                for d in (select department_id, display_label from v_df_department order by display_label) loop
                    apex_json.open_object;
                    apex_json.write('id',    d.department_id);
                    apex_json.write('label', d.display_label);
                    apex_json.close_object;
                end loop;
                apex_json.close_array;

                apex_json.open_object('urls');
                if l_app_id is not null then
                    apex_json.write('p133_tracking',
                        apex_page.get_url(p_application => l_app_id, p_page => 133, p_session => l_sess));
                    apex_json.write('p120_edit',
                        apex_page.get_url(
                            p_application => l_app_id,
                            p_page        => 120,
                            p_session     => l_sess,
                            p_items       => 'P120_DOCUMENT_ID',
                            p_values      => to_char(p_document_id)));
                    apex_json.write('p150_print',
                        apex_page.get_url(
                            p_application => l_app_id,
                            p_page        => 150,
                            p_session     => l_sess,
                            p_items       => 'P150_DOCUMENT_ID',
                            p_values      => to_char(p_document_id)));
                    apex_json.write('download_url_tpl',
                        'f?p=' || l_app_id || ':121:' || l_sess ||
                        ':APPLICATION_PROCESS=DOWNLOAD_ATTACHMENT:::P121_DOCUMENT_ID:' || to_char(p_document_id));
                end if;
                apex_json.close_object;
            exception
                when others then
                    apex_json.free_output;
                    apex_json.initialize_clob_output(p_preserve => false);
                    apex_json.open_object;
                    apex_json.write('ok', false);
                    apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
                    apex_json.open_object('urls');
                    if l_app_id is not null then
                        apex_json.write('p133_tracking',
                            apex_page.get_url(p_application => l_app_id, p_page => 133, p_session => l_sess));
                    end if;
                    apex_json.close_object;
            end;
        end if;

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
    -- Workflow Actions
    -- -------------------------------------------------------------------------
    procedure do_workflow_action(
        p_document_id in number,
        p_action      in varchar2,
        p_comments    in varchar2 default null
    ) is
        l_emp_id number := current_emp_required;
        l_act    varchar2(20) := upper(trim(p_action));
    begin
        if l_act = 'FORWARD' then
            pkg_df_workflow.forward_document(p_document_id, l_emp_id, trim(p_comments));
        elsif l_act = 'RECOMMEND' then
            pkg_df_workflow.recommend_document(p_document_id, l_emp_id, trim(p_comments));
        elsif l_act = 'APPROVE' then
            pkg_df_workflow.approve_document(p_document_id, l_emp_id, trim(p_comments));
        elsif l_act = 'REJECT' then
            pkg_df_workflow.reject_document(p_document_id, l_emp_id, trim(p_comments));
        else
            raise_application_error(-20740, 'Unsupported workflow action: ' || l_act);
        end if;
    end do_workflow_action;

    procedure do_return_document(
        p_document_id     in number,
        p_return_mode     in varchar2,
        p_return_route_id in number default null,
        p_comments        in varchar2
    ) is
        l_emp_id number := current_emp_required;
    begin
        pkg_df_workflow.return_document(
            p_document_id     => p_document_id,
            p_emp_id          => l_emp_id,
            p_return_mode     => upper(trim(p_return_mode)),
            p_return_route_id => p_return_route_id,
            p_comments        => trim(p_comments)
        );
    end do_return_document;

    procedure do_request_review(
        p_document_id     in number,
        p_reviewer_emp_id in number,
        p_instruction     in varchar2,
        p_due_date        in varchar2 default null
    ) is
        l_emp_id number := current_emp_required;
        l_due    timestamp with local time zone;
    begin
        if trim(p_due_date) is not null then
            begin
                l_due := cast(to_date(substr(trim(p_due_date), 1, 10), 'YYYY-MM-DD') as timestamp with local time zone);
            exception
                when others then
                    raise_application_error(-20741, 'Invalid review due date (expected YYYY-MM-DD).');
            end;
        end if;

        pkg_df_review.request_review(
            p_document_id     => p_document_id,
            p_emp_id          => l_emp_id,
            p_reviewer_emp_id => p_reviewer_emp_id,
            p_instruction     => trim(p_instruction),
            p_due_at          => l_due
        );
    end do_request_review;

    procedure do_complete_review(
        p_document_id in number,
        p_comments    in varchar2
    ) is
        l_emp_id number := current_emp_required;
    begin
        pkg_df_review.complete_review(
            p_document_id => p_document_id,
            p_emp_id      => l_emp_id,
            p_comments    => trim(p_comments)
        );
    end do_complete_review;

    procedure do_distribute_document(
        p_document_id       in number,
        p_recipient_type    in varchar2,
        p_recipient_emp_id  in number default null,
        p_recipient_dept_id in number default null,
        p_message           in varchar2 default null
    ) is
        l_emp_id    number := current_emp_required;
        l_dept_code varchar2(200);
    begin
        if upper(trim(p_recipient_type)) = 'DEPARTMENT' and p_recipient_dept_id is not null then
            begin
                select substr(trim(dept_name), 1, 200)
                  into l_dept_code
                  from departments
                 where id = p_recipient_dept_id;
            exception when no_data_found then null;
            end;
        end if;

        pkg_df_distribution.send_document(
            p_document_id         => p_document_id,
            p_sent_by_emp_id      => l_emp_id,
            p_recipient_type      => upper(trim(p_recipient_type)),
            p_recipient_emp_id    => p_recipient_emp_id,
            p_recipient_dept_id   => p_recipient_dept_id,
            p_recipient_dept_code => l_dept_code,
            p_message             => trim(p_message)
        );
    end do_distribute_document;

    procedure do_acknowledge_distribution(p_distribution_id in number) is
        l_emp_id number := current_emp_required;
    begin
        pkg_df_distribution.acknowledge_document(
            p_distribution_id => p_distribution_id,
            p_emp_id          => l_emp_id
        );
    end do_acknowledge_distribution;

    -- -------------------------------------------------------------------------
    -- Secure Attachment Download / Inline Preview
    -- -------------------------------------------------------------------------
    procedure download_attachment(
        p_attachment_id in number,
        p_inline_yn     in varchar2 default 'N'
    ) is
        l_emp_id number := current_emp_required;
        l_att    df_document_attachment%rowtype;
        l_len    number;
        l_mime   varchar2(255);
        l_ext    varchar2(30);
        l_disp   varchar2(20);
    begin
        select *
          into l_att
          from df_document_attachment
         where attachment_id = p_attachment_id;

        assert_can_view(l_att.document_id, l_emp_id);

        l_mime := trim(l_att.mime_type);
        if l_mime is null or lower(l_mime) = 'application/octet-stream' then
            l_ext := lower(regexp_substr(l_att.file_name, '\.([^.]+)$', 1, 1, null, 1));
            l_mime := case l_ext
                when 'pdf'  then 'application/pdf'
                when 'png'  then 'image/png'
                when 'jpg'  then 'image/jpeg'
                when 'jpeg' then 'image/jpeg'
                when 'gif'  then 'image/gif'
                when 'webp' then 'image/webp'
                when 'bmp'  then 'image/bmp'
                when 'svg'  then 'image/svg+xml'
                when 'txt'  then 'text/plain'
                when 'csv'  then 'text/csv'
                when 'json' then 'application/json'
                when 'xml'  then 'application/xml'
                when 'html' then 'text/html'
                when 'htm'  then 'text/html'
                else nvl(l_mime, 'application/octet-stream')
            end;
        end if;

        l_disp := case when upper(nvl(trim(p_inline_yn), 'N')) = 'Y' then 'inline' else 'attachment' end;
        l_len  := dbms_lob.getlength(l_att.file_blob);

        sys.owa_util.mime_header(l_mime, false);
        sys.htp.p('Content-Length: ' || l_len);
        sys.htp.p('Content-Disposition: ' || l_disp || '; filename="' || replace(l_att.file_name, '"', '') || '"');
        sys.owa_util.http_header_close;
        sys.wpg_docload.download_file(l_att.file_blob);
        apex_application.stop_apex_engine;
    end download_attachment;

end pkg_df_document_detail_api;
/
