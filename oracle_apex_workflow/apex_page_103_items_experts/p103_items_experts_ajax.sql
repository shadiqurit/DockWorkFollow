-- =============================================================================
-- Page 103 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all nine callbacks.
-- Note: DELETE_ITEM and DELETE_ITEM_EXPERT enforce Super Admin ONLY
--       (EMPLOYEES.USER_GRP = 1) inside PKG_DF_ITEM_EXPERT_API and DB triggers.
-- Note:
--   - Uses 'error_msg' (not 'error') so APEX apex.server.process does not
--     intercept business validation errors as generic textStatus = "APEX".
--   - SAVE_ITEM and SAVE_ITEM_EXPERT read chunked f01 array (via apex.server.chunk),
--     with fallback to g_clob_01 / g_x01 for maximum APEX 21.2 compatibility.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LIST_ITEMS_EXPERTS
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_item_expert_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: SAVE_ITEM
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_item_id number;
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

    pkg_df_item_expert_api.save_item_json(
        p_payload => l_payload,
        p_item_id => l_item_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_id', l_item_id);
    apex_json.write('message', 'Item saved successfully.');
    pkg_df_item_expert_api.write_dashboard_data_json;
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
-- 3. Ajax Callback Name: TOGGLE_ITEM_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_item_id number      := to_number(apex_application.g_x01);
    l_target  varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_item_expert_api.toggle_item_active(
        p_item_id   => l_item_id,
        p_target_yn => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_id', l_item_id);
    apex_json.write('active_yn', l_target);
    apex_json.write('message', case when l_target = 'Y' then 'Item activated.' else 'Item deactivated.' end);
    pkg_df_item_expert_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: SAVE_ITEM_EXPERT
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_ie_id   number;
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

    pkg_df_item_expert_api.save_item_expert_json(
        p_payload        => l_payload,
        p_item_expert_id => l_ie_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_expert_id', l_ie_id);
    apex_json.write('message', 'Item expert assignment saved successfully.');
    pkg_df_item_expert_api.write_dashboard_data_json;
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
-- 5. Ajax Callback Name: TOGGLE_EXPERT_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_ie_id  number      := to_number(apex_application.g_x01);
    l_target varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_item_expert_api.toggle_item_expert_active(
        p_item_expert_id => l_ie_id,
        p_target_yn      => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_expert_id', l_ie_id);
    apex_json.write('active_yn', l_target);
    apex_json.write('message', case when l_target = 'Y' then 'Expert assignment activated.' else 'Expert assignment deactivated.' end);
    pkg_df_item_expert_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 6. Ajax Callback Name: PROMOTE_EXPERT_PRIMARY
-- -----------------------------------------------------------------------------
declare
    l_ie_id number := to_number(apex_application.g_x01);
begin
    pkg_df_item_expert_api.promote_expert_primary(
        p_item_expert_id => l_ie_id
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_expert_id', l_ie_id);
    apex_json.write('message', 'Expert promoted to Primary for its scope.');
    pkg_df_item_expert_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 7. Ajax Callback Name: SEARCH_EMPLOYEES
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_item_expert_api.write_employee_search_json(apex_application.g_x01);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 8. Ajax Callback Name: DELETE_ITEM (Super Admin Only, No Transactions)
-- -----------------------------------------------------------------------------
declare
    l_item_id number := to_number(apex_application.g_x01);
begin
    pkg_df_item_expert_api.delete_item(p_item_id => l_item_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_id', l_item_id);
    apex_json.write('message', 'Item deleted permanently.');
    pkg_df_item_expert_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 9. Ajax Callback Name: DELETE_ITEM_EXPERT (Super Admin Only, No Transactions)
-- -----------------------------------------------------------------------------
declare
    l_ie_id number := to_number(apex_application.g_x01);
begin
    pkg_df_item_expert_api.delete_item_expert(p_item_expert_id => l_ie_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('item_expert_id', l_ie_id);
    apex_json.write('message', 'Item expert assignment deleted permanently.');
    pkg_df_item_expert_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
