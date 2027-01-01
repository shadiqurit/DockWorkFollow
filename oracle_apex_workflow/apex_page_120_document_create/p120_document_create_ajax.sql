-- =============================================================================
-- Page 120 - AJAX Callbacks (Processing -> Ajax Callback)
-- Apply Authorization Scheme: MAPPED_EMPLOYEE on all ten callbacks.
-- Note: DELETE_DRAFT and DELETE_COMMITTED_ATTACHMENT enforce Super Admin ONLY
--       (EMPLOYEES.USER_GRP = 1) inside PKG_DF_DOCUMENT and DB triggers.
-- Note:
--   - Uses 'error_msg' (not 'error') so APEX apex.server.process does not
--     intercept business validation errors as generic textStatus = "APEX".
--   - Large payloads (CLOB body / base64 attachments) read chunked f01 array
--     (via apex.server.chunk), with fallback to g_clob_01 / g_x01.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Ajax Callback Name: LOAD_DOCUMENT
-- -----------------------------------------------------------------------------
declare
    l_doc_id number := to_number(apex_application.g_x01);
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_document_create_api.write_document_json(l_doc_id);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 2. Ajax Callback Name: LIST_MY_DRAFTS
-- -----------------------------------------------------------------------------
begin
    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_document_create_api.write_my_drafts_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 3. Ajax Callback Name: SAVE_DOCUMENT
-- -----------------------------------------------------------------------------
declare
    l_payload  clob;
    l_doc_id   number;
    l_lock_ver number;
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

    pkg_df_document_create_api.save_document_json(
        p_payload     => l_payload,
        p_document_id => l_doc_id,
        p_lock_ver    => l_lock_ver
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('document_id', l_doc_id);
    apex_json.write('lock_version', l_lock_ver);
    apex_json.write('message', 'Draft saved successfully.');
    pkg_df_document_create_api.write_document_json(l_doc_id);
    pkg_df_document_create_api.write_my_drafts_json;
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
-- 4. Ajax Callback Name: SUBMIT_DOCUMENT
-- -----------------------------------------------------------------------------
declare
    l_payload   clob;
    l_doc_id    number;
    l_doc_no    varchar2(60);
    l_action    varchar2(30);
    l_next_step varchar2(150);
    l_next_emp  varchar2(255);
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

    pkg_df_document_create_api.submit_or_resubmit_json(
        p_payload        => l_payload,
        p_document_id    => l_doc_id,
        p_document_no    => l_doc_no,
        p_action_taken   => l_action,
        p_next_step_name => l_next_step,
        p_next_emp_name  => l_next_emp
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('document_id', l_doc_id);
    apex_json.write('document_no', l_doc_no);
    apex_json.write('action_taken', l_action);
    apex_json.write('next_step_name', l_next_step);
    apex_json.write('next_emp_name', l_next_emp);
    apex_json.write('detail_url',
        apex_page.get_url(
            p_application => v('APP_ID'),
            p_page        => 121,
            p_session     => v('APP_SESSION'),
            p_items       => 'P121_DOCUMENT_ID',
            p_values      => to_char(l_doc_id)));
    apex_json.write('message',
        case when l_action = 'RESUBMITTED'
             then 'Document ' || l_doc_no || ' resubmitted successfully.'
             else 'Document ' || l_doc_no || ' submitted for approval.'
        end);
    pkg_df_document_create_api.write_my_drafts_json;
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
-- 5. Ajax Callback Name: PREVIEW_ROUTE
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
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

    pkg_df_document_create_api.preview_route_json(l_payload);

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
-- 6. Ajax Callback Name: STAGE_ATTACHMENT
-- -----------------------------------------------------------------------------
declare
    l_payload clob;
    l_seq_id  number;
    l_doc_key varchar2(40) := nvl(trim(apex_application.g_x01), 'NEW');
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
    end if;

    pkg_df_document_create_api.stage_attachment_json(
        p_payload => l_payload,
        p_seq_id  => l_seq_id
    );

    if dbms_lob.istemporary(l_payload) = 1 then
        dbms_lob.freetemporary(l_payload);
    end if;

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('seq_id', l_seq_id);
    pkg_df_document_create_api.write_staged_attachments_json(l_doc_key);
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
-- 7. Ajax Callback Name: REMOVE_STAGED_ATTACHMENT
-- -----------------------------------------------------------------------------
declare
    l_seq_id  number       := to_number(apex_application.g_x01);
    l_doc_key varchar2(40) := nvl(trim(apex_application.g_x02), 'NEW');
begin
    pkg_df_document_create_api.remove_staged_attachment(l_seq_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    pkg_df_document_create_api.write_staged_attachments_json(l_doc_key);
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 8. Ajax Callback Name: DELETE_COMMITTED_ATTACHMENT (Super Admin Only, Draft)
-- -----------------------------------------------------------------------------
declare
    l_att_id number := to_number(apex_application.g_x01);
    l_doc_id number := to_number(apex_application.g_x02);
begin
    pkg_df_document_create_api.delete_committed_attachment(l_att_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Attachment deleted.');
    if l_doc_id is not null then
        pkg_df_document_create_api.write_document_json(l_doc_id);
    end if;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 9. Ajax Callback Name: CANCEL_DOCUMENT
-- -----------------------------------------------------------------------------
declare
    l_doc_id number         := to_number(apex_application.g_x01);
    l_reason varchar2(2000) := apex_application.g_x02;
begin
    pkg_df_document_create_api.cancel_document(
        p_document_id => l_doc_id,
        p_reason      => l_reason
    );

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Document cancelled.');
    pkg_df_document_create_api.write_my_drafts_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;


-- -----------------------------------------------------------------------------
-- 10. Ajax Callback Name: DELETE_DRAFT (Super Admin Only, Unsubmitted Draft)
-- -----------------------------------------------------------------------------
declare
    l_doc_id number := to_number(apex_application.g_x01);
begin
    pkg_df_document_create_api.delete_draft(l_doc_id);

    apex_json.open_object;
    apex_json.write('ok', true);
    apex_json.write('message', 'Draft deleted permanently.');
    pkg_df_document_create_api.write_my_drafts_json;
    apex_json.close_object;
exception
    when others then
        apex_json.open_object;
        apex_json.write('ok', false);
        apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
        apex_json.close_object;
end;
