-- =============================================================================
-- Page 121 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: MAPPED_EMPLOYEE on all nine callbacks.
-- Note: Every procedure inside PKG_DF_DOCUMENT_DETAIL_API enforces
--       CAN_VIEW_DOCUMENT / HAS_PENDING_WORKFLOW_TASK / HAS_PENDING_REVIEW
--       directly in the database.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: GET_DETAIL
-- -----------------------------------------------------------------------------
declare
    l_doc_id number := to_number(apex_application.g_x01);
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: WORKFLOW_ACTION
--    x01 = document_id, x02 = FORWARD | RECOMMEND | APPROVE | REJECT, x03 = comments
-- -----------------------------------------------------------------------------
declare
    l_doc_id   number         := to_number(apex_application.g_x01);
    l_action   varchar2(20)   := upper(trim(apex_application.g_x02));
    l_comments varchar2(2000) := apex_application.g_x03;
begin
    pkg_df_document_detail_api.do_workflow_action(
        p_document_id => l_doc_id,
        p_action      => l_action,
        p_comments    => l_comments
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message',
        case l_action
            when 'FORWARD'   then 'Document forwarded to the next step.'
            when 'RECOMMEND' then 'Document recommended to the next step.'
            when 'APPROVE'   then 'Approval recorded successfully.'
            when 'REJECT'    then 'Document rejected.'
            else 'Action completed.'
        end);
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 3. Ajax Callback Name: RETURN_DOCUMENT
--    x01 = document_id, x02 = PREVIOUS | CREATOR | SPECIFIC, x03 = route_id, x04 = reason
-- -----------------------------------------------------------------------------
declare
    l_doc_id   number         := to_number(apex_application.g_x01);
    l_mode     varchar2(20)   := upper(trim(apex_application.g_x02));
    l_route_id number         := to_number(nullif(trim(apex_application.g_x03), ''));
    l_reason   varchar2(2000) := apex_application.g_x04;
begin
    pkg_df_document_detail_api.do_return_document(
        p_document_id     => l_doc_id,
        p_return_mode     => l_mode,
        p_return_route_id => l_route_id,
        p_comments        => l_reason
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Document returned successfully.');
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: REQUEST_REVIEW
--    x01 = document_id, x02 = reviewer_emp_id, x03 = due_date (YYYY-MM-DD), x04 = instruction
-- -----------------------------------------------------------------------------
declare
    l_doc_id   number         := to_number(apex_application.g_x01);
    l_rev_emp  number         := to_number(nullif(trim(apex_application.g_x02), ''));
    l_due_dt   varchar2(30)   := trim(apex_application.g_x03);
    l_inst     varchar2(2000) := apex_application.g_x04;
begin
    pkg_df_document_detail_api.do_request_review(
        p_document_id     => l_doc_id,
        p_reviewer_emp_id => l_rev_emp,
        p_instruction     => l_inst,
        p_due_date        => l_due_dt
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Review request sent.');
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 5. Ajax Callback Name: COMPLETE_REVIEW
--    x01 = document_id, x02 = review comments
-- -----------------------------------------------------------------------------
declare
    l_doc_id   number         := to_number(apex_application.g_x01);
    l_comments varchar2(2000) := apex_application.g_x02;
begin
    pkg_df_document_detail_api.do_complete_review(
        p_document_id => l_doc_id,
        p_comments    => l_comments
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Review completed and returned to the requesting approver.');
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 6. Ajax Callback Name: DISTRIBUTE_DOCUMENT
--    x01 = document_id, x02 = EMPLOYEE | DEPARTMENT, x03 = emp_id, x04 = dept_id, x05 = message
-- -----------------------------------------------------------------------------
declare
    l_doc_id   number         := to_number(apex_application.g_x01);
    l_rtype    varchar2(20)   := upper(trim(apex_application.g_x02));
    l_emp_id   number         := to_number(nullif(trim(apex_application.g_x03), ''));
    l_dept_id  number         := to_number(nullif(trim(apex_application.g_x04), ''));
    l_msg      varchar2(2000) := apex_application.g_x05;
begin
    pkg_df_document_detail_api.do_distribute_document(
        p_document_id       => l_doc_id,
        p_recipient_type    => l_rtype,
        p_recipient_emp_id  => l_emp_id,
        p_recipient_dept_id => l_dept_id,
        p_message           => l_msg
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Document distributed successfully.');
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 7. Ajax Callback Name: ACKNOWLEDGE_DISTRIBUTION
--    x01 = distribution_id, x02 = document_id
-- -----------------------------------------------------------------------------
declare
    l_dist_id number := to_number(apex_application.g_x01);
    l_doc_id  number := to_number(apex_application.g_x02);
begin
    pkg_df_document_detail_api.do_acknowledge_distribution(l_dist_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Document receipt acknowledged.');
    pkg_df_document_detail_api.write_document_detail_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 8. Ajax Callback Name: SEARCH_EMPLOYEES
--    x01 = search term
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_document_detail_api.write_employee_search_json(apex_application.g_x01);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 9. Ajax Callback Name: DOWNLOAD_ATTACHMENT
--    x01 = attachment_id, x02 = inline_yn ('Y' for inline preview, default 'N')
-- -----------------------------------------------------------------------------
begin
    pkg_df_document_detail_api.download_attachment(
        p_attachment_id => to_number(apex_application.g_x01),
        p_inline_yn     => nvl(trim(apex_application.g_x02), 'N')
    );
end;
