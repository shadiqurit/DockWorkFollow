-- =============================================================================
-- Official Printable Approval Sheet API (Oracle 19c / APEX 21.2 - Page 150)
-- Objects created:
--   1. PKG_DF_PRINT_API  (security-checked versioned document snapshot,
--                         procurement breakdown, attachments index, formal
--                         signature matrix, and chronological action trail)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_150_print_sheet/p150_print_sheet_html.sql.
--   - AJAX callback lives in apex_page_150_print_sheet/p150_print_sheet_ajax.sql.
--   - Styles live in apex_page_150_print_sheet/p150_print_sheet.css.
--   - Client JS lives in apex_page_150_print_sheet/p150_print_sheet_global.js
--     and apex_page_150_print_sheet/p150_print_sheet_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace package pkg_df_print_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Page 150 initial bootstrap JSON
    function get_page_bootstrap_json(
        p_document_id in number,
        p_version_no  in number default null
    ) return clob;

    -- Writes full printable sheet payload for a document (and optional version)
    procedure write_print_sheet_json(
        p_document_id in number,
        p_version_no  in number default null
    );
end pkg_df_print_api;
/

create or replace package body pkg_df_print_api as

    function current_emp_required return number is
        l_emp_id number := pkg_df_security.current_emp_id;
    begin
        if l_emp_id is null then
            raise_application_error(-20080,
                'Your login is not mapped to an active employee. Contact Workflow Administration.');
        end if;
        return l_emp_id;
    end current_emp_required;

    procedure assert_can_view(p_document_id in number, p_emp_id in number) is
    begin
        if p_document_id is null then
            raise_application_error(-20012, 'Document ID is required.');
        end if;
        if pkg_df_security.is_super_admin(p_emp_id) <> 'Y'
           and pkg_df_security.can_view_document(p_document_id, p_emp_id) <> 'Y' then
            raise_application_error(-20081,
                'Access denied: You do not have permission to print Document #' || p_document_id || '.');
        end if;
    end assert_can_view;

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

    procedure write_print_sheet_json(
        p_document_id in number,
        p_version_no  in number default null
    ) is
        l_emp_id     number := current_emp_required;
        l_printer    v_df_employee%rowtype;
        l_doc        df_document%rowtype;
        l_type       df_document_type%rowtype;
        l_creator    v_df_employee%rowtype;
        l_comp_name  varchar2(255);
        l_comp_code  varchar2(60);
        l_comp_addr  varchar2(500);
        l_unit_name  varchar2(255);
        l_loc_name   varchar2(255);
        l_dept_name  varchar2(255);
        l_ver_no     number;
        l_subj       varchar2(500);
        l_body       clob;
        l_amount     number;
        l_ver_reason varchar2(2000);
        l_ver_at     varchar2(60);
        l_pur        df_purchase%rowtype;
        l_has_pur    boolean := false;
        l_prim_item  varchar2(300);
    begin
        assert_can_view(p_document_id, l_emp_id);

        select * into l_printer from v_df_employee where employee_id = l_emp_id;
        select * into l_doc from df_document where document_id = p_document_id;
        select * into l_type from df_document_type where type_id = l_doc.type_id;

        begin
            select * into l_creator from v_df_employee where employee_id = l_doc.creator_emp_id;
        exception when no_data_found then null;
        end;

        if l_doc.company_id is not null then
            begin
                select trim(name), trim(code), trim(address)
                  into l_comp_name, l_comp_code, l_comp_addr
                  from company where id = l_doc.company_id;
            exception when no_data_found then null;
            end;
        end if;
        l_comp_code := nvl(l_comp_code, l_doc.company_code);
        l_comp_name := nvl(l_comp_name, l_comp_code);

        if l_doc.unit_id is not null then
            begin
                select trim(name) into l_unit_name from branch_depo where id = l_doc.unit_id;
            exception when no_data_found then null;
            end;
        end if;
        l_unit_name := nvl(l_unit_name, l_doc.unit_code);

        if l_doc.location_id is not null then
            begin
                select trim(name) into l_loc_name from branch_depo where id = l_doc.location_id;
            exception when no_data_found then null;
            end;
        end if;
        l_loc_name := nvl(l_loc_name, l_doc.location_code);

        if l_doc.department_id is not null then
            begin
                select trim(dept_name) into l_dept_name from departments where id = l_doc.department_id;
            exception when no_data_found then null;
            end;
        end if;
        l_dept_name := nvl(l_dept_name, l_doc.department_code);

        -- Resolve version snapshot (falls back to live DF_DOCUMENT if DRAFT has no snapshot yet)
        l_ver_no := nvl(p_version_no, l_doc.version_no);
        begin
            select subject, body_clob, total_amount, change_reason,
                   to_char(created_at, 'DD-Mon-YYYY HH24:MI')
              into l_subj, l_body, l_amount, l_ver_reason, l_ver_at
              from df_document_version
             where document_id = p_document_id
               and version_no  = l_ver_no;
        exception
            when no_data_found then
                l_subj       := l_doc.subject;
                l_body       := l_doc.body_clob;
                l_amount     := l_doc.total_amount;
                l_ver_reason := 'Working Draft (not yet snapshotted)';
                l_ver_at     := to_char(nvl(l_doc.updated_at, l_doc.created_at), 'DD-Mon-YYYY HH24:MI');
        end;

        begin
            select * into l_pur from df_purchase where document_id = p_document_id;
            l_has_pur := true;
            begin
                select item_name || ' (' || item_code || ')'
                  into l_prim_item
                  from df_item
                 where item_id = l_pur.primary_item_id;
            exception when no_data_found then null;
            end;
        exception when no_data_found then l_has_pur := false;
        end;

        apex_json.open_object('sheet');
        apex_json.write('document_id',           l_doc.document_id);
        apex_json.write('document_no',           nvl(l_doc.document_no, 'DRAFT-' || l_doc.document_id));
        apex_json.write('type_code',             l_type.type_code);
        apex_json.write('type_name',             l_type.type_name);
        apex_json.write('is_purchase_yn',        l_type.is_purchase_yn);
        apex_json.write('current_status',        l_doc.current_status);
        apex_json.write('selected_version_no',   l_ver_no);
        apex_json.write('latest_version_no',     l_doc.version_no);
        apex_json.write('version_reason',        l_ver_reason);
        apex_json.write('version_at',            l_ver_at);
        apex_json.write('subject',               l_subj);
        apex_json.write('body_clob',             l_body);
        apex_json.write('total_amount',          l_amount);
        apex_json.write('currency_code',         nvl(l_doc.currency_code, 'BDT'));
        apex_json.write('document_date',         to_char(l_doc.document_date, 'DD-Mon-YYYY'));
        apex_json.write('document_date_long',    to_char(l_doc.document_date, 'FMDD Month YYYY'));
        apex_json.write('priority_code',         l_doc.priority_code);
        apex_json.write('confidentiality_level', l_doc.confidentiality_level);
        apex_json.write('company_code',          l_comp_code);
        apex_json.write('company_name',          l_comp_name);
        apex_json.write('company_address',       l_comp_addr);
        apex_json.write('unit_name',             l_unit_name);
        apex_json.write('location_name',         l_loc_name);
        apex_json.write('department_name',       l_dept_name);
        apex_json.write('creator_emp_code',      l_creator.employee_code);
        apex_json.write('creator_name',          l_creator.employee_name);
        apex_json.write('creator_designation',   l_creator.designation_name);
        apex_json.write('submitted_at',          to_char(l_doc.submitted_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('approved_at',           to_char(l_doc.approved_at, 'DD-Mon-YYYY HH24:MI'));
        apex_json.write('printed_by',            l_printer.employee_name || ' (' || l_printer.employee_code || ')');
        apex_json.write('printed_at',            to_char(systimestamp, 'DD-Mon-YYYY HH24:MI:SS'));

        -- Available versions
        apex_json.open_array('versions');
        for v in (
            select version_no, change_reason, to_char(created_at, 'DD-Mon-YYYY HH24:MI') created_at
              from df_document_version
             where document_id = p_document_id
             order by version_no desc
        ) loop
            apex_json.open_object;
            apex_json.write('version_no',    v.version_no);
            apex_json.write('change_reason', v.change_reason);
            apex_json.write('created_at',    v.created_at);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Purchase header and lines
        if l_has_pur then
            apex_json.open_object('purchase');
            apex_json.write('primary_item',  l_prim_item);
            apex_json.write('purchase_type', l_pur.purchase_type);
            apex_json.write('total_amount',  l_pur.total_amount);
            apex_json.write('currency_code', l_pur.currency_code);
            apex_json.write('purpose',       l_pur.purpose);
            apex_json.write('required_date', to_char(l_pur.required_date, 'DD-Mon-YYYY'));
            apex_json.close_object;
        end if;

        apex_json.open_array('purchase_items');
        for pi in (
            select it.item_code, it.item_name, pi.description, pi.qty, pi.unit_price, pi.total_amount
              from df_purchase_item pi
              join df_item it on it.item_id = pi.item_id
             where pi.document_id = p_document_id
             order by pi.purchase_item_id
        ) loop
            apex_json.open_object;
            apex_json.write('item_code',    pi.item_code);
            apex_json.write('item_name',    pi.item_name);
            apex_json.write('description',  pi.description);
            apex_json.write('qty',          pi.qty);
            apex_json.write('unit_price',   pi.unit_price);
            apex_json.write('total_amount', pi.total_amount);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Attachments Index
        apex_json.open_array('attachments');
        for att in (
            select version_no, file_name, file_size, attachment_type, uploaded_by,
                   to_char(uploaded_at, 'DD-Mon-YYYY HH24:MI') uploaded_at
              from df_document_attachment
             where document_id = p_document_id
             order by version_no, attachment_id
        ) loop
            apex_json.open_object;
            apex_json.write('version_no',      att.version_no);
            apex_json.write('file_name',       att.file_name);
            apex_json.write('file_size',       att.file_size);
            apex_json.write('attachment_type', att.attachment_type);
            apex_json.write('uploaded_by',     att.uploaded_by);
            apex_json.write('uploaded_at',     att.uploaded_at);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Formal Route Signature Matrix (for selected route_version_no)
        apex_json.open_array('signatures');
        for st in (
            select r.step_no, r.step_name, r.action_required, r.status, r.is_final_yn,
                   e.employee_code, e.employee_name, e.designation_name,
                   ro.role_name,
                   de.employee_name delegated_from_name,
                   to_char(r.completed_at, 'DD-Mon-YYYY HH24:MI') completed_at
              from df_document_route r
              left join v_df_employee e on e.employee_id = r.assigned_emp_id
              left join v_df_employee de on de.employee_id = r.delegated_from_emp_id
              left join df_role ro on ro.role_id = r.assigned_role_id
             where r.document_id = p_document_id
               and r.route_version_no = l_ver_no
             order by r.step_no
        ) loop
            apex_json.open_object;
            apex_json.write('step_no',             st.step_no);
            apex_json.write('step_name',           st.step_name);
            apex_json.write('action_required',     st.action_required);
            apex_json.write('status',              st.status);
            apex_json.write('is_final_yn',         st.is_final_yn);
            apex_json.write('employee_code',       st.employee_code);
            apex_json.write('employee_name',       st.employee_name);
            apex_json.write('designation_name',    st.designation_name);
            apex_json.write('role_name',           st.role_name);
            apex_json.write('delegated_from_name', st.delegated_from_name);
            apex_json.write('completed_at',        st.completed_at);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Official Action Taken Trail (Created once + Approval Flow + Review only; excludes UPDATED/SUBMITTED/distribution noise)
        apex_json.open_array('history');
        for h in (
            select employee_code,
                   employee_name,
                   designation_name,
                   department_name,
                   step_name,
                   comments,
                   action_type,
                   action_date,
                   action_date_12h
              from (
                    select e.employee_code,
                           e.employee_name,
                           e.designation_name,
                           e.department_name,
                           r.step_name,
                           h.comments,
                           upper(trim(h.action_type)) action_type,
                           h.action_at,
                           h.action_id,
                           to_char(h.action_at, 'DD-Mon-YYYY HH24:MI') action_date,
                           to_char(h.action_at, 'DD Mon YYYY HH:MI AM') action_date_12h,
                           row_number() over (
                               partition by case
                                                when upper(trim(h.action_type)) = 'CREATED' then 'CREATED'
                                                else to_char(h.action_id)
                                            end
                               order by h.action_at asc, h.action_id asc
                           ) rn
                      from df_action_history h
                      left join df_document_route r on r.route_id = h.route_id
                      left join v_df_employee e on e.employee_id = h.action_by_emp_id
                     where h.document_id = p_document_id
                       and upper(trim(h.action_type)) in (
                           'CREATED',
                           'FORWARDED',
                           'RECOMMENDED',
                           'APPROVED',
                           'RETURNED',
                           'RESUBMITTED',
                           'REJECTED',
                           'CANCELLED',
                           'REVIEW_REQUESTED',
                           'REVIEWED'
                       )
                   )
             where rn = 1
             order by action_at asc, action_id asc
        ) loop
            apex_json.open_object;
            apex_json.write('employee_code',    h.employee_code);
            apex_json.write('employee_name',    h.employee_name);
            apex_json.write('designation_name', h.designation_name);
            apex_json.write('department_name',  h.department_name);
            apex_json.write('step_name',        h.step_name);
            apex_json.write('remarks',          h.comments);
            apex_json.write('action',           h.action_type);
            apex_json.write('action_date',      h.action_date);
            apex_json.write('action_date_12h',  h.action_date_12h);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
    end write_print_sheet_json;

    function get_page_bootstrap_json(
        p_document_id in number,
        p_version_no  in number default null
    ) return clob is
        l_app_id varchar2(40) := v('APP_ID');
        l_sess   varchar2(60) := v('APP_SESSION');
        l_clob   clob;
    begin
        apex_json.initialize_clob_output(p_preserve => false);
        apex_json.open_object;

        if p_document_id is null then
            apex_json.write('ok', false);
            apex_json.write('error_msg', 'No Document ID was provided for printing.');
        else
            begin
                apex_json.write('ok', true);
                write_print_sheet_json(p_document_id, p_version_no);
                apex_json.open_object('urls');
                if l_app_id is not null then
                    apex_json.write('p121_detail',
                        apex_page.get_url(
                            p_application => l_app_id,
                            p_page        => 121,
                            p_session     => l_sess,
                            p_items       => 'P121_DOCUMENT_ID',
                            p_values      => to_char(p_document_id)));
                    apex_json.write('p133_tracking',
                        apex_page.get_url(p_application => l_app_id, p_page => 133, p_session => l_sess));
                end if;
                apex_json.close_object;
            exception
                when others then
                    apex_json.free_output;
                    apex_json.initialize_clob_output(p_preserve => false);
                    apex_json.open_object;
                    apex_json.write('ok', false);
                    apex_json.write('error_msg', regexp_replace(sqlerrm, '^ORA-[0-9]{5}:\s*', ''));
            end;
        end if;

        apex_json.close_object;
        l_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_page_bootstrap_json;

end pkg_df_print_api;
/
