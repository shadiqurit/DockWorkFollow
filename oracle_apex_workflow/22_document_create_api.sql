-- =============================================================================
-- Document Create / Edit Studio API (Oracle 19c / APEX 21.2 - Page 120)
-- Objects created:
--   1. V_DF_MY_DRAFT_LIST         (creator's editable DRAFT and creator-RETURNED docs)
--   2. PKG_DF_DOCUMENT_CREATE_API (pure DB validation, JSON providers, atomic draft
--                                  save, submit/resubmit with staged attachment flush,
--                                  live route preview bridge, cancel, Super Admin delete)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_120_document_create/p120_document_create_html.sql.
--   - AJAX callbacks live in apex_page_120_document_create/p120_document_create_ajax.sql.
--   - Styles live in apex_page_120_document_create/p120_document_create.css.
--   - Client JS lives in apex_page_120_document_create/p120_document_create_global.js
--     and apex_page_120_document_create/p120_document_create_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_my_draft_list as
select d.document_id,
       d.document_no,
       d.type_id,
       dt.type_code,
       dt.type_name,
       dt.is_purchase_yn,
       d.subject,
       d.creator_emp_id,
       d.department_id,
       coalesce(trim(dep.dept_name), d.department_code) department_name,
       d.unit_id,
       coalesce(trim(br.name), d.unit_code) unit_name,
       d.company_id,
       coalesce(trim(co.code), d.company_code) company_code,
       trim(co.name) company_name,
       d.location_id,
       coalesce(trim(loc.name), d.location_code) location_name,
       d.document_date,
       d.priority_code,
       d.confidentiality_level,
       d.current_status,
       d.total_amount,
       d.currency_code,
       d.version_no,
       d.lock_version,
       p.primary_item_id,
       it.item_code primary_item_code,
       it.item_name primary_item_name,
       p.purchase_type,
       (select count(*)
          from df_purchase_item pi
         where pi.document_id = d.document_id) line_count,
       (select count(*)
          from df_document_attachment da
         where da.document_id = d.document_id) attachment_count,
       (select h.comments
          from df_action_history h
         where h.document_id = d.document_id
           and h.action_type = 'RETURNED'
         order by h.action_at desc, h.action_id desc
         fetch first 1 row only) last_return_comment,
       (select trim(re.f_name || ' ' || re.l_name)
          from df_action_history h
          join employees re on re.id = h.action_by_emp_id
         where h.document_id = d.document_id
           and h.action_type = 'RETURNED'
         order by h.action_at desc, h.action_id desc
         fetch first 1 row only) last_returned_by_name,
       (select h.action_at
          from df_action_history h
         where h.document_id = d.document_id
           and h.action_type = 'RETURNED'
         order by h.action_at desc, h.action_id desc
         fetch first 1 row only) last_returned_at,
       case
           when d.current_status = 'DRAFT'
            and d.document_no is null
            and d.submitted_at is null
            and d.current_route_id is null
           then 'Y'
           else 'N'
       end can_delete_yn,
       d.created_at,
       d.updated_at
  from df_document d
  join df_document_type dt on dt.type_id = d.type_id
  left join df_purchase p on p.document_id = d.document_id
  left join df_item it on it.item_id = p.primary_item_id
  left join company co on co.id = d.company_id
  left join departments dep on dep.id = d.department_id
  left join branch_depo br on br.id = d.unit_id
  left join branch_depo loc on loc.id = d.location_id
 where d.creator_emp_id = pkg_df_security.current_emp_id
   and (d.current_status = 'DRAFT'
        or (d.current_status = 'RETURNED' and d.current_route_id is null));

create or replace package pkg_df_document_create_api authid definer as
    c_attach_collection constant varchar2(30) := 'DF_P120_ATTACHMENTS';
    c_max_file_bytes    constant number       := 10485760; -- 10 MB

    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Page 120 initial bootstrap JSON
    function get_page_bootstrap_json(p_document_id in number default null) return clob;

    -- JSON writers for AJAX callbacks
    procedure write_my_drafts_json;
    procedure write_document_json(p_document_id in number);
    procedure write_staged_attachments_json(p_doc_key in varchar2 default null);

    -- Atomic draft create / update (header + purchase + line items)
    procedure save_document_json(
        p_payload     in  clob,
        p_document_id out number,
        p_lock_ver    out number
    );

    -- Atomic save + submit (DRAFT) or resubmit (creator-RETURNED) + flush staged attachments
    procedure submit_or_resubmit_json(
        p_payload        in  clob,
        p_document_id    out number,
        p_document_no    out varchar2,
        p_action_taken   out varchar2,
        p_next_step_name out varchar2,
        p_next_emp_name  out varchar2
    );

    -- Live route simulation bridge (reuses PKG_DF_STEP_PREVIEW_API.SIMULATE_ROUTE_JSON)
    procedure preview_route_json(p_payload in clob);

    -- Attachment staging in APEX_COLLECTIONS (pre-submission)
    procedure stage_attachment_json(
        p_payload in  clob,
        p_seq_id  out number
    );

    procedure remove_staged_attachment(p_seq_id in number);

    procedure clear_staged_attachments(p_doc_key in varchar2 default null);

    -- Super Admin delete of committed attachment / unsubmitted draft
    procedure delete_committed_attachment(p_attachment_id in number);
    procedure delete_draft(p_document_id in number);

    -- Creator cancel of DRAFT or creator-RETURNED document
    procedure cancel_document(
        p_document_id in number,
        p_reason      in varchar2
    );
end pkg_df_document_create_api;
/

create or replace package body pkg_df_document_create_api as

    -- -------------------------------------------------------------------------
    -- Internal helpers
    -- -------------------------------------------------------------------------
    function current_emp_required return number is
        l_emp_id number := pkg_df_security.current_emp_id;
    begin
        if l_emp_id is null then
            raise_application_error(-20080,
                'Your login is not mapped to an active employee. Contact Workflow Administration.');
        end if;
        return l_emp_id;
    end current_emp_required;

    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if p_obj is null or not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        elsif l_elem.is_number then
            return to_char(p_obj.get_number(p_key));
        elsif l_elem.is_boolean then
            return case when p_obj.get_boolean(p_key) then 'Y' else 'N' end;
        end if;
        return null;
    end json_str;

    function json_clob(p_obj in json_object_t, p_key in varchar2) return clob is
        l_elem json_element_t;
    begin
        if p_obj is null or not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return p_obj.get_clob(p_key);
        end if;
        return null;
    end json_clob;

    function json_num(p_obj in json_object_t, p_key in varchar2) return number is
        l_elem json_element_t;
        l_txt  varchar2(100);
    begin
        if p_obj is null or not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        elsif l_elem.is_string then
            l_txt := trim(p_obj.get_string(p_key));
            if l_txt is null then
                return null;
            end if;
            return to_number(replace(l_txt, ',', ''));
        end if;
        return null;
    exception
        when value_error then
            raise_application_error(-20701, 'Invalid numeric value for "' || p_key || '".');
    end json_num;

    function json_date(p_obj in json_object_t, p_key in varchar2) return date is
        l_txt varchar2(40) := json_str(p_obj, p_key);
    begin
        if l_txt is null then
            return null;
        end if;
        return to_date(substr(l_txt, 1, 10), 'YYYY-MM-DD');
    exception
        when others then
            raise_application_error(-20702, 'Invalid date value for "' || p_key || '" (expected YYYY-MM-DD).');
    end json_date;

    function is_allowed_mime(p_file_name in varchar2, p_mime in varchar2) return boolean is
        l_ext  varchar2(30) := lower(regexp_substr(p_file_name, '\.[^.]+$'));
        l_mime varchar2(255) := lower(trim(p_mime));
    begin
        if l_ext in (
            '.pdf', '.png', '.jpg', '.jpeg', '.gif', '.webp',
            '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
            '.csv', '.txt', '.zip'
        ) then
            return true;
        end if;
        if l_mime in (
            'application/pdf',
            'image/png', 'image/jpeg', 'image/gif', 'image/webp',
            'application/msword',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'application/vnd.ms-excel',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'application/vnd.ms-powerpoint',
            'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            'text/csv', 'text/plain', 'application/zip'
        ) then
            return true;
        end if;
        return false;
    end is_allowed_mime;

    function doc_key_for(p_document_id in number) return varchar2 is
    begin
        if p_document_id is null then
            return 'NEW';
        end if;
        return to_char(p_document_id);
    end doc_key_for;

    procedure ensure_attach_collection is
    begin
        if not apex_collection.collection_exists(c_attach_collection) then
            apex_collection.create_collection(c_attach_collection);
        end if;
    end ensure_attach_collection;

    procedure lookup_org_codes(
        p_company_id   in  number,
        p_unit_id      in  number,
        p_location_id  in  number,
        p_dept_id      in  number,
        p_company_code out varchar2,
        p_unit_code    out varchar2,
        p_loc_code     out varchar2,
        p_dept_code    out varchar2
    ) is
    begin
        p_company_code := null;
        p_unit_code    := null;
        p_loc_code     := null;
        p_dept_code    := null;

        if p_company_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into p_company_code
                  from company
                 where id = p_company_id;
            exception when no_data_found then null;
            end;
        end if;

        if p_unit_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into p_unit_code
                  from branch_depo
                 where id = p_unit_id;
            exception when no_data_found then null;
            end;
        end if;

        if p_location_id is not null then
            begin
                select substr(nvl(trim(code), trim(name)), 1, 30)
                  into p_loc_code
                  from branch_depo
                 where id = p_location_id;
            exception when no_data_found then null;
            end;
        end if;

        if p_dept_id is not null then
            begin
                select substr(trim(dept_name), 1, 200)
                  into p_dept_code
                  from departments
                 where id = p_dept_id;
            exception when no_data_found then null;
            end;
        end if;
    end lookup_org_codes;

    -- -------------------------------------------------------------------------
    -- Public: emit_clob
    -- -------------------------------------------------------------------------
    procedure emit_clob(p_clob in clob) is
        l_len   pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_pos   pls_integer := 1;
        l_chunk pls_integer := 8000;
    begin
        while l_pos <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_pos));
            l_pos := l_pos + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Internal JSON section writers
    -- -------------------------------------------------------------------------
    procedure write_staged_array(p_doc_key in varchar2) is
    begin
        apex_json.open_array('staged_attachments');
        if apex_collection.collection_exists(c_attach_collection) then
            for r in (
                select seq_id,
                       c001 file_name,
                       c002 mime_type,
                       c003 attachment_type,
                       c004 doc_key,
                       n001 file_size,
                       d001 uploaded_at
                  from apex_collections
                 where collection_name = c_attach_collection
                   and (p_doc_key is null or c004 = p_doc_key)
                 order by seq_id
            ) loop
                apex_json.open_object;
                apex_json.write('seq_id',          r.seq_id);
                apex_json.write('file_name',       r.file_name);
                apex_json.write('mime_type',       r.mime_type);
                apex_json.write('attachment_type', r.attachment_type);
                apex_json.write('doc_key',         r.doc_key);
                apex_json.write('file_size',       r.file_size);
                apex_json.write('uploaded_at',     to_char(r.uploaded_at, 'YYYY-MM-DD HH24:MI'));
                apex_json.close_object;
            end loop;
        end if;
        apex_json.close_array;
    end write_staged_array;

    procedure write_my_drafts_array is
        l_draft_cnt    number := 0;
        l_returned_cnt number := 0;
    begin
        apex_json.open_array('my_drafts');
        for r in (
            select *
              from v_df_my_draft_list
             order by case when current_status = 'RETURNED' then 0 else 1 end,
                      nvl(updated_at, created_at) desc,
                      document_id desc
        ) loop
            if r.current_status = 'RETURNED' then
                l_returned_cnt := l_returned_cnt + 1;
            else
                l_draft_cnt := l_draft_cnt + 1;
            end if;

            apex_json.open_object;
            apex_json.write('document_id',           r.document_id);
            apex_json.write('document_no',           r.document_no);
            apex_json.write('type_id',               r.type_id);
            apex_json.write('type_code',             r.type_code);
            apex_json.write('type_name',             r.type_name);
            apex_json.write('is_purchase_yn',        r.is_purchase_yn);
            apex_json.write('subject',               r.subject);
            apex_json.write('department_name',       r.department_name);
            apex_json.write('company_code',          r.company_code);
            apex_json.write('location_name',         r.location_name);
            apex_json.write('document_date',         to_char(r.document_date, 'YYYY-MM-DD'));
            apex_json.write('priority_code',         r.priority_code);
            apex_json.write('confidentiality_level', r.confidentiality_level);
            apex_json.write('current_status',        r.current_status);
            apex_json.write('total_amount',          r.total_amount);
            apex_json.write('currency_code',         r.currency_code);
            apex_json.write('version_no',            r.version_no);
            apex_json.write('primary_item_name',     r.primary_item_name);
            apex_json.write('line_count',            r.line_count);
            apex_json.write('attachment_count',      r.attachment_count);
            apex_json.write('last_return_comment',   r.last_return_comment);
            apex_json.write('last_returned_by_name', r.last_returned_by_name);
            apex_json.write('last_returned_at',      to_char(r.last_returned_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.write('can_delete_yn',         r.can_delete_yn);
            apex_json.write('updated_at',            to_char(nvl(r.updated_at, r.created_at), 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_object('draft_counts');
        apex_json.write('drafts',   l_draft_cnt);
        apex_json.write('returned', l_returned_cnt);
        apex_json.write('total',    l_draft_cnt + l_returned_cnt);
        apex_json.close_object;
    end write_my_drafts_array;

    procedure write_single_document_object(p_document_id in number) is
        l_emp_id number := current_emp_required;
        l_doc    df_document%rowtype;
        l_type   df_document_type%rowtype;
        l_pur    df_purchase%rowtype;
        l_has_pur boolean := false;
        l_ret_comment varchar2(4000);
        l_ret_by      varchar2(255);
        l_ret_at      varchar2(60);
    begin
        begin
            select *
              into l_doc
              from df_document
             where document_id = p_document_id;
        exception
            when no_data_found then
                raise_application_error(-20012, 'Document not found: ' || p_document_id);
        end;

        if l_doc.creator_emp_id <> l_emp_id then
            raise_application_error(-20010, 'Only the document creator may open this document in the editor.');
        end if;

        if not (l_doc.current_status = 'DRAFT'
                or (l_doc.current_status = 'RETURNED' and l_doc.current_route_id is null)) then
            raise_application_error(-20011,
                'Document #' || p_document_id || ' is currently ' || l_doc.current_status ||
                ' and cannot be edited here.');
        end if;

        select * into l_type from df_document_type where type_id = l_doc.type_id;

        begin
            select * into l_pur from df_purchase where document_id = p_document_id;
            l_has_pur := true;
        exception
            when no_data_found then
                l_has_pur := false;
        end;

        if l_doc.current_status = 'RETURNED' then
            begin
                select h.comments,
                       trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')',
                       to_char(h.action_at, 'DD-Mon-YYYY HH24:MI')
                  into l_ret_comment, l_ret_by, l_ret_at
                  from df_action_history h
                  join employees e on e.id = h.action_by_emp_id
                 where h.document_id = p_document_id
                   and h.action_type = 'RETURNED'
                 order by h.action_at desc, h.action_id desc
                 fetch first 1 row only;
            exception when no_data_found then null;
            end;
        end if;

        apex_json.open_object('document');
        apex_json.write('document_id',           l_doc.document_id);
        apex_json.write('document_no',           l_doc.document_no);
        apex_json.write('type_id',               l_doc.type_id);
        apex_json.write('type_code',             l_type.type_code);
        apex_json.write('type_name',             l_type.type_name);
        apex_json.write('is_purchase_yn',        l_type.is_purchase_yn);
        apex_json.write('subject',               l_doc.subject);
        apex_json.write('body_clob',             l_doc.body_clob);
        apex_json.write('creator_emp_id',        l_doc.creator_emp_id);
        apex_json.write('department_id',         l_doc.department_id);
        apex_json.write('department_code',       l_doc.department_code);
        apex_json.write('unit_id',               l_doc.unit_id);
        apex_json.write('unit_code',             l_doc.unit_code);
        apex_json.write('company_id',            l_doc.company_id);
        apex_json.write('company_code',          l_doc.company_code);
        apex_json.write('location_id',           l_doc.location_id);
        apex_json.write('location_code',         l_doc.location_code);
        apex_json.write('document_date',         to_char(l_doc.document_date, 'YYYY-MM-DD'));
        apex_json.write('priority_code',         l_doc.priority_code);
        apex_json.write('confidentiality_level', l_doc.confidentiality_level);
        apex_json.write('current_status',        l_doc.current_status);
        apex_json.write('total_amount',          l_doc.total_amount);
        apex_json.write('currency_code',         nvl(l_doc.currency_code, 'BDT'));
        apex_json.write('version_no',            l_doc.version_no);
        apex_json.write('lock_version',          l_doc.lock_version);
        apex_json.write('can_delete_yn',
            case when l_doc.current_status = 'DRAFT' and l_doc.document_no is null and l_doc.submitted_at is null
                 then 'Y' else 'N' end);
        apex_json.write('return_comment',        l_ret_comment);
        apex_json.write('returned_by_name',      l_ret_by);
        apex_json.write('returned_at',           l_ret_at);

        if l_has_pur then
            apex_json.open_object('purchase');
            apex_json.write('purchase_id',     l_pur.purchase_id);
            apex_json.write('primary_item_id', l_pur.primary_item_id);
            apex_json.write('purchase_type',   l_pur.purchase_type);
            apex_json.write('total_amount',    l_pur.total_amount);
            apex_json.write('currency_code',   l_pur.currency_code);
            apex_json.write('purpose',         l_pur.purpose);
            apex_json.write('required_date',   to_char(l_pur.required_date, 'YYYY-MM-DD'));
            apex_json.close_object;
        end if;

        apex_json.open_array('purchase_items');
        for pi in (
            select pi.purchase_item_id,
                   pi.item_id,
                   it.item_code,
                   it.item_name,
                   pi.description,
                   pi.qty,
                   pi.unit_price,
                   pi.total_amount
              from df_purchase_item pi
              join df_item it on it.item_id = pi.item_id
             where pi.document_id = p_document_id
             order by pi.purchase_item_id
        ) loop
            apex_json.open_object;
            apex_json.write('purchase_item_id', pi.purchase_item_id);
            apex_json.write('item_id',          pi.item_id);
            apex_json.write('item_code',        pi.item_code);
            apex_json.write('item_name',        pi.item_name);
            apex_json.write('description',      pi.description);
            apex_json.write('qty',              pi.qty);
            apex_json.write('unit_price',       pi.unit_price);
            apex_json.write('total_amount',     pi.total_amount);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('committed_attachments');
        for att in (
            select attachment_id,
                   version_no,
                   file_name,
                   mime_type,
                   file_size,
                   attachment_type,
                   uploaded_by,
                   uploaded_at
              from df_document_attachment
             where document_id = p_document_id
             order by version_no desc, attachment_id desc
        ) loop
            apex_json.open_object;
            apex_json.write('attachment_id',   att.attachment_id);
            apex_json.write('version_no',      att.version_no);
            apex_json.write('file_name',       att.file_name);
            apex_json.write('mime_type',       att.mime_type);
            apex_json.write('file_size',       att.file_size);
            apex_json.write('attachment_type', att.attachment_type);
            apex_json.write('uploaded_by',     att.uploaded_by);
            apex_json.write('uploaded_at',     to_char(att.uploaded_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        write_staged_array(doc_key_for(p_document_id));

        apex_json.close_object;
    end write_single_document_object;

    -- -------------------------------------------------------------------------
    -- Public: get_page_bootstrap_json
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json(p_document_id in number default null) return clob is
        l_emp_id number := current_emp_required;
        l_emp    v_df_employee%rowtype;
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
        l_clob   clob;
    begin
        select *
          into l_emp
          from v_df_employee
         where employee_id = l_emp_id;

        apex_json.initialize_clob_output(p_preserve => false);
        apex_json.open_object;
        apex_json.write('ok', true);
        apex_json.write('today', to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('max_file_bytes', c_max_file_bytes);

        -- Current user defaults
        apex_json.open_object('current_user');
        apex_json.write('emp_id',            l_emp.employee_id);
        apex_json.write('emp_code',          l_emp.employee_code);
        apex_json.write('emp_name',          l_emp.employee_name);
        apex_json.write('email',             l_emp.email);
        apex_json.write('designation_name',  l_emp.designation_name);
        apex_json.write('department_id',     l_emp.department_id);
        apex_json.write('department_name',   l_emp.department_name);
        apex_json.write('unit_id',           l_emp.unit_id);
        apex_json.write('unit_code',         l_emp.unit_code);
        apex_json.write('unit_name',         l_emp.unit_name);
        apex_json.write('company_id',        l_emp.company_id);
        apex_json.write('company_code',      l_emp.company_code);
        apex_json.write('company_name',      l_emp.company_name);
        apex_json.write('location_id',       l_emp.location_id);
        apex_json.write('location_code',     l_emp.location_code);
        apex_json.write('location_name',     l_emp.location_name);
        apex_json.write('is_super_admin_yn', l_emp.is_super_admin_yn);
        apex_json.close_object;

        -- Active Document Types
        apex_json.open_array('document_types');
        for r in (
            select dt.type_id,
                   dt.type_code,
                   dt.type_name,
                   dt.description,
                   dt.is_purchase_yn,
                   dt.allow_review_yn,
                   dt.allow_return_yn,
                   dt.allow_distribution_yn,
                   dt.number_prefix,
                   (select count(*)
                      from df_workflow w
                     where w.type_id = dt.type_id
                       and w.active_yn = 'Y'
                       and trunc(sysdate) between w.effective_from and nvl(w.effective_to, date '2999-12-31')) active_wf_count
              from df_document_type dt
             where dt.active_yn = 'Y'
             order by case when dt.is_purchase_yn = 'Y' then 0 else 1 end,
                      dt.type_name
        ) loop
            apex_json.open_object;
            apex_json.write('type_id',               r.type_id);
            apex_json.write('type_code',             r.type_code);
            apex_json.write('type_name',             r.type_name);
            apex_json.write('description',           r.description);
            apex_json.write('is_purchase_yn',        r.is_purchase_yn);
            apex_json.write('allow_review_yn',       r.allow_review_yn);
            apex_json.write('allow_return_yn',       r.allow_return_yn);
            apex_json.write('allow_distribution_yn', r.allow_distribution_yn);
            apex_json.write('number_prefix',         r.number_prefix);
            apex_json.write('active_wf_count',       r.active_wf_count);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Active Items (for Procurement)
        apex_json.open_array('items');
        for r in (
            select item_id,
                   item_code,
                   item_name,
                   category_id,
                   category_code,
                   department_id,
                   company_id,
                   unit_id
              from df_item
             where active_yn = 'Y'
             order by item_name
        ) loop
            apex_json.open_object;
            apex_json.write('item_id',       r.item_id);
            apex_json.write('item_code',     r.item_code);
            apex_json.write('item_name',     r.item_name);
            apex_json.write('category_id',   r.category_id);
            apex_json.write('category_code', r.category_code);
            apex_json.write('department_id', r.department_id);
            apex_json.write('company_id',    r.company_id);
            apex_json.write('unit_id',       r.unit_id);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Organization LOVs
        apex_json.open_array('companies');
        for r in (select company_id, company_code, company_name, display_label from v_df_company order by display_label) loop
            apex_json.open_object;
            apex_json.write('id',    r.company_id);
            apex_json.write('code',  r.company_code);
            apex_json.write('name',  r.company_name);
            apex_json.write('label', r.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('branches');
        for r in (select branch_depo_id, branch_code, branch_name, branch_type, display_label from v_df_branch_depo order by display_label) loop
            apex_json.open_object;
            apex_json.write('id',    r.branch_depo_id);
            apex_json.write('code',  r.branch_code);
            apex_json.write('name',  r.branch_name);
            apex_json.write('kind',  r.branch_type);
            apex_json.write('label', r.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('departments');
        for r in (select department_id, department_name, company_id, company_code, display_label from v_df_department order by display_label) loop
            apex_json.open_object;
            apex_json.write('id',         r.department_id);
            apex_json.write('name',       r.department_name);
            apex_json.write('company_id', r.company_id);
            apex_json.write('label',      r.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- My editable drafts and returned documents
        write_my_drafts_array;

        -- Staged attachments for brand new doc (if any in current session)
        if p_document_id is null then
            write_staged_array('NEW');
        else
            write_single_document_object(p_document_id);
        end if;

        -- Navigation URLs
        apex_json.open_object('urls');
        if l_app_id is not null then
            apex_json.write('p1_dashboard',
                apex_page.get_url(p_application => l_app_id, p_page => 1, p_session => l_sess));
            apex_json.write('p113_preview',
                apex_page.get_url(p_application => l_app_id, p_page => 113, p_session => l_sess));
            apex_json.write('p121_detail_tpl',
                apex_page.get_url(
                    p_application => l_app_id,
                    p_page        => 121,
                    p_session     => l_sess,
                    p_items       => 'P121_DOCUMENT_ID',
                    p_values      => '__DOC_ID__'));
            apex_json.write('p130_inbox',
                apex_page.get_url(p_application => l_app_id, p_page => 130, p_session => l_sess));
            apex_json.write('p133_submitted',
                apex_page.get_url(p_application => l_app_id, p_page => 133, p_session => l_sess));
        end if;
        apex_json.close_object;

        apex_json.close_object;
        l_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Public: JSON writers for AJAX callbacks
    -- -------------------------------------------------------------------------
    procedure write_my_drafts_json is
        l_emp_id number := current_emp_required;
    begin
        if l_emp_id is null then
            return;
        end if;
        write_my_drafts_array;
    end write_my_drafts_json;

    procedure write_document_json(p_document_id in number) is
    begin
        write_single_document_object(p_document_id);
    end write_document_json;

    procedure write_staged_attachments_json(p_doc_key in varchar2 default null) is
    begin
        write_staged_array(p_doc_key);
    end write_staged_attachments_json;

    -- -------------------------------------------------------------------------
    -- Public: save_document_json
    -- -------------------------------------------------------------------------
    procedure save_document_json(
        p_payload     in  clob,
        p_document_id out number,
        p_lock_ver    out number
    ) is
        l_emp_id        number := current_emp_required;
        l_obj           json_object_t;
        l_doc_id        number;
        l_type_id       number;
        l_is_purchase   varchar2(1);
        l_subject       varchar2(500);
        l_body          clob;
        l_dept_id       number;
        l_unit_id       number;
        l_comp_id       number;
        l_loc_id        number;
        l_comp_code     varchar2(30);
        l_unit_code     varchar2(30);
        l_loc_code      varchar2(30);
        l_dept_code     varchar2(200);
        l_doc_date      date;
        l_priority      varchar2(10);
        l_conf          varchar2(20);
        l_total_amount  number;
        l_currency      varchar2(3);
        l_lock_in       number;
        l_existing      df_document%rowtype;
        l_pur_obj       json_object_t;
        l_primary_item  number;
        l_pur_type      varchar2(60);
        l_pur_amount    number;
        l_pur_purpose   varchar2(2000);
        l_req_date      date;
        l_lines_arr     json_array_t;
        l_line_obj      json_object_t;
        l_line_id       number;
        l_line_item_id  number;
        l_line_desc     varchar2(1000);
        l_line_qty      number;
        l_line_price    number;
        l_lines_sum     number := 0;
        l_keep_ids      apex_t_number := apex_t_number();
        l_is_super      boolean := (pkg_df_security.is_super_admin(l_emp_id) = 'Y');
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20703, 'Document payload is empty.');
        end if;

        l_obj := json_object_t.parse(p_payload);

        l_doc_id       := json_num(l_obj,  'document_id');
        l_type_id      := json_num(l_obj,  'type_id');
        l_subject      := json_str(l_obj,  'subject');
        l_body         := json_clob(l_obj, 'body_clob');
        l_dept_id      := json_num(l_obj,  'department_id');
        l_unit_id      := json_num(l_obj,  'unit_id');
        l_comp_id      := json_num(l_obj,  'company_id');
        l_loc_id       := json_num(l_obj,  'location_id');
        l_doc_date     := nvl(json_date(l_obj, 'document_date'), trunc(sysdate));
        l_priority     := upper(nvl(json_str(l_obj, 'priority_code'), 'NORMAL'));
        l_conf         := upper(nvl(json_str(l_obj, 'confidentiality_level'), 'NORMAL'));
        l_total_amount := json_num(l_obj,  'total_amount');
        l_currency     := upper(nvl(json_str(l_obj, 'currency_code'), 'BDT'));
        l_lock_in      := json_num(l_obj,  'lock_version');

        if l_type_id is null then
            raise_application_error(-20704, 'Please select a Document Type.');
        end if;
        if l_subject is null then
            raise_application_error(-20705, 'Document Subject is required.');
        end if;
        if length(l_subject) > 500 then
            raise_application_error(-20706, 'Document Subject cannot exceed 500 characters.');
        end if;
        if l_priority not in ('LOW', 'NORMAL', 'HIGH', 'URGENT') then
            raise_application_error(-20707, 'Invalid Priority value.');
        end if;
        if l_conf not in ('NORMAL', 'CONFIDENTIAL', 'RESTRICTED', 'MANAGEMENT_ONLY') then
            raise_application_error(-20708, 'Invalid Confidentiality Level.');
        end if;
        if l_total_amount is not null and l_total_amount < 0 then
            raise_application_error(-20709, 'Amount cannot be negative.');
        end if;

        begin
            select is_purchase_yn
              into l_is_purchase
              from df_document_type
             where type_id = l_type_id
               and active_yn = 'Y';
        exception
            when no_data_found then
                raise_application_error(-20014, 'Selected document type is missing or inactive.');
        end;

        savepoint sp_p120_save;

        -- 1. Create or Update Header
        if l_doc_id is null then
            pkg_df_document.create_document(
                p_type_id               => l_type_id,
                p_subject               => l_subject,
                p_body_clob             => l_body,
                p_creator_emp_id        => l_emp_id,
                p_department_id         => l_dept_id,
                p_unit_id               => l_unit_id,
                p_company_id            => l_comp_id,
                p_location_id           => l_loc_id,
                p_document_date         => l_doc_date,
                p_priority_code         => l_priority,
                p_confidentiality_level => l_conf,
                p_total_amount          => l_total_amount,
                p_currency_code         => l_currency,
                p_document_id           => l_doc_id
            );

            -- Re-key any staged attachments uploaded before first save
            if apex_collection.collection_exists(c_attach_collection) then
                for r in (
                    select seq_id
                      from apex_collections
                     where collection_name = c_attach_collection
                       and c004 = 'NEW'
                ) loop
                    apex_collection.update_member_attribute(
                        p_collection_name => c_attach_collection,
                        p_seq             => r.seq_id,
                        p_attr_number     => 4,
                        p_attr_value      => to_char(l_doc_id)
                    );
                end loop;
            end if;
        else
            begin
                select *
                  into l_existing
                  from df_document
                 where document_id = l_doc_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20012, 'Document not found: ' || l_doc_id);
            end;

            if l_existing.creator_emp_id <> l_emp_id then
                raise_application_error(-20010, 'Only the document creator may edit this document.');
            end if;
            if not (l_existing.current_status = 'DRAFT'
                    or (l_existing.current_status = 'RETURNED' and l_existing.current_route_id is null)) then
                raise_application_error(-20011, 'Only DRAFT or creator-RETURNED documents may be edited.');
            end if;

            -- Cannot change type after initial submission
            if l_existing.current_status = 'RETURNED' and l_existing.type_id <> l_type_id then
                raise_application_error(-20710, 'Document Type cannot be changed after submission.');
            end if;

            pkg_df_document.update_draft(
                p_document_id  => l_doc_id,
                p_emp_id       => l_emp_id,
                p_subject      => l_subject,
                p_body_clob    => l_body,
                p_total_amount => l_total_amount,
                p_lock_version => nvl(l_lock_in, l_existing.lock_version)
            );

            lookup_org_codes(
                p_company_id   => nvl(l_comp_id, l_existing.company_id),
                p_unit_id      => nvl(l_unit_id, l_existing.unit_id),
                p_location_id  => nvl(l_loc_id, l_existing.location_id),
                p_dept_id      => nvl(l_dept_id, l_existing.department_id),
                p_company_code => l_comp_code,
                p_unit_code    => l_unit_code,
                p_loc_code     => l_loc_code,
                p_dept_code    => l_dept_code
            );

            update df_document
               set type_id               = case when current_status = 'DRAFT' then l_type_id else type_id end,
                   department_id         = nvl(l_dept_id, department_id),
                   department_code       = nvl(l_dept_code, department_code),
                   unit_id               = nvl(l_unit_id, unit_id),
                   unit_code             = nvl(l_unit_code, unit_code),
                   company_id            = nvl(l_comp_id, company_id),
                   company_code          = nvl(l_comp_code, company_code),
                   location_id           = nvl(l_loc_id, location_id),
                   location_code         = nvl(l_loc_code, location_code),
                   document_date         = l_doc_date,
                   priority_code         = l_priority,
                   confidentiality_level = l_conf,
                   currency_code         = l_currency
             where document_id = l_doc_id;
        end if;

        -- 2. Save Procurement Header and Line Items when type is purchase-enabled
        if l_is_purchase = 'Y' then
            -- Parse line items first so we can compute total if needed
            if l_obj.has('purchase_items') and l_obj.get('purchase_items').is_array then
                l_lines_arr := treat(l_obj.get('purchase_items') as json_array_t);
                for i in 0 .. l_lines_arr.get_size - 1 loop
                    if l_lines_arr.get(i).is_object then
                        l_line_obj     := treat(l_lines_arr.get(i) as json_object_t);
                        l_line_id      := json_num(l_line_obj, 'purchase_item_id');
                        l_line_item_id := json_num(l_line_obj, 'item_id');
                        l_line_desc    := json_str(l_line_obj, 'description');
                        l_line_qty     := nvl(json_num(l_line_obj, 'qty'), 1);
                        l_line_price   := nvl(json_num(l_line_obj, 'unit_price'), 0);

                        if l_line_item_id is null then
                            continue;
                        end if;
                        if l_line_qty <= 0 or l_line_price < 0 then
                            raise_application_error(-20711,
                                'Purchase line quantity must be > 0 and unit price must be >= 0.');
                        end if;

                        l_lines_sum := l_lines_sum + (l_line_qty * l_line_price);

                        if l_line_id is not null then
                            update df_purchase_item
                               set item_id     = l_line_item_id,
                                   description = l_line_desc,
                                   qty         = l_line_qty,
                                   unit_price  = l_line_price
                             where purchase_item_id = l_line_id
                               and document_id      = l_doc_id;
                            l_keep_ids.extend;
                            l_keep_ids(l_keep_ids.count) := l_line_id;
                        else
                            insert into df_purchase_item(
                                document_id, item_id, description, qty, unit_price)
                            values (
                                l_doc_id, l_line_item_id, l_line_desc, l_line_qty, l_line_price)
                            returning purchase_item_id into l_line_id;
                            l_keep_ids.extend;
                            l_keep_ids(l_keep_ids.count) := l_line_id;
                        end if;
                    end if;
                end loop;

                -- Super Admin may physically remove deleted lines on an unsubmitted DRAFT
                if l_is_super and (l_existing.document_id is null or l_existing.current_status = 'DRAFT') then
                    for r_del in (
                        select purchase_item_id
                          from df_purchase_item
                         where document_id = l_doc_id
                           and purchase_item_id not in (select column_value from table(l_keep_ids))
                    ) loop
                        pkg_df_document.delete_purchase_item(
                            p_purchase_item_id => r_del.purchase_item_id,
                            p_emp_id           => l_emp_id
                        );
                    end loop;
                end if;
            end if;

            if l_obj.has('purchase') and l_obj.get('purchase').is_object then
                l_pur_obj      := treat(l_obj.get('purchase') as json_object_t);
                l_primary_item := json_num(l_pur_obj, 'primary_item_id');
                l_pur_type     := nvl(json_str(l_pur_obj, 'purchase_type'), 'PRE_PROCUREMENT');
                l_pur_amount   := coalesce(json_num(l_pur_obj, 'total_amount'), l_total_amount, l_lines_sum, 0);
                l_pur_purpose  := json_str(l_pur_obj, 'purpose');
                l_req_date     := json_date(l_pur_obj, 'required_date');

                if l_primary_item is not null then
                    pkg_df_document.save_purchase(
                        p_document_id     => l_doc_id,
                        p_emp_id          => l_emp_id,
                        p_primary_item_id => l_primary_item,
                        p_purchase_type   => l_pur_type,
                        p_total_amount    => l_pur_amount,
                        p_currency_code   => l_currency,
                        p_purpose         => l_pur_purpose,
                        p_required_date   => l_req_date
                    );
                end if;
            end if;
        end if;

        select lock_version
          into p_lock_ver
          from df_document
         where document_id = l_doc_id;

        p_document_id := l_doc_id;
    exception
        when others then
            rollback to sp_p120_save;
            raise;
    end save_document_json;

    -- -------------------------------------------------------------------------
    -- Public: submit_or_resubmit_json
    -- -------------------------------------------------------------------------
    procedure submit_or_resubmit_json(
        p_payload        in  clob,
        p_document_id    out number,
        p_document_no    out varchar2,
        p_action_taken   out varchar2,
        p_next_step_name out varchar2,
        p_next_emp_name  out varchar2
    ) is
        l_emp_id     number := current_emp_required;
        l_obj        json_object_t;
        l_doc_id     number;
        l_lock_ver   number;
        l_status     df_document.current_status%type;
        l_version_no df_document.version_no%type;
        l_comments   varchar2(2000);
        l_doc_key    varchar2(40);
        l_app_user   varchar2(255) := coalesce(sys_context('APEX$SESSION', 'APP_USER'), to_char(l_emp_id));
    begin
        savepoint sp_p120_submit;

        l_obj      := json_object_t.parse(p_payload);
        l_comments := json_str(l_obj, 'submit_comment');

        -- 1. Persist latest draft edits first
        save_document_json(
            p_payload     => p_payload,
            p_document_id => l_doc_id,
            p_lock_ver    => l_lock_ver
        );

        select current_status
          into l_status
          from df_document
         where document_id = l_doc_id;

        -- 2. Submit or Resubmit via core workflow engine
        if l_status = 'DRAFT' then
            pkg_df_workflow.submit_document(
                p_document_id => l_doc_id,
                p_emp_id      => l_emp_id,
                p_comments    => l_comments
            );
            p_action_taken := 'SUBMITTED';
        elsif l_status = 'RETURNED' then
            if l_comments is null then
                raise_application_error(-20044, 'Resubmission change reason is required.');
            end if;
            pkg_df_workflow.resubmit_document(
                p_document_id => l_doc_id,
                p_emp_id      => l_emp_id,
                p_comments    => l_comments
            );
            p_action_taken := 'RESUBMITTED';
        else
            raise_application_error(-20031,
                'Document status "' || l_status || '" cannot be submitted.');
        end if;

        -- 3. Flush staged attachments into DF_DOCUMENT_ATTACHMENT for the new version
        select document_no, version_no
          into p_document_no, l_version_no
          from df_document
         where document_id = l_doc_id;

        l_doc_key := to_char(l_doc_id);
        if apex_collection.collection_exists(c_attach_collection) then
            for r in (
                select seq_id,
                       c001 file_name,
                       c002 mime_type,
                       c003 attachment_type,
                       n001 file_size,
                       blob001 file_blob
                  from apex_collections
                 where collection_name = c_attach_collection
                   and c004 in (l_doc_key, 'NEW')
                 order by seq_id
            ) loop
                insert into df_document_attachment(
                    document_id, version_no, file_name, mime_type,
                    file_size, file_blob, attachment_type, uploaded_by)
                values (
                    l_doc_id, l_version_no, r.file_name, r.mime_type,
                    r.file_size, r.file_blob, nvl(r.attachment_type, 'SUPPORTING'), l_app_user);
            end loop;

            -- Clear flushed staged attachments
            clear_staged_attachments(l_doc_key);
            clear_staged_attachments('NEW');
        end if;

        -- 4. Fetch active first-step info for confirmation banner
        begin
            select r.step_name,
                   trim(e.f_name || ' ' || e.l_name) || ' (' || upper(e.emp_id) || ')'
              into p_next_step_name, p_next_emp_name
              from df_document d
              join df_document_route r on r.route_id = d.current_route_id
              join employees e on e.id = d.current_assignee_emp_id
             where d.document_id = l_doc_id;
        exception
            when no_data_found then
                p_next_step_name := null;
                p_next_emp_name  := null;
        end;

        p_document_id := l_doc_id;
    exception
        when others then
            rollback to sp_p120_submit;
            raise;
    end submit_or_resubmit_json;

    -- -------------------------------------------------------------------------
    -- Public: preview_route_json
    -- -------------------------------------------------------------------------
    procedure preview_route_json(p_payload in clob) is
        l_emp_id number := current_emp_required;
        l_obj    json_object_t;
    begin
        l_obj := json_object_t.parse(p_payload);
        l_obj.put('mode', 'SYNTHETIC');
        if not l_obj.has('creator_emp_id') or l_obj.get('creator_emp_id').is_null then
            l_obj.put('creator_emp_id', l_emp_id);
        end if;
        if (not l_obj.has('item_id') or l_obj.get('item_id').is_null)
           and l_obj.has('primary_item_id')
           and not l_obj.get('primary_item_id').is_null then
            l_obj.put('item_id', json_num(l_obj, 'primary_item_id'));
        end if;
        pkg_df_step_preview_api.simulate_route_json(l_obj.to_clob);
    end preview_route_json;

    -- -------------------------------------------------------------------------
    -- Public: Attachment staging in APEX_COLLECTIONS
    -- -------------------------------------------------------------------------
    procedure stage_attachment_json(
        p_payload in  clob,
        p_seq_id  out number
    ) is
        l_emp_id    number := current_emp_required;
        l_obj       json_object_t;
        l_doc_key   varchar2(40);
        l_file_name varchar2(255);
        l_mime_type varchar2(255);
        l_att_type  varchar2(30);
        l_b64_clob  clob;
        l_blob      blob;
        l_size      number;
    begin
        if l_emp_id is null then
            return;
        end if;
        l_obj       := json_object_t.parse(p_payload);
        l_doc_key   := nvl(json_str(l_obj, 'doc_key'), 'NEW');
        l_file_name := json_str(l_obj, 'file_name');
        l_mime_type := nvl(json_str(l_obj, 'mime_type'), 'application/octet-stream');
        l_att_type  := upper(nvl(json_str(l_obj, 'attachment_type'), 'SUPPORTING'));
        l_b64_clob  := json_clob(l_obj, 'base64_content');

        if l_file_name is null then
            raise_application_error(-20720, 'Attachment file name is required.');
        end if;
        if not is_allowed_mime(l_file_name, l_mime_type) then
            raise_application_error(-20721,
                'Unsupported file type for "' || l_file_name ||
                '". Allowed: PDF, PNG, JPG, GIF, WEBP, DOC/DOCX, XLS/XLSX, PPT/PPTX, CSV, TXT, ZIP.');
        end if;
        if l_b64_clob is null or dbms_lob.getlength(l_b64_clob) = 0 then
            raise_application_error(-20722, 'Attachment file content is empty.');
        end if;

        l_blob := apex_web_service.clobbase642blob(l_b64_clob);
        l_size := dbms_lob.getlength(l_blob);

        if l_size > c_max_file_bytes then
            raise_application_error(-20723,
                'File "' || l_file_name || '" exceeds the 10 MB maximum attachment size.');
        end if;

        ensure_attach_collection;
        p_seq_id := apex_collection.add_member(
            p_collection_name => c_attach_collection,
            p_c001            => substr(l_file_name, 1, 255),
            p_c002            => substr(l_mime_type, 1, 255),
            p_c003            => substr(l_att_type, 1, 30),
            p_c004            => l_doc_key,
            p_n001            => l_size,
            p_d001            => sysdate,
            p_blob001         => l_blob
        );
    end stage_attachment_json;

    procedure remove_staged_attachment(p_seq_id in number) is
        l_emp_id number := current_emp_required;
    begin
        if l_emp_id is null or p_seq_id is null then
            return;
        end if;
        if apex_collection.collection_exists(c_attach_collection) then
            apex_collection.delete_member(
                p_collection_name => c_attach_collection,
                p_seq             => p_seq_id
            );
        end if;
    end remove_staged_attachment;

    procedure clear_staged_attachments(p_doc_key in varchar2 default null) is
    begin
        if not apex_collection.collection_exists(c_attach_collection) then
            return;
        end if;
        if p_doc_key is null then
            apex_collection.truncate_collection(c_attach_collection);
        else
            for r in (
                select seq_id
                  from apex_collections
                 where collection_name = c_attach_collection
                   and c004 = p_doc_key
                 order by seq_id desc
            ) loop
                apex_collection.delete_member(
                    p_collection_name => c_attach_collection,
                    p_seq             => r.seq_id
                );
            end loop;
        end if;
    end clear_staged_attachments;

    -- -------------------------------------------------------------------------
    -- Public: Delete / Cancel actions
    -- -------------------------------------------------------------------------
    procedure delete_committed_attachment(p_attachment_id in number) is
    begin
        pkg_df_document.delete_attachment(
            p_attachment_id => p_attachment_id,
            p_emp_id        => current_emp_required
        );
    end delete_committed_attachment;

    procedure delete_draft(p_document_id in number) is
    begin
        pkg_df_document.delete_document(
            p_document_id => p_document_id,
            p_emp_id      => current_emp_required
        );
        clear_staged_attachments(to_char(p_document_id));
    end delete_draft;

    procedure cancel_document(
        p_document_id in number,
        p_reason      in varchar2
    ) is
    begin
        pkg_df_workflow.cancel_document(
            p_document_id => p_document_id,
            p_emp_id      => current_emp_required,
            p_comments    => p_reason
        );
        clear_staged_attachments(to_char(p_document_id));
    end cancel_document;

end pkg_df_document_create_api;
/
