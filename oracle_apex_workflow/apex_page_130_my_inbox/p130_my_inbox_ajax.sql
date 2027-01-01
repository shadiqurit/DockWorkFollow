-- =============================================================================
-- Page 130 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: MAPPED_EMPLOYEE on all four callbacks.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: REFRESH_INBOX
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_my_inbox_api.write_inbox_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: COMPLETE_REVIEW
--    x01 = document_id, x02 = review comments
-- -----------------------------------------------------------------------------
declare
    l_doc_id   number         := to_number(apex_application.g_x01);
    l_comments varchar2(2000) := apex_application.g_x02;
begin
    pkg_df_my_inbox_api.quick_complete_review(
        p_document_id => l_doc_id,
        p_comments    => l_comments
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Review completed and returned to the requesting approver.');
    pkg_df_my_inbox_api.write_inbox_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 3. Ajax Callback Name: MARK_VIEWED
--    x01 = distribution_id
-- -----------------------------------------------------------------------------
declare
    l_dist_id number := to_number(apex_application.g_x01);
begin
    pkg_df_my_inbox_api.mark_received_viewed(l_dist_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Marked as read.');
    pkg_df_my_inbox_api.write_inbox_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: ACKNOWLEDGE_RECEIVED
--    x01 = distribution_id
-- -----------------------------------------------------------------------------
declare
    l_dist_id number := to_number(apex_application.g_x01);
begin
    pkg_df_my_inbox_api.acknowledge_received(l_dist_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Document receipt acknowledged.');
    pkg_df_my_inbox_api.write_inbox_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
