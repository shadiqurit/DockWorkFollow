-- =============================================================================
-- My Work Inbox API (Oracle 19c / APEX 21.2 - Page 130)
-- Unified personal workspace for:
--   1. Pending Approvals (V_DF_MY_INBOX)
--   2. Review Requests   (V_DF_REVIEW_INBOX)
--   3. Returned to Me    (DF_DOCUMENT where status = RETURNED and assignee = me)
--   4. Received Shared   (V_DF_RECEIVED_DOCUMENTS)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_130_my_inbox/p130_my_inbox_html.sql.
--   - AJAX callbacks live in apex_page_130_my_inbox/p130_my_inbox_ajax.sql.
--   - Styles live in apex_page_130_my_inbox/p130_my_inbox.css.
--   - Client JS lives in apex_page_130_my_inbox/p130_my_inbox_global.js
--     and apex_page_130_my_inbox/p130_my_inbox_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace package pkg_df_my_inbox_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Page 130 initial bootstrap JSON
    function get_page_bootstrap_json return clob;

    -- Writes all 4 inbox queues + counts JSON for AJAX refresh
    procedure write_inbox_data_json;

    -- Quick actions from Page 130
    procedure quick_complete_review(
        p_document_id in number,
        p_comments    in varchar2
    );

    procedure mark_received_viewed(p_distribution_id in number);
    procedure acknowledge_received(p_distribution_id in number);
end pkg_df_my_inbox_api;
/

