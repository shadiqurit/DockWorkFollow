-- =============================================================================
-- Page 111 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all four callbacks.
-- Note: DELETE_WORKFLOW_STEP enforces Super Admin ONLY (EMPLOYEES.USER_GRP = 1).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: GET_WORKFLOW_STEPS
-- -----------------------------------------------------------------------------
declare
    l_wf_id number := to_number(apex_application.g_x01);
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_step_preview_api.write_workflow_steps_json(l_wf_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: SAVE_WORKFLOW_STEPS
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_wf_id   number;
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

    pkg_df_step_preview_api.save_workflow_steps_json(
        p_payload     => l_payload,
        p_workflow_id => l_wf_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('workflow_id', l_wf_id);
    apex_json.write('message', 'Workflow steps and conditions saved successfully.');
    pkg_df_step_preview_api.write_workflow_steps_json(l_wf_id);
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
-- 3. Ajax Callback Name: SEARCH_EMPLOYEES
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


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: DELETE_WORKFLOW_STEP (Super Admin Only, No Transactions)
-- -----------------------------------------------------------------------------
declare
    l_step_id number := to_number(apex_application.g_x01);
    l_wf_id   number := to_number(apex_application.g_x02);
begin
    pkg_df_step_preview_api.delete_workflow_step(p_step_id => l_step_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('step_id', l_step_id);
    apex_json.write('message', 'Workflow step deleted permanently.');
    if l_wf_id is not null then
        pkg_df_step_preview_api.write_workflow_steps_json(l_wf_id);
    end if;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
