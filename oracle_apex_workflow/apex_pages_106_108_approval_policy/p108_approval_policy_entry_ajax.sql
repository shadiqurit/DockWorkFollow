-- =============================================================================
-- Page 108 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all four processes.
-- Note: DELETE_RULE enforces Super Admin ONLY (EMPLOYEES.USER_GRP = 1).
-- Note:
--   - Uses 'error_msg' (not 'error') so APEX apex.server.process does not
--     intercept business validation errors as generic textStatus = "APEX".
--   - SAVE_POLICY reads chunked f01 array (via apex.server.chunk), with
--     fallback to g_clob_01 / g_x01 for maximum APEX 21.2 compatibility.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: SAVE_POLICY
-- -----------------------------------------------------------------------------
declare
    l_payload  clob;
    l_rule_id  number;
    l_edit_url varchar2(4000);
begin
    dbms_lob.createtemporary(l_payload, true);

    if apex_application.g_f01.count > 0 then
        for i in 1 .. apex_application.g_f01.count loop
            if apex_application.g_f01(i) is not null then
                dbms_lob.writeappend(
                    l_payload,
                    length(apex_application.g_f01(i)),
                    apex_application.g_f01(i)
                );
            end if;
        end loop;
    elsif apex_application.g_clob_01 is not null
      and dbms_lob.getlength(apex_application.g_clob_01) > 0 then
        l_payload := apex_application.g_clob_01;
    elsif apex_application.g_x01 is not null then
        l_payload := to_clob(apex_application.g_x01);
    end if;

    pkg_df_approval_rule_api.save_policy_json(
        p_payload => l_payload,
        p_rule_id => l_rule_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    l_edit_url := apex_page.get_url(
        p_page        => 108,
        p_clear_cache => '108',
        p_items       => 'P108_RULE_ID',
        p_values      => to_char(l_rule_id)
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('rule_id', l_rule_id);
    apex_json.write('edit_url', l_edit_url);
    apex_json.write('message', 'Approval policy and cumulative ladder saved successfully.');
    apex_json.open_array('steps');
    pkg_df_approval_rule_api.write_steps_json(l_rule_id);
    apex_json.close_array;
    apex_json.close_object;
exception
    when others then
        if l_payload is not null and dbms_lob.istemporary(l_payload) = 1 then
            dbms_lob.freetemporary(l_payload);
        end if;
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: SEARCH_EMPLOYEES
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.open_array('items');
    pkg_df_approval_rule_api.write_employee_search_json(apex_application.g_x01);
    apex_json.close_array;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 3. Ajax Callback Name: GET_WORKFLOW_CONTEXT
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.open_array('fixed_steps');
    pkg_df_approval_rule_api.write_workflow_context_json(to_number(apex_application.g_x01));
    apex_json.close_array;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: DELETE_RULE (Super Admin Only, No Route Transactions)
-- -----------------------------------------------------------------------------
declare
    l_rule_id number := to_number(apex_application.g_x01);
begin
    pkg_df_approval_rule_api.delete_rule(p_rule_id => l_rule_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('rule_id', l_rule_id);
    apex_json.write('list_url', apex_page.get_url(p_page => 106));
    apex_json.write('message', 'Approval policy deleted permanently.');
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
