-- =============================================================================
-- Document Types and Number Formats Master Setup API (Oracle 19c / APEX 21.2 - Page 101)
-- Objects created:
--   1. V_DF_DOCUMENT_TYPE_ADMIN  (document type master view with usage, workflow, format metrics)
--   2. V_DF_NUMBER_FORMAT_ADMIN  (number format and scoped counter view with scope and next-serial info)
--   3. PKG_DF_DOCUMENT_TYPE_API  (pure DB validation, JSON providers, preview, atomic DML)
--
-- Separation of concerns:
--   - This package contains ZERO HTML, CSS, or JavaScript.
--   - UI markup lives in apex_page_101_document_types/p101_document_types_html.sql.
--   - AJAX callbacks live in apex_page_101_document_types/p101_document_types_ajax.sql.
--   - Styles live in apex_page_101_document_types/p101_document_types.css.
--   - Client JS lives in apex_page_101_document_types/p101_document_types_global.js
--     and apex_page_101_document_types/p101_document_types_init.js.
--
-- Compatibility:
--   - Safe for APEX SQL Workshop, SQLcl, and SQL*Plus (zero literal ampersands)
--   - Rerunnable / idempotent (CREATE OR REPLACE only)
-- =============================================================================

create or replace view v_df_document_type_admin as
select dt.type_id,
       dt.type_code,
       dt.type_name,
       dt.description,
       dt.is_purchase_yn,
       dt.allow_review_yn,
       dt.allow_return_yn,
       dt.allow_distribution_yn,
       dt.number_prefix,
       dt.active_yn,
       (select count(*)
          from df_workflow w
         where w.type_id = dt.type_id) workflow_count,
       (select count(*)
          from df_workflow w
         where w.type_id = dt.type_id
           and w.active_yn = 'Y'
           and trunc(sysdate) between w.effective_from and nvl(w.effective_to, date '2999-12-31')) active_workflow_count,
       (select count(*)
          from df_document d
         where d.type_id = dt.type_id) document_count,
       (select count(*)
          from df_number_format nf
         where nf.type_id = dt.type_id) total_format_count,
       (select count(*)
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y') active_format_count,
       (select count(*)
          from df_number_format nf
         where nf.type_id = dt.type_id
           and (nf.company_id is not null or nf.location_id is not null)) scoped_format_count,
       case
           when exists (
               select 1
                 from df_number_format nf
                where nf.type_id = dt.type_id
                  and nf.company_id is null
                  and nf.location_id is null
                  and nf.active_yn = 'Y'
           ) then 'Y'
           else 'N'
       end has_global_template_yn,
       (select nf.format_mask
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y'
         order by case when nf.company_id is null and nf.location_id is null then 0 else 1 end,
                  nf.number_format_id
         fetch first 1 row only) default_format_mask,
       (select nf.reset_type
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y'
         order by case when nf.company_id is null and nf.location_id is null then 0 else 1 end,
                  nf.number_format_id
         fetch first 1 row only) default_reset_type,
       (select nf.sequence_width
          from df_number_format nf
         where nf.type_id = dt.type_id
           and nf.active_yn = 'Y'
         order by case when nf.company_id is null and nf.location_id is null then 0 else 1 end,
                  nf.number_format_id
         fetch first 1 row only) default_seq_width,
       case
           when dt.active_yn = 'N' then 'INACTIVE'
           when not exists (
               select 1
                 from df_number_format nf
                where nf.type_id = dt.type_id
                  and nf.active_yn = 'Y'
           ) then 'MISSING_FORMAT'
           when not exists (
               select 1
                 from df_workflow w
                where w.type_id = dt.type_id
                  and w.active_yn = 'Y'
                  and trunc(sysdate) between w.effective_from and nvl(w.effective_to, date '2999-12-31')
           ) then 'MISSING_WORKFLOW'
           else 'READY'
       end readiness_status,
       case
           when exists (select 1 from df_document d where d.type_id = dt.type_id)
             or exists (select 1 from df_workflow w where w.type_id = dt.type_id)
             or exists (select 1 from df_number_format nf
                         where nf.type_id = dt.type_id
                           and (nvl(nf.last_number, 0) > 0 or nf.last_period is not null))
           then 'N'
           else 'Y'
       end can_delete_yn,
       dt.created_by,
       dt.created_at
  from df_document_type dt;

create or replace view v_df_number_format_admin as
select nf.number_format_id,
       nf.type_id,
       dt.type_code,
       dt.type_name,
       dt.active_yn type_active_yn,
       nf.company_id,
       coalesce(nf.company_code, trim(co.code)) company_code,
       trim(co.name) company_name,
       nf.location_id,
       coalesce(nf.location_code, trim(loc.code)) location_code,
       trim(loc.name) location_name,
       nf.prefix,
       nf.reset_type,
       nf.format_mask,
       nf.sequence_width,
       nf.last_period,
       nf.last_number,
       nf.active_yn,
       (case when nf.company_id is not null then 1 else 0 end +
        case when nf.location_id is not null then 1 else 0 end) scope_specificity,
       case
           when nf.company_id is null and nf.location_id is null then 'GLOBAL_TEMPLATE'
           when nf.company_id is not null and nf.location_id is null then 'COMPANY_TEMPLATE'
           when nf.company_id is null and nf.location_id is not null then 'LOCATION_TEMPLATE'
           else 'SCOPED_COUNTER'
       end scope_kind,
       case
           when nf.company_id is null and nf.location_id is null
           then 'Global Default Template (All Companies / Locations)'
           else ltrim(
               case when nf.company_id is not null
                    then ' / Co:' || coalesce(trim(co.code), nf.company_code, trim(co.name), to_char(nf.company_id)) end ||
               case when nf.location_id is not null
                    then ' / Loc:' || coalesce(trim(loc.name), trim(loc.code), nf.location_code, to_char(nf.location_id)) end,
               ' /')
       end scope_summary,
       case nf.reset_type
           when 'MONTHLY' then to_char(sysdate, 'YYYYMM')
           when 'YEARLY'  then to_char(sysdate, 'YYYY')
           else 'ALL'
       end current_period,
       case
           when nf.last_period is null
             or nf.last_period <> (case nf.reset_type
                                       when 'MONTHLY' then to_char(sysdate, 'YYYYMM')
                                       when 'YEARLY'  then to_char(sysdate, 'YYYY')
                                       else 'ALL'
                                   end)
           then 1
           else nvl(nf.last_number, 0) + 1
       end next_seq_number,
       case
           when nvl(nf.last_number, 0) > 0 or nf.last_period is not null then 'N'
           else 'Y'
       end can_delete_yn
  from df_number_format nf
  join df_document_type dt on dt.type_id = nf.type_id
  left join company co on co.id = nf.company_id
  left join branch_depo loc on loc.id = nf.location_id;

create or replace package pkg_df_document_type_api authid definer as
    -- Streams a CLOB safely in 8 KB chunks via HTP.PRN
    procedure emit_clob(p_clob in clob);

    -- Mirrors PKG_DF_DOCUMENT.GENERATE_DOCUMENT_NO formatting without incrementing serials
    function preview_number(
        p_prefix         in varchar2,
        p_format_mask    in varchar2,
        p_reset_type     in varchar2 default 'MONTHLY',
        p_sequence_width in number   default 5,
        p_company_id     in number   default null,
        p_location_id    in number   default null,
        p_company_code   in varchar2 default null,
        p_location_code  in varchar2 default null,
        p_next_seq       in number   default 1,
        p_as_of_date     in date     default sysdate
    ) return varchar2;

    -- Server-side validations
    procedure validate_document_type(p_type_id in number);
    procedure validate_number_format(p_number_format_id in number);

    -- Page 101 initial bootstrap JSON (KPIs, doc types, number formats, org LOVs, URLs)
    function get_page_bootstrap_json return clob;

    -- JSON writer for APEX Ajax Callbacks
    procedure write_dashboard_data_json;

    -- Transactional Document Type operations
    procedure save_document_type_json(
        p_payload in  clob,
        p_type_id out number
    );

    procedure toggle_document_type_active(
        p_type_id   in number,
        p_target_yn in varchar2
    );

    procedure delete_document_type(
        p_type_id in number,
        p_emp_id  in number default null
    );

    -- Transactional Number Format operations
    procedure save_number_format_json(
        p_payload          in  clob,
        p_number_format_id out number
    );

    procedure toggle_number_format_active(
        p_number_format_id in number,
        p_target_yn        in varchar2
    );

    procedure delete_number_format(
        p_number_format_id in number,
        p_emp_id           in number default null
    );

    -- One-click creation of missing Global Default Template for a document type
    procedure provision_default_format(
        p_type_id          in  number,
        p_number_format_id out number
    );
end pkg_df_document_type_api;
/

create or replace package body pkg_df_document_type_api as

    -- -------------------------------------------------------------------------
    -- Internal JSON parsing helpers (Oracle 19c JSON_OBJECT_T)
    -- -------------------------------------------------------------------------
    function json_str(p_obj in json_object_t, p_key in varchar2) return varchar2 is
        l_elem json_element_t;
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_string then
            return trim(p_obj.get_string(p_key));
        end if;
        return trim(l_elem.to_string);
    end json_str;

    function json_num(
        p_obj        in json_object_t,
        p_key        in varchar2,
        p_field_name in varchar2
    ) return number is
        l_elem json_element_t;
        l_raw  varchar2(200);
    begin
        if not p_obj.has(p_key) then
            return null;
        end if;
        l_elem := p_obj.get(p_key);
        if l_elem is null or l_elem.is_null then
            return null;
        end if;
        if l_elem.is_number then
            return p_obj.get_number(p_key);
        end if;
        l_raw := trim(replace(p_obj.get_string(p_key), ',', ''));
        if l_raw is null then
            return null;
        end if;
        return to_number(l_raw, '999999999999999999999999D9999999999', 'NLS_NUMERIC_CHARACTERS=''.,''');
    exception
        when value_error then
            begin
                return to_number(l_raw);
            exception
                when value_error then
                    raise_application_error(-20501, p_field_name || ' must be a valid number.');
            end;
    end json_num;

    -- -------------------------------------------------------------------------
    -- Safe CLOB streaming helper
    -- -------------------------------------------------------------------------
    procedure emit_clob(p_clob in clob) is
        l_len    pls_integer := nvl(dbms_lob.getlength(p_clob), 0);
        l_offset pls_integer := 1;
        l_chunk  pls_integer := 8000;
    begin
        while l_offset <= l_len loop
            sys.htp.prn(dbms_lob.substr(p_clob, l_chunk, l_offset));
            l_offset := l_offset + l_chunk;
        end loop;
    end emit_clob;

    -- -------------------------------------------------------------------------
    -- Document Number Formatter (mirrors PKG_DF_DOCUMENT.GENERATE_DOCUMENT_NO)
    -- -------------------------------------------------------------------------
    function preview_number(
        p_prefix         in varchar2,
        p_format_mask    in varchar2,
        p_reset_type     in varchar2 default 'MONTHLY',
        p_sequence_width in number   default 5,
        p_company_id     in number   default null,
        p_location_id    in number   default null,
        p_company_code   in varchar2 default null,
        p_location_code  in varchar2 default null,
        p_next_seq       in number   default 1,
        p_as_of_date     in date     default sysdate
    ) return varchar2 is
        l_mask       varchar2(200) := nvl(trim(p_format_mask), '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}');
        l_prefix     varchar2(40)  := upper(nvl(trim(p_prefix), 'DOC'));
        l_width      number        := least(greatest(trunc(nvl(p_sequence_width, 5)), 1), 12);
        l_seq        number        := greatest(trunc(nvl(p_next_seq, 1)), 1);
        l_dt         date          := nvl(p_as_of_date, sysdate);
        l_comp_token varchar2(40);
        l_loc_token  varchar2(40);
        l_result     varchar2(200);
    begin
        l_comp_token := coalesce(
            upper(trim(p_company_code)),
            case when p_company_id is not null then 'C' || to_char(p_company_id) end
        );
        l_loc_token := coalesce(
            upper(trim(p_location_code)),
            case when p_location_id is not null then 'L' || to_char(p_location_id) end
        );

        l_result := replace(l_mask, '{PREFIX}', l_prefix);
        l_result := replace(l_result, '{COMP}', nvl(l_comp_token, ''));
        l_result := replace(l_result, '{LOC}', nvl(l_loc_token, ''));
        l_result := replace(l_result, '{YYYYMM}', to_char(l_dt, 'YYYYMM'));
        l_result := replace(l_result, '{YYYY}', to_char(l_dt, 'YYYY'));
        l_result := replace(l_result, '{SEQ}', lpad(l_seq, l_width, '0'));
        l_result := regexp_replace(l_result, '-{2,}', '-');
        l_result := trim(both '-' from l_result);
        return l_result;
    end preview_number;

    -- -------------------------------------------------------------------------
    -- Server-side Document Type Validation
    -- -------------------------------------------------------------------------
    procedure validate_document_type(p_type_id in number) is
        l_dt  df_document_type%rowtype;
        l_dup number;
    begin
        select *
          into l_dt
          from df_document_type
         where type_id = p_type_id;

        if trim(l_dt.type_code) is null then
            raise_application_error(-20510, 'Document Type Code is required.');
        end if;

        if not regexp_like(l_dt.type_code, '^[A-Z0-9][A-Z0-9_-]{1,19}$') then
            raise_application_error(-20511,
                'Type Code must be 2-20 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if trim(l_dt.type_name) is null then
            raise_application_error(-20512, 'Document Type Name is required.');
        end if;

        if trim(l_dt.number_prefix) is null then
            raise_application_error(-20513, 'Default Number Prefix is required.');
        end if;

        if not regexp_like(l_dt.number_prefix, '^[A-Z0-9][A-Z0-9_-]{0,19}$') then
            raise_application_error(-20514,
                'Number Prefix must be 1-20 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if l_dt.is_purchase_yn not in ('Y', 'N')
           or l_dt.allow_review_yn not in ('Y', 'N')
           or l_dt.allow_return_yn not in ('Y', 'N')
           or l_dt.allow_distribution_yn not in ('Y', 'N')
           or l_dt.active_yn not in ('Y', 'N') then
            raise_application_error(-20515, 'All Document Type feature flags must be Y or N.');
        end if;

        select count(*)
          into l_dup
          from df_document_type x
         where x.type_id <> l_dt.type_id
           and upper(x.type_code) = upper(l_dt.type_code);

        if l_dup > 0 then
            raise_application_error(-20518,
                'Another document type already uses Type Code "' || l_dt.type_code || '".');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
    end validate_document_type;

    -- -------------------------------------------------------------------------
    -- Server-side Number Format Validation
    -- -------------------------------------------------------------------------
    procedure validate_number_format(p_number_format_id in number) is
        l_nf       df_number_format%rowtype;
        l_type_cnt number;
        l_dup_cnt  number;
    begin
        select *
          into l_nf
          from df_number_format
         where number_format_id = p_number_format_id;

        if l_nf.type_id is null then
            raise_application_error(-20520, 'Document Type is required for a number format.');
        end if;

        select count(*)
          into l_type_cnt
          from df_document_type
         where type_id = l_nf.type_id;

        if l_type_cnt = 0 then
            raise_application_error(-20521, 'Selected Document Type does not exist.');
        end if;

        if trim(l_nf.prefix) is null then
            raise_application_error(-20522, 'Number Prefix is required.');
        end if;

        if not regexp_like(l_nf.prefix, '^[A-Z0-9][A-Z0-9_-]{0,19}$') then
            raise_application_error(-20523,
                'Prefix must be 1-20 characters using uppercase letters, digits, underscore (_), or hyphen (-).');
        end if;

        if l_nf.reset_type not in ('MONTHLY', 'YEARLY', 'NEVER') then
            raise_application_error(-20524, 'Reset Cycle must be MONTHLY, YEARLY, or NEVER.');
        end if;

        if trim(l_nf.format_mask) is null or length(trim(l_nf.format_mask)) > 100 then
            raise_application_error(-20525, 'Format Mask is required and must be 100 characters or fewer.');
        end if;

        if instr(l_nf.format_mask, '{SEQ}') = 0 then
            raise_application_error(-20526,
                'Format Mask must include the {SEQ} token so every submitted document gets a unique serial number.');
        end if;

        if (l_nf.company_id is not null or l_nf.location_id is not null)
           and instr(l_nf.format_mask, '{COMP}') = 0
           and instr(l_nf.format_mask, '{LOC}') = 0 then
            raise_application_error(-20527,
                'Scoped Company or Location formats must include {COMP} or {LOC} in the Format Mask to prevent document number collisions.');
        end if;

        if l_nf.sequence_width is null
           or l_nf.sequence_width < 1
           or l_nf.sequence_width > 12
           or l_nf.sequence_width <> trunc(l_nf.sequence_width) then
            raise_application_error(-20528, 'Sequence Width must be a whole number between 1 and 12.');
        end if;

        if l_nf.active_yn not in ('Y', 'N') then
            raise_application_error(-20529, 'Active flag must be Y or N.');
        end if;

        -- Guard against duplicate scope (matches DF_NUMBER_FORMAT_U_SCOPE)
        select count(*)
          into l_dup_cnt
          from df_number_format x
         where x.number_format_id <> l_nf.number_format_id
           and x.type_id = l_nf.type_id
           and nvl(x.company_id, -1) = nvl(l_nf.company_id, -1)
           and nvl(x.location_id, -1) = nvl(l_nf.location_id, -1);

        if l_dup_cnt > 0 then
            raise_application_error(-20530,
                'A number format already exists for this Document Type, Company, and Location scope. Edit the existing format instead.');
        end if;
    exception
        when no_data_found then
            raise_application_error(-20531, 'Number Format not found: ' || p_number_format_id);
    end validate_number_format;

    -- -------------------------------------------------------------------------
    -- Internal JSON writer for KPIs, Document Types, and Number Formats
    -- -------------------------------------------------------------------------
    procedure write_dashboard_data_json is
        l_total_types      number := 0;
        l_active_types     number := 0;
        l_purchase_types   number := 0;
        l_missing_setup    number := 0;
        l_total_documents  number := 0;
        l_total_formats    number := 0;
        l_active_formats   number := 0;
        l_scoped_counters  number := 0;
        l_sample_no        varchar2(200);
    begin
        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when active_yn = 'Y' and is_purchase_yn = 'Y' then 1 end),
               count(case when active_yn = 'Y' and readiness_status <> 'READY' then 1 end),
               nvl(sum(document_count), 0)
          into l_total_types, l_active_types, l_purchase_types, l_missing_setup, l_total_documents
          from v_df_document_type_admin;

        select count(*),
               count(case when active_yn = 'Y' then 1 end),
               count(case when company_id is not null or location_id is not null then 1 end)
          into l_total_formats, l_active_formats, l_scoped_counters
          from v_df_number_format_admin;

        apex_json.write('is_super_admin', pkg_df_security.is_super_admin = 'Y');

        apex_json.open_object('kpis');
        apex_json.write('total_types',     l_total_types);
        apex_json.write('active_types',    l_active_types);
        apex_json.write('purchase_types',  l_purchase_types);
        apex_json.write('missing_setup',   l_missing_setup);
        apex_json.write('total_documents', l_total_documents);
        apex_json.write('total_formats',   l_total_formats);
        apex_json.write('active_formats',  l_active_formats);
        apex_json.write('scoped_counters', l_scoped_counters);
        apex_json.close_object;

        -- Document Types list
        apex_json.open_array('doc_types');
        for dt in (
            select *
              from v_df_document_type_admin
             order by case when active_yn = 'Y' then 0 else 1 end,
                      case when is_purchase_yn = 'Y' then 0 else 1 end,
                      upper(type_name),
                      type_id
        ) loop
            l_sample_no := preview_number(
                p_prefix         => dt.number_prefix,
                p_format_mask    => nvl(dt.default_format_mask, '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}'),
                p_reset_type     => nvl(dt.default_reset_type, 'MONTHLY'),
                p_sequence_width => nvl(dt.default_seq_width, 5),
                p_company_code   => 'COMP',
                p_location_code  => 'LOC',
                p_next_seq       => 1
            );

            apex_json.open_object;
            apex_json.write('type_id',                dt.type_id);
            apex_json.write('type_code',              dt.type_code);
            apex_json.write('type_name',              dt.type_name);
            apex_json.write('description',            dt.description);
            apex_json.write('is_purchase_yn',         dt.is_purchase_yn);
            apex_json.write('allow_review_yn',        dt.allow_review_yn);
            apex_json.write('allow_return_yn',        dt.allow_return_yn);
            apex_json.write('allow_distribution_yn',  dt.allow_distribution_yn);
            apex_json.write('number_prefix',          dt.number_prefix);
            apex_json.write('active_yn',              dt.active_yn);
            apex_json.write('workflow_count',         dt.workflow_count);
            apex_json.write('active_workflow_count',  dt.active_workflow_count);
            apex_json.write('document_count',         dt.document_count);
            apex_json.write('total_format_count',     dt.total_format_count);
            apex_json.write('active_format_count',    dt.active_format_count);
            apex_json.write('scoped_format_count',    dt.scoped_format_count);
            apex_json.write('has_global_template_yn', dt.has_global_template_yn);
            apex_json.write('default_format_mask',    dt.default_format_mask);
            apex_json.write('default_reset_type',     dt.default_reset_type);
            apex_json.write('default_seq_width',      dt.default_seq_width);
            apex_json.write('sample_number',          l_sample_no);
            apex_json.write('readiness_status',       dt.readiness_status);
            apex_json.write('can_delete_yn',          dt.can_delete_yn);
            apex_json.write('created_by',             dt.created_by);
            apex_json.write('created_at',             to_char(dt.created_at, 'DD-Mon-YYYY HH24:MI'));
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        -- Number Formats list (Global Default Templates first, then Company/Location counters)
        apex_json.open_array('number_formats');
        for nf in (
            select *
              from v_df_number_format_admin
             order by type_id,
                      scope_specificity asc,
                      case when active_yn = 'Y' then 0 else 1 end,
                      upper(nvl(company_code, ' ')),
                      upper(nvl(location_code, ' ')),
                      number_format_id
        ) loop
            l_sample_no := preview_number(
                p_prefix         => nf.prefix,
                p_format_mask    => nf.format_mask,
                p_reset_type     => nf.reset_type,
                p_sequence_width => nf.sequence_width,
                p_company_id     => nf.company_id,
                p_location_id    => nf.location_id,
                p_company_code   => nvl(nf.company_code, case when nf.company_id is null then 'COMP' end),
                p_location_code  => nvl(nf.location_code, case when nf.location_id is null then 'LOC' end),
                p_next_seq       => nf.next_seq_number
            );

            apex_json.open_object;
            apex_json.write('number_format_id',  nf.number_format_id);
            apex_json.write('type_id',           nf.type_id);
            apex_json.write('type_code',         nf.type_code);
            apex_json.write('type_name',         nf.type_name);
            apex_json.write('type_active_yn',    nf.type_active_yn);
            apex_json.write('company_id',        nf.company_id);
            apex_json.write('company_code',      nf.company_code);
            apex_json.write('company_name',      nf.company_name);
            apex_json.write('location_id',       nf.location_id);
            apex_json.write('location_code',     nf.location_code);
            apex_json.write('location_name',     nf.location_name);
            apex_json.write('prefix',            nf.prefix);
            apex_json.write('reset_type',        nf.reset_type);
            apex_json.write('format_mask',       nf.format_mask);
            apex_json.write('sequence_width',    nf.sequence_width);
            apex_json.write('last_period',       nf.last_period);
            apex_json.write('last_number',       nf.last_number);
            apex_json.write('active_yn',         nf.active_yn);
            apex_json.write('scope_specificity', nf.scope_specificity);
            apex_json.write('scope_kind',        nf.scope_kind);
            apex_json.write('scope_summary',     nf.scope_summary);
            apex_json.write('current_period',    nf.current_period);
            apex_json.write('next_seq_number',   nf.next_seq_number);
            apex_json.write('sample_next_no',    l_sample_no);
            apex_json.write('can_delete_yn',     nf.can_delete_yn);
            apex_json.close_object;
        end loop;
        apex_json.close_array;
    end write_dashboard_data_json;

    -- -------------------------------------------------------------------------
    -- Page 101 Bootstrap JSON Provider (HRMS COMPANY + BRANCH_DEPO LOVs)
    -- -------------------------------------------------------------------------
    function get_page_bootstrap_json return clob is
        l_json_clob clob;
    begin
        apex_json.initialize_clob_output;
        apex_json.open_object;
        apex_json.write('today',       to_char(trunc(sysdate), 'YYYY-MM-DD'));
        apex_json.write('page103_url', apex_page.get_url(p_page => 103));
        apex_json.write('page106_url', apex_page.get_url(p_page => 106));
        apex_json.write('page109_url', apex_page.get_url(p_page => 109));
        apex_json.write('page113_url', apex_page.get_url(p_page => 113));

        write_dashboard_data_json;

        -- Organization LOVs sourced directly from HR master tables
        apex_json.open_array('companies');
        for c in (
            select company_id, company_code, company_name, display_label
              from v_df_company
             order by display_label, company_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    c.company_id);
            apex_json.write('code',  nvl(c.company_code, upper(substr(c.company_name, 1, 10))));
            apex_json.write('label', c.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.open_array('locations');
        for l in (
            select branch_depo_id, branch_code, branch_name, is_depo, display_label
              from v_df_branch_depo
             order by is_depo, display_label, branch_depo_id
        ) loop
            apex_json.open_object;
            apex_json.write('id',    l.branch_depo_id);
            apex_json.write('code',  nvl(l.branch_code, upper(substr(l.branch_name, 1, 10))));
            apex_json.write('label', l.display_label);
            apex_json.close_object;
        end loop;
        apex_json.close_array;

        apex_json.close_object;
        l_json_clob := apex_json.get_clob_output;
        apex_json.free_output;
        return l_json_clob;
    exception
        when others then
            apex_json.free_output;
            raise;
    end get_page_bootstrap_json;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Document Type (+ optional auto-provisioned default format)
    -- -------------------------------------------------------------------------
    procedure save_document_type_json(
        p_payload in  clob,
        p_type_id out number
    ) is
        l_obj            json_object_t;
        l_type_id        number;
        l_type_code      varchar2(20);
        l_type_name      varchar2(120);
        l_description    varchar2(1000);
        l_is_purchase    varchar2(1);
        l_allow_review   varchar2(1);
        l_allow_return   varchar2(1);
        l_allow_dist     varchar2(1);
        l_number_prefix  varchar2(20);
        l_active_yn      varchar2(1);
        l_auto_fmt       varchar2(1);
        l_sync_prefix    varchar2(1);
        l_fmt_mask       varchar2(100);
        l_fmt_reset      varchar2(10);
        l_fmt_width      number;
        l_existing_code  df_document_type.type_code%type;
        l_existing_pur   df_document_type.is_purchase_yn%type;
        l_doc_count      number := 0;
        l_global_fmt_id  number;
        l_global_last_no number;
        l_new_fmt_id     number;
        l_actor          varchar2(255) := coalesce(
            sys_context('APEX$SESSION', 'APP_USER'),
            sys_context('USERENV', 'SESSION_USER')
        );
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20503, 'Empty document type payload.');
        end if;

        l_obj := json_object_t.parse(p_payload);

        l_type_id       := json_num(l_obj, 'type_id', 'Type ID');
        l_type_code     := upper(json_str(l_obj, 'type_code'));
        l_type_name     := json_str(l_obj, 'type_name');
        l_description   := substr(json_str(l_obj, 'description'), 1, 1000);
        l_is_purchase   := nvl(upper(json_str(l_obj, 'is_purchase_yn')), 'N');
        l_allow_review  := nvl(upper(json_str(l_obj, 'allow_review_yn')), 'Y');
        l_allow_return  := nvl(upper(json_str(l_obj, 'allow_return_yn')), 'Y');
        l_allow_dist    := nvl(upper(json_str(l_obj, 'allow_distribution_yn')), 'Y');
        l_number_prefix := upper(nvl(json_str(l_obj, 'number_prefix'), l_type_code));
        l_active_yn     := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');
        l_auto_fmt      := nvl(upper(json_str(l_obj, 'auto_create_format')), 'Y');
        l_sync_prefix   := nvl(upper(json_str(l_obj, 'sync_global_prefix')), 'N');
        l_fmt_mask      := nvl(json_str(l_obj, 'default_format_mask'), '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}');
        l_fmt_reset     := nvl(upper(json_str(l_obj, 'default_reset_type')), 'MONTHLY');
        l_fmt_width     := nvl(json_num(l_obj, 'default_seq_width', 'Sequence Width'), 5);

        savepoint sp_df_save_doc_type;

        if l_type_id is null then
            insert into df_document_type (
                type_code,
                type_name,
                description,
                is_purchase_yn,
                allow_review_yn,
                allow_return_yn,
                allow_distribution_yn,
                number_prefix,
                active_yn,
                created_by
            ) values (
                l_type_code,
                l_type_name,
                l_description,
                l_is_purchase,
                l_allow_review,
                l_allow_return,
                l_allow_dist,
                l_number_prefix,
                l_active_yn,
                l_actor
            ) returning type_id into l_type_id;

            validate_document_type(l_type_id);

            -- Auto-provision default global DF_NUMBER_FORMAT template so submissions work immediately
            if l_auto_fmt = 'Y' then
                insert into df_number_format (
                    type_id,
                    company_id,
                    company_code,
                    location_id,
                    location_code,
                    prefix,
                    reset_type,
                    format_mask,
                    sequence_width,
                    last_period,
                    last_number,
                    active_yn
                ) values (
                    l_type_id,
                    null,
                    null,
                    null,
                    null,
                    l_number_prefix,
                    l_fmt_reset,
                    l_fmt_mask,
                    l_fmt_width,
                    null,
                    0,
                    'Y'
                ) returning number_format_id into l_new_fmt_id;

                validate_number_format(l_new_fmt_id);
            end if;
        else
            begin
                select type_code, is_purchase_yn
                  into l_existing_code, l_existing_pur
                  from df_document_type
                 where type_id = l_type_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20519, 'Document Type not found: ' || l_type_id);
            end;

            -- Protect TYPE_CODE and IS_PURCHASE_YN once documents reference this type
            select count(*)
              into l_doc_count
              from df_document
             where type_id = l_type_id;

            if l_doc_count > 0 then
                if upper(nvl(l_type_code, '~')) <> upper(l_existing_code) then
                    raise_application_error(-20516,
                        'Type Code "' || l_existing_code || '" is locked because ' ||
                        l_doc_count || ' document(s) already exist for this type.');
                end if;
                if upper(nvl(l_is_purchase, '~')) <> upper(l_existing_pur) then
                    raise_application_error(-20517,
                        'Procurement Mode cannot be changed once ' ||
                        l_doc_count || ' document(s) already exist for this type.');
                end if;
            end if;

            update df_document_type
               set type_code             = l_type_code,
                   type_name             = l_type_name,
                   description           = l_description,
                   is_purchase_yn        = l_is_purchase,
                   allow_review_yn       = l_allow_review,
                   allow_return_yn       = l_allow_return,
                   allow_distribution_yn = l_allow_dist,
                   number_prefix         = l_number_prefix,
                   active_yn             = l_active_yn
             where type_id = l_type_id;

            validate_document_type(l_type_id);

            -- Optionally sync unused global template prefix if requested
            if l_sync_prefix = 'Y' then
                begin
                    select number_format_id, nvl(last_number, 0)
                      into l_global_fmt_id, l_global_last_no
                      from df_number_format
                     where type_id = l_type_id
                       and company_id is null
                       and location_id is null
                       for update;

                    if l_global_last_no = 0 then
                        update df_number_format
                           set prefix = l_number_prefix
                         where number_format_id = l_global_fmt_id;
                        validate_number_format(l_global_fmt_id);
                    end if;
                exception
                    when no_data_found then
                        null;
                end;
            end if;
        end if;

        p_type_id := l_type_id;
    exception
        when others then
            rollback to sp_df_save_doc_type;
            raise;
    end save_document_type_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Document Type
    -- -------------------------------------------------------------------------
    procedure toggle_document_type_active(
        p_type_id   in number,
        p_target_yn in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20515, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_doc_type;

        update df_document_type
           set active_yn = l_target
         where type_id = p_type_id;

        if sql%rowcount = 0 then
            raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
        end if;

        validate_document_type(p_type_id);
    exception
        when others then
            rollback to sp_df_toggle_doc_type;
            raise;
    end toggle_document_type_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Document Type (Only When No Docs/Workflows/Issued Serials)
    -- -------------------------------------------------------------------------
    procedure delete_document_type(
        p_type_id in number,
        p_emp_id  in number default null
    ) is
        l_code        df_document_type.type_code%type;
        l_doc_cnt     number;
        l_wf_cnt      number;
        l_used_nf_cnt number;
        l_started     boolean := false;
    begin
        savepoint sp_df_del_doc_type;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete document types');
        l_started := true;

        begin
            select type_code
              into l_code
              from df_document_type
             where type_id = p_type_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
        end;

        select count(*) into l_doc_cnt from df_document where type_id = p_type_id;
        if l_doc_cnt > 0 then
            raise_application_error(-20535,
                'Cannot delete Document Type "' || l_code || '" because ' || l_doc_cnt ||
                ' document transaction(s) exist. Deactivate it instead.');
        end if;

        select count(*) into l_wf_cnt from df_workflow where type_id = p_type_id;
        if l_wf_cnt > 0 then
            raise_application_error(-20536,
                'Cannot delete Document Type "' || l_code || '" because ' || l_wf_cnt ||
                ' workflow(s) reference it. Delete unused workflows first.');
        end if;

        select count(*)
          into l_used_nf_cnt
          from df_number_format
         where type_id = p_type_id
           and (nvl(last_number, 0) > 0 or last_period is not null);
        if l_used_nf_cnt > 0 then
            raise_application_error(-20537,
                'Cannot delete Document Type "' || l_code || '" because document serial numbers have already been issued.');
        end if;

        delete from df_number_format
         where type_id = p_type_id
           and nvl(last_number, 0) = 0
           and last_period is null;

        delete from df_document_type where type_id = p_type_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_doc_type;
            raise;
    end delete_document_type;

    -- -------------------------------------------------------------------------
    -- Transactional Save: Number Format (Global Template or Scoped Override)
    -- -------------------------------------------------------------------------
    procedure save_number_format_json(
        p_payload          in  clob,
        p_number_format_id out number
    ) is
        l_obj            json_object_t;
        l_fmt_id         number;
        l_type_id        number;
        l_company_id     number;
        l_company_code   varchar2(30);
        l_location_id    number;
        l_location_code  varchar2(30);
        l_prefix         varchar2(20);
        l_reset_type     varchar2(10);
        l_format_mask    varchar2(100);
        l_seq_width      number;
        l_active_yn      varchar2(1);
        l_existing       df_number_format%rowtype;
    begin
        if p_payload is null or dbms_lob.getlength(p_payload) = 0 then
            raise_application_error(-20504, 'Empty number format payload.');
        end if;

        l_obj := json_object_t.parse(p_payload);

        l_fmt_id        := json_num(l_obj, 'number_format_id', 'Number Format ID');
        l_type_id       := json_num(l_obj, 'type_id', 'Document Type');
        l_company_id    := json_num(l_obj, 'company_id', 'Company');
        l_company_code  := upper(substr(json_str(l_obj, 'company_code'), 1, 30));
        l_location_id   := json_num(l_obj, 'location_id', 'Location');
        l_location_code := upper(substr(json_str(l_obj, 'location_code'), 1, 30));
        l_prefix        := upper(substr(json_str(l_obj, 'prefix'), 1, 20));
        l_reset_type    := nvl(upper(json_str(l_obj, 'reset_type')), 'MONTHLY');
        l_format_mask   := trim(json_str(l_obj, 'format_mask'));
        l_seq_width     := nvl(json_num(l_obj, 'sequence_width', 'Sequence Width'), 5);
        l_active_yn     := nvl(upper(json_str(l_obj, 'active_yn')), 'Y');

        -- Resolve canonical HR codes when organization IDs are provided
        if l_company_id is null then
            l_company_code := null;
        elsif l_company_code is null then
            begin
                select upper(substr(nvl(trim(code), trim(name)), 1, 30))
                  into l_company_code
                  from company
                 where id = l_company_id;
            exception
                when no_data_found then null;
            end;
        end if;

        if l_location_id is null then
            l_location_code := null;
        elsif l_location_code is null then
            begin
                select upper(substr(nvl(trim(code), trim(name)), 1, 30))
                  into l_location_code
                  from branch_depo
                 where id = l_location_id;
            exception
                when no_data_found then null;
            end;
        end if;

        savepoint sp_df_save_num_fmt;

        if l_fmt_id is null then
            insert into df_number_format (
                type_id,
                company_id,
                company_code,
                location_id,
                location_code,
                prefix,
                reset_type,
                format_mask,
                sequence_width,
                last_period,
                last_number,
                active_yn
            ) values (
                l_type_id,
                l_company_id,
                l_company_code,
                l_location_id,
                l_location_code,
                l_prefix,
                l_reset_type,
                l_format_mask,
                l_seq_width,
                null,
                0,
                l_active_yn
            ) returning number_format_id into l_fmt_id;
        else
            begin
                select *
                  into l_existing
                  from df_number_format
                 where number_format_id = l_fmt_id
                   for update;
            exception
                when no_data_found then
                    raise_application_error(-20531, 'Number Format not found: ' || l_fmt_id);
            end;

            -- Protect scope reassignment once serial numbers have already been issued
            if nvl(l_existing.last_number, 0) > 0 then
                if l_existing.type_id <> nvl(l_type_id, -1)
                   or nvl(l_existing.company_id, -1) <> nvl(l_company_id, -1)
                   or nvl(l_existing.location_id, -1) <> nvl(l_location_id, -1) then
                    raise_application_error(-20532,
                        'Scope (Document Type, Company, Location) cannot be changed after ' ||
                        l_existing.last_number || ' serial number(s) have been issued. Create a new scoped format instead.');
                end if;
            end if;

            update df_number_format
               set type_id        = l_type_id,
                   company_id     = l_company_id,
                   company_code   = l_company_code,
                   location_id    = l_location_id,
                   location_code  = l_location_code,
                   prefix         = l_prefix,
                   reset_type     = l_reset_type,
                   format_mask    = l_format_mask,
                   sequence_width = l_seq_width,
                   active_yn      = l_active_yn
             where number_format_id = l_fmt_id;
        end if;

        validate_number_format(l_fmt_id);
        p_number_format_id := l_fmt_id;
    exception
        when dup_val_on_index then
            rollback to sp_df_save_num_fmt;
            raise_application_error(-20530,
                'A number format already exists for this Document Type, Company, and Location scope.');
        when others then
            rollback to sp_df_save_num_fmt;
            raise;
    end save_number_format_json;

    -- -------------------------------------------------------------------------
    -- Activate / Deactivate Number Format
    -- -------------------------------------------------------------------------
    procedure toggle_number_format_active(
        p_number_format_id in number,
        p_target_yn        in varchar2
    ) is
        l_target varchar2(1) := upper(trim(p_target_yn));
    begin
        if l_target not in ('Y', 'N') then
            raise_application_error(-20529, 'Target Active flag must be Y or N.');
        end if;

        savepoint sp_df_toggle_num_fmt;

        update df_number_format
           set active_yn = l_target
         where number_format_id = p_number_format_id;

        if sql%rowcount = 0 then
            raise_application_error(-20531, 'Number Format not found: ' || p_number_format_id);
        end if;

        validate_number_format(p_number_format_id);
    exception
        when others then
            rollback to sp_df_toggle_num_fmt;
            raise;
    end toggle_number_format_active;

    -- -------------------------------------------------------------------------
    -- Super Admin Delete Number Format (Only When Zero Serials Have Been Issued)
    -- -------------------------------------------------------------------------
    procedure delete_number_format(
        p_number_format_id in number,
        p_emp_id           in number default null
    ) is
        l_nf      df_number_format%rowtype;
        l_started boolean := false;
    begin
        savepoint sp_df_del_num_fmt;
        pkg_df_security.begin_super_admin_delete(p_emp_id, 'delete number formats');
        l_started := true;

        begin
            select *
              into l_nf
              from df_number_format
             where number_format_id = p_number_format_id
               for update;
        exception
            when no_data_found then
                raise_application_error(-20531, 'Number Format not found: ' || p_number_format_id);
        end;

        if nvl(l_nf.last_number, 0) > 0 or l_nf.last_period is not null then
            raise_application_error(-20538,
                'Cannot delete Number Format because serial numbers have already been issued (Last #' ||
                nvl(l_nf.last_number, 0) || ', period ' || nvl(l_nf.last_period, '-') || '). Deactivate it instead.');
        end if;

        delete from df_number_format where number_format_id = p_number_format_id;

        pkg_df_security.end_super_admin_delete;
    exception
        when others then
            if l_started then
                pkg_df_security.end_super_admin_delete;
            end if;
            rollback to sp_df_del_num_fmt;
            raise;
    end delete_number_format;

    -- -------------------------------------------------------------------------
    -- One-click provision of a Global Default Template for a Document Type
    -- -------------------------------------------------------------------------
    procedure provision_default_format(
        p_type_id          in  number,
        p_number_format_id out number
    ) is
        l_dt     df_document_type%rowtype;
        l_fmt_id number;
    begin
        begin
            select *
              into l_dt
              from df_document_type
             where type_id = p_type_id;
        exception
            when no_data_found then
                raise_application_error(-20519, 'Document Type not found: ' || p_type_id);
        end;

        savepoint sp_df_prov_fmt;

        begin
            select number_format_id
              into l_fmt_id
              from df_number_format
             where type_id = p_type_id
               and company_id is null
               and location_id is null
               for update;

            -- Reactivate if an inactive global template already exists
            update df_number_format
               set active_yn = 'Y'
             where number_format_id = l_fmt_id;
        exception
            when no_data_found then
                insert into df_number_format (
                    type_id,
                    company_id,
                    company_code,
                    location_id,
                    location_code,
                    prefix,
                    reset_type,
                    format_mask,
                    sequence_width,
                    last_period,
                    last_number,
                    active_yn
                ) values (
                    p_type_id,
                    null,
                    null,
                    null,
                    null,
                    l_dt.number_prefix,
                    'MONTHLY',
                    '{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}',
                    5,
                    null,
                    0,
                    'Y'
                ) returning number_format_id into l_fmt_id;
        end;

        validate_number_format(l_fmt_id);
        p_number_format_id := l_fmt_id;
    exception
        when others then
            rollback to sp_df_prov_fmt;
            raise;
    end provision_default_format;

end pkg_df_document_type_api;
/
