-- =============================================================================
-- Page 104 - Roles Master (DF_ROLE) - PL/SQL Dynamic Content Region
-- Template: Blank with Attributes
-- Requires: 20_role_assignment_api.sql + roles_studio.css +
--           p104_roles_global.js + p104_roles_init.js +
--           3 AJAX Callbacks from p104_roles_ajax.sql
-- =============================================================================
declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_role_api.get_roles_bootstrap_json;

    sys.htp.p('<div id="df-rl-root" data-page="104">');
    sys.htp.p('<script type="application/json" id="df-rl-init-data">');
    pkg_df_role_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    sys.htp.p('<div id="rl-page-alert" class="rl-alert" role="alert"></div>');

    -- Header
    sys.htp.p('<div class="rl-hd">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="rl-row"><h1 class="rl-title">Workflow Roles</h1><span class="rl-b rl-b-cy">DF_ROLE</span></div>');
    sys.htp.p('    <p class="rl-sub">Define approval and routing roles used across workflows, cumulative ladders, and scoped assignments.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="rl-row">');
    sys.htp.p('    <a id="rl-link-p105" href="#" class="rl-btn rl-btn-ins"><span class="fa fa-users"></span> Role Assignments (P105)</a>');
    sys.htp.p('    <a id="rl-link-p109" href="#" class="rl-btn"><span class="fa fa-sitemap"></span> Workflows</a>');
    sys.htp.p('    <button type="button" id="rl-btn-refresh" class="rl-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <button type="button" id="rl-btn-new" class="rl-btn rl-btn-pr"><span class="fa fa-plus"></span> New Role</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Clickable KPI Strip
    sys.htp.p('<div class="rl-kpis">');
    sys.htp.p('  <div class="rl-kpi" id="rl-kpi-all"><div><div class="rl-kpi-l">Total Roles</div><div id="rl-kv-total" class="rl-kpi-v">0</div><div id="rl-ks-active" class="rl-help"></div></div><span class="rl-kpi-ic rl-b-pr"><span class="fa fa-id-badge"></span></span></div>');
    sys.htp.p('  <div class="rl-kpi" id="rl-kpi-cov"><div><div class="rl-kpi-l">Covered Roles</div><div id="rl-kv-cov" class="rl-kpi-v">0</div><div class="rl-help">Have active assignee(s)</div></div><span class="rl-kpi-ic rl-b-ok"><span class="fa fa-check-circle"></span></span></div>');
    sys.htp.p('  <div class="rl-kpi" id="rl-kpi-un"><div><div class="rl-kpi-l">Unassigned Active</div><div id="rl-kv-un" class="rl-kpi-v">0</div><div class="rl-help">Click to filter gaps</div></div><span class="rl-kpi-ic rl-b-wn"><span class="fa fa-exclamation-triangle"></span></span></div>');
    sys.htp.p('  <div class="rl-kpi" id="rl-kpi-asg"><div><div class="rl-kpi-l">Active Assignments</div><div id="rl-kv-asg" class="rl-kpi-v">0</div><div class="rl-help">Open Page 105 directory</div></div><span class="rl-kpi-ic rl-b-in"><span class="fa fa-users"></span></span></div>');
    sys.htp.p('</div>');

    -- Roles Table Panel
    sys.htp.p('<div class="rl-pane">');
    sys.htp.p('  <div class="rl-toolbar">');
    sys.htp.p('    <div class="rl-row">');
    sys.htp.p('      <input type="text" id="rl-q" class="rl-in" style="width:250px;" placeholder="Search role code or name..." autocomplete="off">');
    sys.htp.p('      <div class="rl-pills" id="rl-pills">');
    sys.htp.p('        <button type="button" class="rl-pill active" data-f="ALL">All</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-f="ACTIVE">Active</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-f="UNASSIGNED">Unassigned</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-f="SYSTEM">System</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-f="INACTIVE">Inactive</button>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <span id="rl-cnt" class="rl-help"></span>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="rl-tbl" class="rl-tbl-wrap"></div>');
    sys.htp.p('</div>');

    -- Slide-Over Drawer: Create / Edit Role
    sys.htp.p('<div id="rl-bdp" class="rl-bdp"></div>');
    sys.htp.p('<aside id="rl-drw" class="rl-drw" aria-hidden="true">');
    sys.htp.p('  <div class="rl-drw-hd"><strong id="rl-d-title">New Workflow Role</strong><button type="button" id="rl-d-close" class="rl-btn rl-btn-xs rl-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('  <div class="rl-drw-bd">');
    sys.htp.p('    <div id="rl-d-err" class="rl-alert" role="alert"></div>');
    sys.htp.p('    <div id="rl-d-lock" class="rl-alert rl-alert-info"></div>');
    sys.htp.p('    <div class="rl-sec rl-grid">');
    sys.htp.p('      <div class="rl-field rl-s12"><label class="rl-lbl" for="fr-code">Role Code <span class="rl-req">*</span></label><input id="fr-code" class="rl-in rl-mono" maxlength="40" placeholder="e.g. CFO, PURCHASE_HEAD, AUDIT_HEAD" autocomplete="off"><span class="rl-help">2-40 uppercase chars (letters, digits, _ or -). Locked once assigned or referenced.</span></div>');
    sys.htp.p('      <div class="rl-field rl-s12"><label class="rl-lbl" for="fr-name">Role Name <span class="rl-req">*</span></label><input id="fr-name" class="rl-in" maxlength="120" placeholder="e.g. Head of Purchase Department (Local)"></div>');
    sys.htp.p('      <div class="rl-s12 rl-chk"><span><strong>Active</strong> (selectable in Workflows, Rules &amp; Assignments)</span><input type="checkbox" id="fr-active" checked></div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="rl-drw-ft"><button type="button" id="rl-d-cancel" class="rl-btn">Cancel</button><button type="button" id="rl-d-save" class="rl-btn rl-btn-pr">Save Role</button></div>');
    sys.htp.p('</aside>');
    sys.htp.p('</div>');
end;
