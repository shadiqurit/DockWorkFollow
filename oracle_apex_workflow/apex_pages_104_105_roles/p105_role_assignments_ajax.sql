-- =============================================================================
-- Page 105 - Role Assignments AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all five callbacks.
-- Note: DELETE_ROLE_ASSIGNMENT enforces Super Admin ONLY (EMPLOYEES.USER_GRP = 1).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LIST_ROLE_ASSIGNMENTS
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_role_api.write_role_assignments_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: SAVE_ROLE_ASSIGNMENT
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_asg_id  number;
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

    pkg_df_role_api.save_role_assignment_json(
        p_payload       => l_payload,
        p_assignment_id => l_asg_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('assignment_id', l_asg_id);
    apex_json.write('message', 'Role assignment saved successfully.');
    pkg_df_role_api.write_role_assignments_data_json;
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
-- 3. Ajax Callback Name: TOGGLE_ASSIGNMENT_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_asg_id number      := to_number(apex_application.g_x01);
    l_target varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_role_api.toggle_assignment_active(
        p_assignment_id => l_asg_id,
        p_target_yn     => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('assignment_id', l_asg_id);
    apex_json.write('active_yn', l_target);
    apex_json.write('message', case when l_target = 'Y' then 'Assignment activated.' else 'Assignment deactivated.' end);
    pkg_df_role_api.write_role_assignments_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: SEARCH_EMPLOYEES
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_role_api.write_employee_search_json(p_query => apex_application.g_x01);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 5. Ajax Callback Name: DELETE_ROLE_ASSIGNMENT (Super Admin Only, No Transactions)
-- -----------------------------------------------------------------------------
declare
    l_asg_id number := to_number(apex_application.g_x01);
begin
    pkg_df_role_api.delete_role_assignment(p_assignment_id => l_asg_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('assignment_id', l_asg_id);
    apex_json.write('message', 'Role assignment deleted permanently.');
    pkg_df_role_api.write_role_assignments_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
