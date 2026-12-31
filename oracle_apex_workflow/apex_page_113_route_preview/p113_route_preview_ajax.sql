-- =============================================================================
-- Page 113 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on both callbacks.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: SIMULATE_ROUTE
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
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

    pkg_df_step_preview_api.simulate_route_json(l_payload);

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;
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
    pkg_df_step_preview_api.write_employee_search_json(apex_application.g_x01);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
