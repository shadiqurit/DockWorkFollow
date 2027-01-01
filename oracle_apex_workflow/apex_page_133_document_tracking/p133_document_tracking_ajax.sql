-- =============================================================================
-- Page 133 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: MAPPED_EMPLOYEE on both callbacks.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LIST_TRACKING
-- -----------------------------------------------------------------------------
declare
    l_scope   varchar2(20)  := nvl(trim(apex_application.g_x01), 'MY_DOCS');
    l_status  varchar2(30)  := nvl(trim(apex_application.g_x02), 'ALL');
    l_type_id number        := to_number(nullif(trim(apex_application.g_x03), ''));
    l_search  varchar2(200) := trim(apex_application.g_x04);
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_tracking_api.write_tracking_list_json(
        p_scope   => l_scope,
        p_status  => l_status,
        p_type_id => l_type_id,
        p_search  => l_search
    );
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: GET_DOCUMENT_TRACKING
-- -----------------------------------------------------------------------------
declare
    l_doc_id number := to_number(apex_application.g_x01);
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_tracking_api.write_document_tracking_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
