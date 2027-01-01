-- =============================================================================
-- Page 101 - Document Types & Number Formats (PL/SQL Dynamic Content Region)
-- Template: Blank with Attributes
-- Requires: 19_document_type_api.sql + p101_document_types.css +
--           p101_document_types_global.js + p101_document_types_init.js +
--           6 AJAX Callbacks from p101_document_types_ajax.sql
-- =============================================================================
declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_document_type_api.get_page_bootstrap_json;

    sys.htp.p('<div id="df-dt-root" data-page="101">');
    sys.htp.p('<script type="application/json" id="df-dt-init-data">');
    pkg_df_document_type_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    sys.htp.p('<div id="dt-page-alert" class="dt-alert" role="alert"></div>');

    -- Header
    sys.htp.p('<div class="dt-hd">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="dt-row"><h1 class="dt-title">Document Types &amp; Number Formats</h1><span class="dt-b dt-b-cy">DF_DOCUMENT_TYPE</span><span class="dt-b dt-b-in">DF_NUMBER_FORMAT</span></div>');
    sys.htp.p('    <p class="dt-sub">Manage document types, workflow behavior flags, and Company/Location numbering templates.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dt-row">');
    sys.htp.p('    <button type="button" id="dt-btn-sim" class="dt-btn dt-btn-ins"><span class="fa fa-calculator"></span> Test Number</button>');
    sys.htp.p('    <a id="dt-link-p109" href="#" class="dt-btn"><span class="fa fa-sitemap"></span> Workflows</a>');
    sys.htp.p('    <button type="button" id="dt-btn-refresh" class="dt-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <button type="button" id="dt-btn-new-fmt" class="dt-btn dt-btn-in"><span class="fa fa-hashtag"></span> New Format</button>');
    sys.htp.p('    <button type="button" id="dt-btn-new-type" class="dt-btn dt-btn-pr"><span class="fa fa-plus"></span> New Type</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- KPI Strip
    sys.htp.p('<div class="dt-kpis">');
    sys.htp.p('  <div class="dt-kpi" id="dt-kpi-types"><div><div class="dt-kpi-l">Document Types</div><div id="dt-kv-types" class="dt-kpi-v">0</div><div id="dt-ks-types" class="dt-help"></div></div><span class="dt-kpi-ic dt-b-pr"><span class="fa fa-file-text-o"></span></span></div>');
    sys.htp.p('  <div class="dt-kpi" id="dt-kpi-pur"><div><div class="dt-kpi-l">Procurement Types</div><div id="dt-kv-pur" class="dt-kpi-v">0</div><div class="dt-help">Item &amp; ladder enabled</div></div><span class="dt-kpi-ic dt-b-vi"><span class="fa fa-shopping-cart"></span></span></div>');
    sys.htp.p('  <div class="dt-kpi" id="dt-kpi-fmt"><div><div class="dt-kpi-l">Active Formats</div><div id="dt-kv-fmt" class="dt-kpi-v">0</div><div id="dt-ks-fmt" class="dt-help"></div></div><span class="dt-kpi-ic dt-b-ok"><span class="fa fa-hashtag"></span></span></div>');
    sys.htp.p('  <div class="dt-kpi" id="dt-kpi-attn"><div><div class="dt-kpi-l">Needs Setup</div><div id="dt-kv-attn" class="dt-kpi-v">0</div><div class="dt-help">Missing workflow/format</div></div><span class="dt-kpi-ic dt-b-wn"><span class="fa fa-exclamation-triangle"></span></span></div>');
    sys.htp.p('</div>');

    -- Collapsible Live Number Simulator
    sys.htp.p('<div id="dt-sim" class="dt-sim">');
    sys.htp.p('  <div class="dt-row" style="justify-content:space-between;">');
    sys.htp.p('    <strong><span class="fa fa-calculator"></span> Live Document Number Simulator</strong>');
    sys.htp.p('    <button type="button" id="dt-sim-reset" class="dt-btn dt-btn-xs dt-btn-gh">Reset</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dt-sim-grid">');
    sys.htp.p('    <div class="dt-field"><label class="dt-lbl" for="sim-type">Document Type</label><select id="sim-type" class="dt-sel"></select></div>');
    sys.htp.p('    <div class="dt-field"><label class="dt-lbl" for="sim-comp">Company</label><select id="sim-comp" class="dt-sel"></select></div>');
    sys.htp.p('    <div class="dt-field"><label class="dt-lbl" for="sim-loc">Location</label><select id="sim-loc" class="dt-sel"></select></div>');
    sys.htp.p('    <div class="dt-field"><label class="dt-lbl" for="sim-date">Submission Date</label><input type="date" id="sim-date" class="dt-in"></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="dt-sim-out" class="dt-sim-out"></div>');
    sys.htp.p('</div>');

    -- Mode Tabs
    sys.htp.p('<div class="dt-tabs-bar">');
    sys.htp.p('  <div class="dt-tabs" id="dt-tabs">');
    sys.htp.p('    <button type="button" class="dt-tab active" data-tab="studio"><span class="fa fa-columns"></span> Types Studio (<span id="dt-tc-types">0</span>)</button>');
    sys.htp.p('    <button type="button" class="dt-tab" data-tab="formats"><span class="fa fa-table"></span> All Formats (<span id="dt-tc-fmts">0</span>)</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <span class="dt-help"><span class="fa fa-lock"></span> Type Code &amp; Procurement Mode lock automatically once documents exist.</span>');
    sys.htp.p('</div>');

    -- Tab 1: Split Studio
    sys.htp.p('<div id="dt-tab-studio" class="dt-split">');
    sys.htp.p('  <section class="dt-pane">');
    sys.htp.p('    <div class="dt-pane-hd">');
    sys.htp.p('      <div class="dt-row" style="justify-content:space-between;"><strong>Document Types</strong><span id="dt-list-cnt" class="dt-help"></span></div>');
    sys.htp.p('      <input type="text" id="dt-q" class="dt-in" placeholder="Search code, name, prefix..." autocomplete="off">');
    sys.htp.p('      <div class="dt-pills" id="dt-pills">');
    sys.htp.p('        <button type="button" class="dt-pill active" data-f="ALL">All</button>');
    sys.htp.p('        <button type="button" class="dt-pill" data-f="ACTIVE">Active</button>');
    sys.htp.p('        <button type="button" class="dt-pill" data-f="PURCHASE">Procurement</button>');
    sys.htp.p('        <button type="button" class="dt-pill" data-f="ATTENTION">Needs Setup</button>');
    sys.htp.p('        <button type="button" class="dt-pill" data-f="INACTIVE">Inactive</button>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="dt-list" class="dt-list"></div>');
    sys.htp.p('  </section>');
    sys.htp.p('  <section class="dt-pane"><div id="dt-detail"></div></section>');
    sys.htp.p('</div>');

    -- Tab 2: All Formats Table
    sys.htp.p('<div id="dt-tab-formats" class="dt-pane" style="display:none;">');
    sys.htp.p('  <div class="dt-pane-hd"><div class="dt-row" style="justify-content:space-between;">');
    sys.htp.p('    <div class="dt-row">');
    sys.htp.p('      <input type="text" id="dt-dq" class="dt-in" style="width:220px;" placeholder="Search prefix, mask, scope..." autocomplete="off">');
    sys.htp.p('      <select id="dt-dtype" class="dt-sel" style="width:auto;"></select>');
    sys.htp.p('      <select id="dt-dcomp" class="dt-sel" style="width:auto;"></select>');
    sys.htp.p('      <select id="dt-dreset" class="dt-sel" style="width:auto;"><option value="ALL">All Resets</option><option value="MONTHLY">Monthly</option><option value="YEARLY">Yearly</option><option value="NEVER">Never</option></select>');
    sys.htp.p('    </div>');
    sys.htp.p('    <span id="dt-dcnt" class="dt-help"></span>');
    sys.htp.p('  </div></div>');
    sys.htp.p('  <div id="dt-dtbl" class="dt-tbl-wrap"></div>');
    sys.htp.p('</div>');

    -- Backdrop + Drawer A (Document Type)
    sys.htp.p('<div id="dt-bdp" class="dt-bdp"></div>');
    sys.htp.p('<aside id="dt-type-drw" class="dt-drw" aria-hidden="true">');
    sys.htp.p('  <div class="dt-drw-hd"><strong id="dt-td-title">New Document Type</strong><button type="button" id="dt-td-close" class="dt-btn dt-btn-xs dt-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('  <div class="dt-drw-bd">');
    sys.htp.p('    <div id="dt-td-err" class="dt-alert" role="alert"></div>');
    sys.htp.p('    <div id="dt-td-lock" class="dt-alert dt-alert-info"></div>');
    sys.htp.p('    <div class="dt-sec dt-grid">');
    sys.htp.p('      <div class="dt-field dt-s6"><label class="dt-lbl" for="ft-code">Type Code <span class="dt-req">*</span></label><input id="ft-code" class="dt-in dt-mono" maxlength="20" placeholder="e.g. PUR, GEN"></div>');
    sys.htp.p('      <div class="dt-field dt-s6"><label class="dt-lbl" for="ft-prefix">Default Prefix <span class="dt-req">*</span></label><input id="ft-prefix" class="dt-in dt-mono" maxlength="20" placeholder="e.g. PUR, GENE"></div>');
    sys.htp.p('      <div class="dt-field dt-s12"><label class="dt-lbl" for="ft-name">Type Name <span class="dt-req">*</span></label><input id="ft-name" class="dt-in" maxlength="120" placeholder="e.g. Procurement Note"></div>');
    sys.htp.p('      <div class="dt-field dt-s12"><label class="dt-lbl" for="ft-desc">Description</label><textarea id="ft-desc" class="dt-ta" maxlength="1000"></textarea></div>');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Active</strong> (visible when creating documents)</span><input type="checkbox" id="ft-active" checked></div>');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Procurement Mode</strong> (Items &amp; Cumulative Approval Ladder)</span><input type="checkbox" id="ft-pur"></div>');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Allow Review Requests</strong></span><input type="checkbox" id="ft-rev" checked></div>');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Allow Return for Revision</strong></span><input type="checkbox" id="ft-ret" checked></div>');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Allow Post-Approval Distribution</strong></span><input type="checkbox" id="ft-dist" checked></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="dt-td-auto-sec" class="dt-sec dt-grid">');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Auto-create Global Number Format</strong></span><input type="checkbox" id="ft-auto" checked></div>');
    sys.htp.p('      <div id="dt-td-auto-body" class="dt-s12 dt-grid">');
    sys.htp.p('        <div class="dt-field dt-s12"><label class="dt-lbl" for="ft-mask">Format Mask</label><input id="ft-mask" class="dt-in dt-mono" maxlength="100" value="{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}"><div class="dt-row" data-tok-target="ft-mask" style="margin-top:4px;"><button type="button" class="dt-tok">{PREFIX}</button><button type="button" class="dt-tok">{COMP}</button><button type="button" class="dt-tok">{LOC}</button><button type="button" class="dt-tok">{YYYYMM}</button><button type="button" class="dt-tok">{YYYY}</button><button type="button" class="dt-tok">{SEQ}</button></div></div>');
    sys.htp.p('        <div class="dt-field dt-s6"><label class="dt-lbl" for="ft-reset">Reset Cycle</label><select id="ft-reset" class="dt-sel"><option value="MONTHLY">Monthly</option><option value="YEARLY">Yearly</option><option value="NEVER">Never</option></select></div>');
    sys.htp.p('        <div class="dt-field dt-s6"><label class="dt-lbl" for="ft-width">Sequence Digits</label><input type="number" id="ft-width" class="dt-in" min="1" max="12" value="5"></div>');
    sys.htp.p('        <div class="dt-s12 dt-prev"><span class="dt-help" style="color:#94a3b8;">Sample</span><strong id="ft-prev" class="dt-mono" style="color:#38bdf8;"></strong></div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="dt-td-sync-wrap" class="dt-chk-row" style="display:none;"><span>Sync unused Global Template prefix</span><input type="checkbox" id="ft-sync" checked></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dt-drw-ft"><button type="button" id="dt-td-cancel" class="dt-btn">Cancel</button><button type="button" id="dt-td-save" class="dt-btn dt-btn-pr">Save Document Type</button></div>');
    sys.htp.p('</aside>');

    -- Drawer B (Number Format)
    sys.htp.p('<aside id="dt-fmt-drw" class="dt-drw" aria-hidden="true">');
    sys.htp.p('  <div class="dt-drw-hd"><strong id="dt-fd-title">New Number Format</strong><button type="button" id="dt-fd-close" class="dt-btn dt-btn-xs dt-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('  <div class="dt-drw-bd">');
    sys.htp.p('    <div id="dt-fd-err" class="dt-alert" role="alert"></div>');
    sys.htp.p('    <div id="dt-fd-lock" class="dt-alert dt-alert-info"></div>');
    sys.htp.p('    <div class="dt-sec dt-grid">');
    sys.htp.p('      <div class="dt-field dt-s12"><label class="dt-lbl" for="ff-type">Document Type <span class="dt-req">*</span></label><select id="ff-type" class="dt-sel"></select></div>');
    sys.htp.p('      <div class="dt-field dt-s6"><label class="dt-lbl" for="ff-comp">Company (Optional)</label><select id="ff-comp" class="dt-sel"></select></div>');
    sys.htp.p('      <div class="dt-field dt-s6"><label class="dt-lbl" for="ff-loc">Location (Optional)</label><select id="ff-loc" class="dt-sel"></select></div>');
    sys.htp.p('      <div class="dt-field dt-s4"><label class="dt-lbl" for="ff-prefix">Prefix <span class="dt-req">*</span></label><input id="ff-prefix" class="dt-in dt-mono" maxlength="20"></div>');
    sys.htp.p('      <div class="dt-field dt-s4"><label class="dt-lbl" for="ff-reset">Reset <span class="dt-req">*</span></label><select id="ff-reset" class="dt-sel"><option value="MONTHLY">Monthly</option><option value="YEARLY">Yearly</option><option value="NEVER">Never</option></select></div>');
    sys.htp.p('      <div class="dt-field dt-s4"><label class="dt-lbl" for="ff-width">Digits (1-12)</label><input type="number" id="ff-width" class="dt-in" min="1" max="12" value="5"></div>');
    sys.htp.p('      <div class="dt-field dt-s12"><label class="dt-lbl" for="ff-mask">Format Mask <span class="dt-req">*</span></label><input id="ff-mask" class="dt-in dt-mono" maxlength="100" value="{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}"><div class="dt-row" data-tok-target="ff-mask" style="margin-top:4px;"><button type="button" class="dt-tok">{PREFIX}</button><button type="button" class="dt-tok">{COMP}</button><button type="button" class="dt-tok">{LOC}</button><button type="button" class="dt-tok">{YYYYMM}</button><button type="button" class="dt-tok">{YYYY}</button><button type="button" class="dt-tok">{SEQ}</button></div><span class="dt-help">Must include {SEQ}. Scoped formats must also include {COMP} or {LOC}.</span></div>');
    sys.htp.p('      <div class="dt-s12 dt-chk-row"><span><strong>Active</strong></span><input type="checkbox" id="ff-active" checked></div>');
    sys.htp.p('      <div class="dt-s12 dt-prev"><div><div class="dt-help" style="color:#94a3b8;">Next Number Preview</div><strong id="ff-prev" class="dt-mono" style="color:#38bdf8;font-size:15px;"></strong></div><span id="ff-scope-b" class="dt-b dt-b-in">Global</span></div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dt-drw-ft"><button type="button" id="dt-fd-cancel" class="dt-btn">Cancel</button><button type="button" id="dt-fd-save" class="dt-btn dt-btn-in">Save Number Format</button></div>');
    sys.htp.p('</aside>');
    sys.htp.p('</div>');
end;
