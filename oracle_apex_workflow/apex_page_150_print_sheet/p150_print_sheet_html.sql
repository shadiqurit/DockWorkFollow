-- =============================================================================
-- Page 150 - Official Printable Document and Approval Sheet (PL/SQL Dynamic Content)
-- Template: Blank with Attributes
-- Page Items:
--   P150_DOCUMENT_ID (Hidden, Value Protected: No)
--   P150_VERSION_NO  (Hidden, Value Protected: No, optional)
-- Requires: 27_document_print_api.sql + p150_print_sheet.css +
--           p150_print_sheet_global.js + p150_print_sheet_init.js +
--           1 AJAX Callback from p150_print_sheet_ajax.sql
-- =============================================================================
declare
    l_doc_id    number := to_number(nullif(trim(v('P150_DOCUMENT_ID')), ''));
    l_ver_no    number := to_number(nullif(trim(v('P150_VERSION_NO')), ''));
    l_app_files varchar2(1000) := v('APP_FILES');
    l_logo_url  varchar2(1200) := case when l_app_files is not null then l_app_files || 'icon.png' else null end;
    l_json_clob clob;
begin
    l_json_clob := pkg_df_print_api.get_page_bootstrap_json(
        p_document_id => l_doc_id,
        p_version_no  => l_ver_no
    );

    sys.htp.p('<div id="df-pr-root" data-page="150" data-logo-url="' || apex_escape.html_attribute(l_logo_url) || '">');
    sys.htp.p('<script type="application/json" id="df-pr-init-data">');
    pkg_df_print_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Error Fallback
    sys.htp.p('<div id="pr-error" class="pr-err-box" style="display:none;">');
    sys.htp.p('  <h2 style="margin:0 0 6px;">Unable to Load Printable Document</h2>');
    sys.htp.p('  <p id="pr-err-msg" style="margin:0;color:#64748b;"></p>');
    sys.htp.p('</div>');

    -- Non-Printable Control Toolbar
    sys.htp.p('<div id="pr-toolbar" class="pr-toolbar pr-no-print" style="display:none;">');
    sys.htp.p('  <div class="pr-row">');
    sys.htp.p('    <a id="pr-btn-back" href="#" class="pr-btn"><span class="fa fa-arrow-left"></span> Back</a>');
    sys.htp.p('    <label class="pr-ctrl-lbl">Version <select id="pr-ver-sel" class="pr-sel"></select></label>');
    sys.htp.p('    <label class="pr-ctrl-lbl">Style <select id="pr-style-sel" class="pr-sel">');
    sys.htp.p('      <option value="modern">Modern Clean</option>');
    sys.htp.p('      <option value="classic">Classic Official</option>');
    sys.htp.p('    </select></label>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="pr-row">');
    sys.htp.p('    <label class="pr-chk"><input type="checkbox" id="pr-opt-meta"> Extended Meta</label>');
    sys.htp.p('    <label class="pr-chk"><input type="checkbox" id="pr-opt-att" checked> Attachments</label>');
    sys.htp.p('    <label class="pr-chk"><input type="checkbox" id="pr-opt-sig"> Signature Cards</label>');
    sys.htp.p('    <label class="pr-chk"><input type="checkbox" id="pr-opt-log" checked> Action Table</label>');
    sys.htp.p('    <label class="pr-chk"><input type="checkbox" id="pr-opt-break"> Action on New Page</label>');
    sys.htp.p('    <label class="pr-chk"><input type="checkbox" id="pr-opt-compact"> Compact</label>');
    sys.htp.p('    <button type="button" id="pr-btn-print" class="pr-btn pr-btn-pr"><span class="fa fa-print"></span> Print / Save PDF</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Printable A4 Paper Sheet
    sys.htp.p('<article id="pr-sheet" class="pr-sheet style-modern" style="display:none;"></article>');

    sys.htp.p('</div>');
end;
