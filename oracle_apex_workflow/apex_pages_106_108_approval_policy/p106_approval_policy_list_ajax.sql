-- =============================================================================
-- Page 106 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on both processes.
-- Note: Uses 'error_msg' (not 'error') so APEX apex.server.process does not
--       intercept business validation errors as generic textStatus = "APEX".
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: TOGGLE_RULE_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_rule_id number      := to_number(apex_application.g_x01);
    l_target  varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_approval_rule_api.toggle_rule_active(
        p_rule_id   => l_rule_id,
        p_target_yn => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('rule_id', l_rule_id);
    apex_json.write('active_yn', l_target);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: CLONE_RULE
-- -----------------------------------------------------------------------------
declare
    l_src_id   number := to_number(apex_application.g_x01);
    l_new_id   number;
    l_edit_url varchar2(4000);
begin
    pkg_df_approval_rule_api.clone_rule(
        p_source_rule_id => l_src_id,
        p_new_rule_id    => l_new_id
    );

    l_edit_url := apex_page.get_url(
        p_page        => 108,
        p_clear_cache => '108',
        p_items       => 'P108_RULE_ID',
        p_values      => to_char(l_new_id)
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('rule_id', l_new_id);
    apex_json.write('edit_url', l_edit_url);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