create or replace package body pkg_df_my_inbox_api as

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

    function signed_detail_url(p_document_id in number) return varchar2 is
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
    begin
        if l_app_id is null or p_document_id is null then
            return null;
        end if;
        return apex_page.get_url(
            p_application => l_app_id,
            p_page        => 121,
            p_session     => l_sess,
            p_items       => 'P121_DOCUMENT_ID',
            p_values      => to_char(p_document_id));
    end signed_detail_url;

    function signed_edit_url(p_document_id in number) return varchar2 is
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
    begin
        if l_app_id is null or p_document_id is null then
            return null;
        end if;
        return apex_page.get_url(
            p_application => l_app_id,
            p_page        => 120,
            p_session     => l_sess,
            p_items       => 'P120_DOCUMENT_ID',
            p_values      => to_char(p_document_id));
    end signed_edit_url;

    procedure write_inbox_data_json is
        l_emp_id        number := current_emp_required;
        l_app_cnt       number := 0;
        l_rev_cnt       number := 0;
        l_ret_cnt       number := 0;
        l_rec_cnt       number := 0;
        l_rec_unread    number := 0;
        l_overdue_cnt   number := 0;
    begin
        -- 1. Pending Approvals (V_DF_MY_INBOX)
        apex_json.open_array('approvals');
        for r in (
            select v.task_id, v.document_id, v.route_id, v.document_no, v.subject,
                   v.type_name, v.step_name, v.action_required, v.priority_code,
                   v.current_status, v.assigned_at, v.due_at,
                   v.creator_emp_code, v.creator_name, v.creator_designation,
                   v.department_name, v.location_name, v.elapsed_hours,
                   d.total_amount, nvl(d.currency_code, 'BDT') currency_code,
                   coalesce(trim(co.code), d.company_code) company_code,
                   dr.step_no, dr.is_final_yn
              from v_df_my_inbox v
              join df_document d on d.document_id = v.document_id
              join df_document_route dr on dr.route_id = v.route_id
              left join company co on co.id = d.company_id
             order by case v.priority_code
                          when 'URGENT' then 1
                          when 'HIGH'   then 2
                          when 'NORMAL' then 3
                          else 4
                      end,
                      v.assigned_at asc
        ) loop
            l_app_cnt := l_app_cnt + 1;
            if nvl(r.elapsed_hours, 0) >= 72 then
                l_overdue_cnt := l_overdue_cnt + 1;
            end if;

            apex_json.open_object;
            apex_json.write('task_id',             r.task_id);
            apex_json.write('document_id',         r.document_id);
            apex_json.write('document_no',         r.document_no);
            apex_json.write('subject',             r.subject);
            apex_json.write('type_name',           r.type_name);
            apex_json.write('step_no',             r.step_no);
            apex_json.write('step_name',           r.step_name);
            apex_json.write('action_required',     r.action_required);
            apex_json.write('is_final_yn',         r.is_final_yn);
            apex_json.write('priority_code',       r.priority_code);
            apex_json.write('current_status',      r.current_status);
            apex_json.write('assigned_at',         to_char(r.assigned_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('due_at',              to_char(r.due_at, 'DD-Mon-YYYY'));
            apex_json.write('creator_emp_code',    r.creator_emp_code);
            apex_json.write('creator_name',        r.creator_name);
            apex_json.write('creator_designation', r.creator_designation);
            apex_json.write('department_name',     r.department_name);
            apex_json.write('location_name',       r.location_name);
            apex_json.write('company_code',        r.company_code);
            apex_json.write('total_amount',        r.total_amount);
            apex_json.write('currency_code',       r.currency_code);
            apex_json.write('elapsed_hours',       r.elapsed_hours);
            apex_json.write('detail_url',          signed_detail_url(r.document_id));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- 2. Review Requests (V_DF_REVIEW_INBOX)
        apex_json.open_array('reviews');
        for r in (
            select v.task_id, v.document_id, v.document_no, v.subject, v.type_name,
                   v.requested_by_emp_code, v.requested_by_name, v.requested_by_designation,
                   v.instruction, v.assigned_at, v.due_at,
                   d.priority_code, d.total_amount, nvl(d.currency_code, 'BDT') currency_code,
                   round((cast(systimestamp as date) - cast(v.assigned_at as date)) * 24, 2) elapsed_hours
              from v_df_review_inbox v
              join df_document d on d.document_id = v.document_id
             order by v.due_at asc nulls last, v.assigned_at asc
        ) loop
            l_rev_cnt := l_rev_cnt + 1;
            if nvl(r.elapsed_hours, 0) >= 72 then
                l_overdue_cnt := l_overdue_cnt + 1;
            end if;

            apex_json.open_object;
            apex_json.write('task_id',                  r.task_id);
            apex_json.write('document_id',              r.document_id);
            apex_json.write('document_no',              r.document_no);
            apex_json.write('subject',                  r.subject);
            apex_json.write('type_name',                r.type_name);
            apex_json.write('requested_by_emp_code',    r.requested_by_emp_code);
            apex_json.write('requested_by_name',        r.requested_by_name);
            apex_json.write('requested_by_designation', r.requested_by_designation);
            apex_json.write('instruction',              r.instruction);
            apex_json.write('assigned_at',              to_char(r.assigned_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('due_at',                   to_char(r.due_at, 'DD-Mon-YYYY'));
            apex_json.write('priority_code',            r.priority_code);
            apex_json.write('total_amount',             r.total_amount);
            apex_json.write('currency_code',            r.currency_code);
            apex_json.write('elapsed_hours',            r.elapsed_hours);
            apex_json.write('detail_url',               signed_detail_url(r.document_id));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- 3. Returned Documents assigned to me (Creator returns + Route-step returns)
        apex_json.open_array('returned');
        for r in (
            select d.document_id, d.document_no, d.subject, dt.type_name,
                   d.priority_code, d.version_no, d.current_route_id,
                   d.total_amount, nvl(d.currency_code, 'BDT') currency_code,
                   dr.step_name,
                   case when d.current_route_id is null and d.creator_emp_id = l_emp_id
                        then 'CREATOR' else 'STEP' end return_kind,
                   (select h.comments
                      from df_action_history h
                     where h.document_id = d.document_id
                       and h.action_type = 'RETURNED'
                     order by h.action_at desc, h.action_id desc
                     fetch first 1 row only) return_reason,
                   (select trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')'
                      from df_action_history h
                      join employees e on e.id = h.action_by_emp_id
                     where h.document_id = d.document_id
                       and h.action_type = 'RETURNED'
                     order by h.action_at desc, h.action_id desc
                     fetch first 1 row only) returned_by_name,
                   (select h.action_at
                      from df_action_history h
                     where h.document_id = d.document_id
                       and h.action_type = 'RETURNED'
                     order by h.action_at desc, h.action_id desc
                     fetch first 1 row only) returned_at
              from df_document d
              join df_document_type dt on dt.type_id = d.type_id
              left join df_document_route dr on dr.route_id = d.current_route_id
             where d.current_status = 'RETURNED'
               and d.current_assignee_emp_id = l_emp_id
             order by nvl(d.updated_at, d.created_at) desc
        ) loop
            l_ret_cnt := l_ret_cnt + 1;
            apex_json.open_object;
            apex_json.write('document_id',      r.document_id);
            apex_json.write('document_no',      r.document_no);
            apex_json.write('subject',          r.subject);
            apex_json.write('type_name',        r.type_name);
            apex_json.write('priority_code',    r.priority_code);
            apex_json.write('version_no',       r.version_no);
            apex_json.write('step_name',        r.step_name);
            apex_json.write('return_kind',      r.return_kind);
            apex_json.write('return_reason',    r.return_reason);
            apex_json.write('returned_by_name', r.returned_by_name);
            apex_json.write('returned_at',      to_char(r.returned_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('total_amount',     r.total_amount);
            apex_json.write('currency_code',    r.currency_code);
            apex_json.write('detail_url',       signed_detail_url(r.document_id));
            if r.return_kind = 'CREATOR' then
                apex_json.write('edit_url', signed_edit_url(r.document_id));
            end if;
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- 4. Received Approved Documents (V_DF_RECEIVED_DOCUMENTS)
        apex_json.open_array('received');
        for r in (
            select v.distribution_id, v.document_id, v.document_no, v.subject,
                   v.type_name, v.recipient_type, v.recipient_dept_name,
                   v.sent_by_emp_code, v.sent_by_name, v.sent_at,
                   v.delivery_status, v.viewed_at, v.acknowledged_at, v.message
              from v_df_received_documents v
             order by case when v.delivery_status = 'UNREAD' then 0
                           when v.delivery_status = 'READ'   then 1
                           else 2 end,
                      v.sent_at desc
             fetch first 200 rows only
        ) loop
            l_rec_cnt := l_rec_cnt + 1;
            if r.delivery_status = 'UNREAD' then
                l_rec_unread := l_rec_unread + 1;
            end if;

            apex_json.open_object;
            apex_json.write('distribution_id',     r.distribution_id);
            apex_json.write('document_id',         r.document_id);
            apex_json.write('document_no',         r.document_no);
            apex_json.write('subject',             r.subject);
            apex_json.write('type_name',           r.type_name);
            apex_json.write('recipient_type',      r.recipient_type);
            apex_json.write('recipient_dept_name', r.recipient_dept_name);
            apex_json.write('sent_by_emp_code',    r.sent_by_emp_code);
            apex_json.write('sent_by_name',        r.sent_by_name);
            apex_json.write('sent_at',             to_char(r.sent_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('delivery_status',     r.delivery_status);
            apex_json.write('viewed_at',           to_char(r.viewed_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('acknowledged_at',     to_char(r.acknowledged_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('message',             r.message);
            apex_json.write('can_ack_yn',
                case when r.recipient_type = 'EMPLOYEE' and r.delivery_status <> 'ACKNOWLEDGED'
                     then 'Y' else 'N' end);
            apex_json.write('can_mark_read_yn',
                case when r.recipient_type = 'EMPLOYEE' and r.delivery_status = 'UNREAD'
                     then 'Y' else 'N' end);
            apex_json.write('detail_url',          signed_detail_url(r.document_id));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_object('counts');
        apex_json.write('approvals',       l_app_cnt);
        apex_json.write('reviews',         l_rev_cnt);
        apex_json.write('returned',        l_ret_cnt);
        apex_json.write('received',        l_rec_cnt);
        apex_json.write('received_unread', l_rec_unread);
        apex_json.write('overdue',         l_overdue_cnt);
        apex_json.write('total_action',    l_app_cnt + l_rev_cnt + l_ret_cnt);
        apex_json.close_object;
    end write_inbox_data_json;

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
        apex_json.write('emp_id',   l_emp.employee_id);
        apex_json.write('emp_code', l_emp.employee_code);
        apex_json.write('emp_name', l_emp.employee_name);
        apex_json.close_object;

        write_inbox_data_json;

        apex_json.open_object('urls');
        if l_app_id is not null then
            apex_json.write('p120_create',
                apex_page.get_url(p_application => l_app_id, p_page => 120, p_session => l_sess));
            apex_json.write('p133_tracking',
                apex_page.get_url(p_application => l_app_id, p_page => 133, p_session => l_sess));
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

    procedure quick_complete_review(
        p_document_id in number,
        p_comments    in varchar2
    ) is
    begin
        pkg_df_review.complete_review(
            p_document_id => p_document_id,
            p_emp_id      => current_emp_required,
            p_comments    => trim(p_comments)
        );
    end quick_complete_review;

    procedure mark_received_viewed(p_distribution_id in number) is
    begin
        pkg_df_distribution.mark_viewed(
            p_distribution_id => p_distribution_id,
            p_emp_id          => current_emp_required
        );
    end mark_received_viewed;

    procedure acknowledge_received(p_distribution_id in number) is
    begin
        pkg_df_distribution.acknowledge_document(
            p_distribution_id => p_distribution_id,
            p_emp_id          => current_emp_required
        );
    end acknowledge_received;

end pkg_df_my_inbox_api;
/
