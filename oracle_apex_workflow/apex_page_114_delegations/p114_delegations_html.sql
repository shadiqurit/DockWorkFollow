-- =============================================================================
-- Page 114 - Delegations Setup Studio (PL/SQL Dynamic Content Region)
-- Template: Blank with Attributes
-- Requires: 26_delegation_api.sql + p114_delegations.css +
--           p114_delegations_global.js + p114_delegations_init.js +
--           5 AJAX Callbacks from p114_delegations_ajax.sql
-- =============================================================================
declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_delegation_api.get_page_bootstrap_json;

    sys.htp.p('<div id="df-dl-root" data-page="114">');
    sys.htp.p('<script type="application/json" id="df-dl-init-data">');
    pkg_df_delegation_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    sys.htp.p('<div id="dl-page-alert" class="dl-alert" role="alert"></div>');

    -- Header
    sys.htp.p('<header class="dl-hd">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="dl-row"><h1 class="dl-title">Authority Delegations</h1><span class="dl-b dl-b-in">DF_DELEGATION</span></div>');
    sys.htp.p('    <p class="dl-sub">Configure temporary acting delegates during leave or travel. Role-specific delegations take priority over All-Roles delegations.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dl-row">');
    sys.htp.p('    <a id="dl-link-roles" href="#" class="dl-btn"><span class="fa fa-users"></span> Roles</a>');
    sys.htp.p('    <a id="dl-link-sim" href="#" class="dl-btn"><span class="fa fa-code-fork"></span> Test Route</a>');
    sys.htp.p('    <button type="button" id="dl-btn-refresh" class="dl-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <button type="button" id="dl-btn-new" class="dl-btn dl-btn-pr"><span class="fa fa-plus"></span> New Delegation</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</header>');

    -- 4 Clickable KPI Cards
    sys.htp.p('<div class="dl-kpis">');
    sys.htp.p('  <div class="dl-kpi" data-kstat="ALL"><div><div class="dl-kpi-l">Total Delegations</div><div id="dl-kv-tot" class="dl-kpi-v">0</div><div class="dl-help">All configured rules</div></div><span class="dl-kpi-ic dl-b-pr"><span class="fa fa-exchange"></span></span></div>');
    sys.htp.p('  <div class="dl-kpi" data-kstat="CURRENT"><div><div class="dl-kpi-l">Active Today</div><div id="dl-kv-cur" class="dl-kpi-v">0</div><div class="dl-help">Currently in effect</div></div><span class="dl-kpi-ic dl-b-ok"><span class="fa fa-check-circle"></span></span></div>');
    sys.htp.p('  <div class="dl-kpi" data-kstat="UPCOMING"><div><div class="dl-kpi-l">Upcoming</div><div id="dl-kv-upc" class="dl-kpi-v">0</div><div class="dl-help">Scheduled future leave</div></div><span class="dl-kpi-ic dl-b-in"><span class="fa fa-calendar"></span></span></div>');
    sys.htp.p('  <div class="dl-kpi" data-kstat="EXPIRED"><div><div class="dl-kpi-l">Expired / Inactive</div><div id="dl-kv-exp" class="dl-kpi-v">0</div><div id="dl-ks-exp" class="dl-help"></div></div><span class="dl-kpi-ic dl-b-mu"><span class="fa fa-history"></span></span></div>');
    sys.htp.p('</div>');

    -- Filter Bar
    sys.htp.p('<div class="dl-bar">');
    sys.htp.p('  <div class="dl-pills" id="dl-pills">');
    sys.htp.p('    <button type="button" class="dl-pill active" data-f="ALL">All</button>');
    sys.htp.p('    <button type="button" class="dl-pill" data-f="CURRENT">Active Today</button>');
    sys.htp.p('    <button type="button" class="dl-pill" data-f="UPCOMING">Upcoming</button>');
    sys.htp.p('    <button type="button" class="dl-pill" data-f="EXPIRED">Expired</button>');
    sys.htp.p('    <button type="button" class="dl-pill" data-f="INACTIVE">Inactive</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dl-row">');
    sys.htp.p('    <input type="text" id="dl-q" class="dl-in" style="width:240px;" placeholder="Search delegator, delegate, reason..." autocomplete="off">');
    sys.htp.p('    <select id="dl-role-flt" class="dl-sel" style="width:auto;"></select>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Table Card
    sys.htp.p('<section class="dl-pane">');
    sys.htp.p('  <div class="dl-tbl-wrap">');
    sys.htp.p('    <table class="dl-tbl">');
    sys.htp.p('      <thead><tr>');
    sys.htp.p('        <th style="width:22%;">Delegator (On Leave)</th>');
    sys.htp.p('        <th style="width:22%;">Acting Delegate (To)</th>');
    sys.htp.p('        <th style="width:15%;">Role Scope</th>');
    sys.htp.p('        <th style="width:16%;">Effective Window</th>');
    sys.htp.p('        <th style="width:10%;">Status</th>');
    sys.htp.p('        <th style="width:15%;text-align:right;">Actions</th>');
    sys.htp.p('      </tr></thead>');
    sys.htp.p('      <tbody id="dl-tbody"></tbody>');
    sys.htp.p('    </table>');
    sys.htp.p('  </div>');
    sys.htp.p('</section>');

    -- Backdrop + Slide-over Editor Drawer
    sys.htp.p('<div id="dl-bdp" class="dl-bdp"></div>');
    sys.htp.p('<aside id="dl-drw" class="dl-drw" aria-hidden="true">');
    sys.htp.p('  <div class="dl-drw-hd"><strong id="dl-drw-title">New Delegation</strong><button type="button" id="dl-drw-close" class="dl-btn dl-btn-xs dl-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('  <div class="dl-drw-bd">');
    sys.htp.p('    <div id="dl-drw-err" class="dl-alert" role="alert"></div>');
    sys.htp.p('    <div class="dl-field" style="position:relative;">');
    sys.htp.p('      <label class="dl-lbl" for="f-from-q">Delegator / From Employee <span class="dl-req">*</span></label>');
    sys.htp.p('      <input type="text" id="f-from-q" class="dl-in" placeholder="Search employee going on leave..." autocomplete="off">');
    sys.htp.p('      <input type="hidden" id="f-from-id">');
    sys.htp.p('      <div id="f-from-ac" class="dl-ac" style="display:none;"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dl-field" style="position:relative;">');
    sys.htp.p('      <label class="dl-lbl" for="f-to-q">Acting Delegate / To Employee <span class="dl-req">*</span></label>');
    sys.htp.p('      <input type="text" id="f-to-q" class="dl-in" placeholder="Search acting delegate..." autocomplete="off">');
    sys.htp.p('      <input type="hidden" id="f-to-id">');
    sys.htp.p('      <div id="f-to-ac" class="dl-ac" style="display:none;"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dl-field">');
    sys.htp.p('      <label class="dl-lbl" for="f-role">Role Scope (Optional)</label>');
    sys.htp.p('      <select id="f-role" class="dl-sel"></select>');
    sys.htp.p('      <span class="dl-help">Leave as "All Roles" to delegate every approval role held by this employee.</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dl-grid2">');
    sys.htp.p('      <div class="dl-field"><label class="dl-lbl" for="f-start">Start Date <span class="dl-req">*</span></label><input type="date" id="f-start" class="dl-in"></div>');
    sys.htp.p('      <div class="dl-field"><label class="dl-lbl" for="f-end">End Date <span class="dl-req">*</span></label><input type="date" id="f-end" class="dl-in"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dl-row">');
    sys.htp.p('      <span class="dl-help">Quick duration:</span>');
    sys.htp.p('      <button type="button" class="dl-btn dl-btn-xs dl-dur" data-days="3">3d</button>');
    sys.htp.p('      <button type="button" class="dl-btn dl-btn-xs dl-dur" data-days="7">7d</button>');
    sys.htp.p('      <button type="button" class="dl-btn dl-btn-xs dl-dur" data-days="14">14d</button>');
    sys.htp.p('      <button type="button" class="dl-btn dl-btn-xs dl-dur" data-days="30">30d</button>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dl-field">');
    sys.htp.p('      <label class="dl-lbl" for="f-reason">Reason / Leave Reference</label>');
    sys.htp.p('      <textarea id="f-reason" class="dl-ta" maxlength="1000" placeholder="e.g. Annual leave, foreign travel, medical leave..."></textarea>');
    sys.htp.p('    </div>');
    sys.htp.p('    <label class="dl-chk-row"><span><strong>Active</strong> (applies automatically on new submissions within date window)</span><input type="checkbox" id="f-active" checked></label>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dl-drw-ft">');
    sys.htp.p('    <button type="button" id="dl-drw-cancel" class="dl-btn">Cancel</button>');
    sys.htp.p('    <button type="button" id="dl-drw-save" class="dl-btn dl-btn-pr"><span class="fa fa-floppy-o"></span> Save Delegation</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</aside>');

    sys.htp.p('</div>');
end;
