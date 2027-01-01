-- =============================================================================
-- Page 109 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all six processes.
-- Note: DELETE_WORKFLOW enforces Super Admin ONLY (EMPLOYEES.USER_GRP = 1).
-- Note:
--   - Uses 'error_msg' (not 'error') so APEX apex.server.process does not
--     intercept business validation errors as generic textStatus = "APEX".
--   - SAVE_WORKFLOW reads chunked f01 array (via apex.server.chunk), with
--     fallback to g_clob_01 / g_x01 for maximum APEX 21.2 compatibility.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LIST_WORKFLOWS
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_workflow_api.write_workflow_list_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: GET_WORKFLOW
-- -----------------------------------------------------------------------------
declare
    l_wf_id number := to_number(apex_application.g_x01);
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_workflow_api.write_workflow_detail_json(l_wf_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 3. Ajax Callback Name: SAVE_WORKFLOW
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

    pkg_df_workflow_api.save_workflow_json(
        p_payload     => l_payload,
        p_workflow_id => l_wf_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('workflow_id', l_wf_id);
    apex_json.write('message', 'Workflow saved successfully.');
    pkg_df_workflow_api.write_workflow_list_json;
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
-- 4. Ajax Callback Name: TOGGLE_WORKFLOW_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_wf_id  number      := to_number(apex_application.g_x01);
    l_target varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_workflow_api.toggle_workflow_active(
        p_workflow_id => l_wf_id,
        p_target_yn   => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('workflow_id', l_wf_id);
    apex_json.write('active_yn', l_target);
    apex_json.write('message', case when l_target = 'Y' then 'Workflow activated.' else 'Workflow deactivated.' end);
    pkg_df_workflow_api.write_workflow_list_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 5. Ajax Callback Name: CREATE_NEW_VERSION
-- -----------------------------------------------------------------------------
declare
    l_src_id     number      := to_number(apex_application.g_x01);
    l_copy_steps varchar2(1) := nvl(upper(trim(apex_application.g_x02)), 'Y');
    l_new_id     number;
begin
    pkg_df_workflow_api.create_new_version(
        p_source_workflow_id => l_src_id,
        p_copy_steps_yn      => l_copy_steps,
        p_new_workflow_id    => l_new_id
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('workflow_id', l_new_id);
    apex_json.write('message', 'New draft workflow version created with copied steps.');
    pkg_df_workflow_api.write_workflow_list_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 6. Ajax Callback Name: DELETE_WORKFLOW (Super Admin Only, No Transactions)
-- -----------------------------------------------------------------------------
declare
    l_wf_id number := to_number(apex_application.g_x01);
begin
    pkg_df_workflow_api.delete_workflow(p_workflow_id => l_wf_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('workflow_id', l_wf_id);
    apex_json.write('message', 'Workflow deleted permanently.');
    pkg_df_workflow_api.write_workflow_list_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
