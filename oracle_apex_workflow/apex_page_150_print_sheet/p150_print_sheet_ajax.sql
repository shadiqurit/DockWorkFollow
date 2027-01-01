-- =============================================================================
-- Page 150 - AJAX Callback (Processing -> Ajax Callback)
-- Apply Authorization Scheme: MAPPED_EMPLOYEE.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LOAD_VERSION
--    x01 = document_id, x02 = version_no
-- -----------------------------------------------------------------------------
declare
    l_doc_id number := to_number(apex_application.g_x01);
    l_ver_no number := to_number(nullif(trim(apex_application.g_x02), ''));
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_print_api.write_print_sheet_json(
        p_document_id => l_doc_id,
        p_version_no  => l_ver_no
    );
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
