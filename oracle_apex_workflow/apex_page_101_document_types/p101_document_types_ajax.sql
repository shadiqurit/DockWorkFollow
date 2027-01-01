-- =============================================================================
-- Page 101 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: WORKFLOW_ADMIN on all eight callbacks.
-- Note: DELETE_DOC_TYPE and DELETE_NUMBER_FORMAT enforce Super Admin ONLY
--       (EMPLOYEES.USER_GRP = 1) inside PKG_DF_DOCUMENT_TYPE_API and DB triggers.
-- Note:
--   - Uses 'error_msg' (not 'error') so APEX apex.server.process does not
--     intercept business validation errors as generic textStatus = "APEX".
--   - SAVE_DOC_TYPE and SAVE_NUMBER_FORMAT read chunked f01 array (via apex.server.chunk),
--     with fallback to g_clob_01 / g_x01 for maximum APEX 21.2 compatibility.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LIST_DOC_TYPES
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_document_type_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: SAVE_DOC_TYPE
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_type_id number;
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

    pkg_df_document_type_api.save_document_type_json(
        p_payload => l_payload,
        p_type_id => l_type_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('type_id', l_type_id);
    apex_json.write('message', 'Document type saved successfully.');
    pkg_df_document_type_api.write_dashboard_data_json;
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
-- 3. Ajax Callback Name: TOGGLE_DOC_TYPE_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_type_id number      := to_number(apex_application.g_x01);
    l_target  varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_document_type_api.toggle_document_type_active(
        p_type_id   => l_type_id,
        p_target_yn => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('type_id', l_type_id);
    apex_json.write('active_yn', l_target);
    apex_json.write('message', case when l_target = 'Y' then 'Document type activated.' else 'Document type deactivated.' end);
    pkg_df_document_type_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 4. Ajax Callback Name: SAVE_NUMBER_FORMAT
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_fmt_id  number;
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

    pkg_df_document_type_api.save_number_format_json(
        p_payload          => l_payload,
        p_number_format_id => l_fmt_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('number_format_id', l_fmt_id);
    apex_json.write('message', 'Number format saved successfully.');
    pkg_df_document_type_api.write_dashboard_data_json;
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
-- 5. Ajax Callback Name: TOGGLE_NUMBER_FORMAT_ACTIVE
-- -----------------------------------------------------------------------------
declare
    l_fmt_id number      := to_number(apex_application.g_x01);
    l_target varchar2(1) := upper(trim(apex_application.g_x02));
begin
    pkg_df_document_type_api.toggle_number_format_active(
        p_number_format_id => l_fmt_id,
        p_target_yn        => l_target
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('number_format_id', l_fmt_id);
    apex_json.write('active_yn', l_target);
    apex_json.write('message', case when l_target = 'Y' then 'Number format activated.' else 'Number format deactivated.' end);
    pkg_df_document_type_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 6. Ajax Callback Name: PROVISION_DEFAULT_FORMAT
-- -----------------------------------------------------------------------------
declare
    l_type_id number := to_number(apex_application.g_x01);
    l_fmt_id  number;
begin
    pkg_df_document_type_api.provision_default_format(
        p_type_id          => l_type_id,
        p_number_format_id => l_fmt_id
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('type_id', l_type_id);
    apex_json.write('number_format_id', l_fmt_id);
    apex_json.write('message', 'Global default number format provisioned and activated.');
    pkg_df_document_type_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 7. Ajax Callback Name: DELETE_DOC_TYPE (Super Admin Only, No Transactions)
-- -----------------------------------------------------------------------------
declare
    l_type_id number := to_number(apex_application.g_x01);
begin
    pkg_df_document_type_api.delete_document_type(p_type_id => l_type_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('type_id', l_type_id);
    apex_json.write('message', 'Document type deleted permanently.');
    pkg_df_document_type_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 8. Ajax Callback Name: DELETE_NUMBER_FORMAT (Super Admin Only, No Serials Issued)
-- -----------------------------------------------------------------------------
declare
    l_fmt_id number := to_number(apex_application.g_x01);
begin
    pkg_df_document_type_api.delete_number_format(p_number_format_id => l_fmt_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('number_format_id', l_fmt_id);
    apex_json.write('message', 'Number format deleted permanently.');
    pkg_df_document_type_api.write_dashboard_data_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
