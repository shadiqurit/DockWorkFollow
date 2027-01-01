-- =============================================================================
-- Page 114 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all five callbacks.
-- Note: DELETE_DELEGATION enforces Super Admin ONLY (EMPLOYEES.USER_GRP = 1)
--       and zero route transactions inside PKG_DF_DELEGATION_API and trigger.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LIST_DELEGATIONS
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_delegation_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: SAVE_DELEGATION
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_id      number;
begin
    dbms_lob.createtemporary(l_payload, true);

    if apex_application.g_f01.count > 0 then
        for i in 1 .. apex_application.g_f01.count loop
            if apex_application.g_f01(i) is not null then
                dbms_lob.writeappend(l_payload, length(apex_application.g_f01(i)), apex_application.g_f01(i));
            end if;
        end loop;
    elsif apex_application.g_clob_01 is not null
      and dbms_lob.getlength(apex_application.g_clob_01) > 0 then
        l_payload := apex_application.g_clob_01;
    elsif apex_application.g_x01 is not null then
        l_payload := to_clob(apex_application.g_x01);
    end if;

    pkg_df_delegation_api.save_delegation_json(
        p_payload       => l_payload,
        p_delegation_id => l_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('delegation_id', l_id);
    apex_json.write('message', 'Delegation saved successfully.');
    pkg_df_delegation_api.write_dashboard_data_json;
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
-- 3. Ajax Callback Name: TOGGLE_DELEGATION_ACTIVE
--    x01 = delegation_id, x02 = Y | N
-- -----------------------------------------------------------------------------
declare
    l_id     number      := to_number(apex_application.g_x01);
    l_target varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_delegation_api.toggle_delegation_active(
        p_delegation_id => l_id,
        p_target_yn     => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', case when l_target = 'Y' then 'Delegation activated.' else 'Delegation deactivated.' end);
    pkg_df_delegation_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: DELETE_DELEGATION (Super Admin Only, Zero Route Usage)
--    x01 = delegation_id
-- -----------------------------------------------------------------------------
declare
    l_id number := to_number(apex_application.g_x01);
begin
    pkg_df_delegation_api.delete_delegation(p_delegation_id => l_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Delegation deleted permanently.');
    pkg_df_delegation_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 5. Ajax Callback Name: SEARCH_EMPLOYEES
--    x01 = search term
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_delegation_api.write_employee_search_json(apex_application.g_x01);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
