-- =============================================================================
-- Page 105 - Role Assignments (DF_ROLE_ASSIGNMENT / V_DF_ROLE_ASSIGNMENT_ADMIN)
-- PL/SQL Dynamic Content Region | Template: Blank with Attributes
-- Requires: 20_role_assignment_api.sql + roles_studio.css +
--           p105_role_assignments_global.js + p105_role_assignments_init.js +
--           4 AJAX Callbacks from p105_role_assignments_ajax.sql
-- =============================================================================
declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_role_api.get_role_assignments_bootstrap_json;

    sys.htp.p('<div id="df-rl-root" data-page="105">');
    sys.htp.p('<script type="application/json" id="df-rl-init-data">');
    pkg_df_role_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    sys.htp.p('<div id="ra-page-alert" class="rl-alert" role="alert"></div>');

    -- Header
    sys.htp.p('<div class="rl-hd">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="rl-row"><h1 class="rl-title">Role Assignments</h1><span class="rl-b rl-b-in">DF_ROLE_ASSIGNMENT</span><span class="rl-b rl-b-cy">Specificity 0-4</span></div>');
    sys.htp.p('    <p class="rl-sub">Assign active HR employees to workflow roles by Company, Unit, Location, and Department scope.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="rl-row">');
    sys.htp.p('    <button type="button" id="ra-btn-sim" class="rl-btn rl-btn-ins"><span class="fa fa-crosshairs"></span> Test Role Match</button>');
    sys.htp.p('    <a id="ra-link-p104" href="#" class="rl-btn"><span class="fa fa-id-badge"></span> Roles (P104)</a>');
    sys.htp.p('    <a id="ra-link-p113" href="#" class="rl-btn"><span class="fa fa-play-circle"></span> Route Preview</a>');
    sys.htp.p('    <button type="button" id="ra-btn-refresh" class="rl-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <button type="button" id="ra-btn-new" class="rl-btn rl-btn-in"><span class="fa fa-user-plus"></span> Assign Role</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Clickable KPI Strip
    sys.htp.p('<div class="rl-kpis">');
    sys.htp.p('  <div class="rl-kpi" id="ra-kpi-curr"><div><div class="rl-kpi-l">Current Assignments</div><div id="ra-kv-curr" class="rl-kpi-v">0</div><div id="ra-ks-total" class="rl-help"></div></div><span class="rl-kpi-ic rl-b-ok"><span class="fa fa-user-check"></span></span></div>');
    sys.htp.p('  <div class="rl-kpi" id="ra-kpi-un"><div><div class="rl-kpi-l">Unassigned Roles</div><div id="ra-kv-un" class="rl-kpi-v">0</div><div class="rl-help">Click to view &amp; assign</div></div><span class="rl-kpi-ic rl-b-wn"><span class="fa fa-exclamation-triangle"></span></span></div>');
    sys.htp.p('  <div class="rl-kpi" id="ra-kpi-hr"><div><div class="rl-kpi-l">HR Inactive Alerts</div><div id="ra-kv-hr" class="rl-kpi-v">0</div><div class="rl-help">Current rows with inactive HR emp</div></div><span class="rl-kpi-ic rl-b-er"><span class="fa fa-user-times"></span></span></div>');
    sys.htp.p('  <div class="rl-kpi" id="ra-kpi-non"><div><div class="rl-kpi-l">Future / Expired / Off</div><div id="ra-kv-non" class="rl-kpi-v">0</div><div class="rl-help">Non-current assignments</div></div><span class="rl-kpi-ic rl-b-in"><span class="fa fa-calendar-o"></span></span></div>');
    sys.htp.p('</div>');

    -- Unassigned Roles Quick Bar (toggled via KPI or shown when gaps exist)
    sys.htp.p('<div id="ra-un-bar" class="rl-unassigned-bar"></div>');

    -- Collapsible Live Role Resolution Simulator (mirrors PKG_DF_ACTOR.GET_ROLE_EMPLOYEE)
    sys.htp.p('<div id="ra-sim" class="rl-sim">');
    sys.htp.p('  <div class="rl-sb"><strong><span class="fa fa-crosshairs"></span> Live Role Resolver (Specificity 0-4 -&gt; Priority ASC -&gt; Effective From DESC)</strong><button type="button" id="ra-sim-reset" class="rl-btn rl-btn-xs rl-btn-gh">Reset</button></div>');
    sys.htp.p('  <div class="rl-sim-grid">');
    sys.htp.p('    <div class="rl-field"><label class="rl-lbl" for="sim-role">Role</label><select id="sim-role" class="rl-sel"></select></div>');
    sys.htp.p('    <div class="rl-field"><label class="rl-lbl" for="sim-comp">Company</label><select id="sim-comp" class="rl-sel"></select></div>');
    sys.htp.p('    <div class="rl-field"><label class="rl-lbl" for="sim-unit">Unit / Branch</label><select id="sim-unit" class="rl-sel"></select></div>');
    sys.htp.p('    <div class="rl-field"><label class="rl-lbl" for="sim-loc">Location</label><select id="sim-loc" class="rl-sel"></select></div>');
    sys.htp.p('    <div class="rl-field"><label class="rl-lbl" for="sim-dept">Department</label><select id="sim-dept" class="rl-sel"></select></div>');
    sys.htp.p('    <div class="rl-field"><label class="rl-lbl" for="sim-date">As-Of Date</label><input type="date" id="sim-date" class="rl-in"></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="ra-sim-out" class="rl-sim-out"></div>');
    sys.htp.p('</div>');

    -- Assignments Directory Table
    sys.htp.p('<div class="rl-pane">');
    sys.htp.p('  <div class="rl-toolbar">');
    sys.htp.p('    <div class="rl-row">');
    sys.htp.p('      <input type="text" id="ra-q" class="rl-in" style="width:220px;" placeholder="Search employee, EMP_ID, role, scope..." autocomplete="off">');
    sys.htp.p('      <select id="ra-f-role" class="rl-sel" style="width:auto;min-width:165px;"></select>');
    sys.htp.p('      <select id="ra-f-comp" class="rl-sel" style="width:auto;min-width:140px;"></select>');
    sys.htp.p('      <select id="ra-f-dept" class="rl-sel" style="width:auto;min-width:145px;"></select>');
    sys.htp.p('      <select id="ra-f-spec" class="rl-sel" style="width:auto;"><option value="ALL">All Scopes (0-4)</option><option value="0">0 - Global</option><option value="1">1 - 1 Dim</option><option value="2">2 - 2 Dims</option><option value="3">3 - 3 Dims</option><option value="4">4 - Full Scope</option></select>');
    sys.htp.p('      <button type="button" id="ra-f-clear" class="rl-btn rl-btn-xs rl-btn-gh">Clear</button>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="rl-row">');
    sys.htp.p('      <div class="rl-pills" id="ra-pills">');
    sys.htp.p('        <button type="button" class="rl-pill active" data-s="ALL">All</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-s="CURRENT">Current</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-s="FUTURE">Future</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-s="EXPIRED">Expired</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-s="INACTIVE">Inactive</button>');
    sys.htp.p('        <button type="button" class="rl-pill" data-s="HR_ALERT">HR Alert</button>');
    sys.htp.p('      </div>');
    sys.htp.p('      <span id="ra-cnt" class="rl-help"></span>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="ra-tbl" class="rl-tbl-wrap"></div>');
    sys.htp.p('</div>');

    -- Slide-Over Drawer: Assign / Edit Role Assignment
    sys.htp.p('<div id="ra-bdp" class="rl-bdp"></div>');
    sys.htp.p('<aside id="ra-drw" class="rl-drw" aria-hidden="true">');
    sys.htp.p('  <div class="rl-drw-hd"><strong id="ra-d-title">Assign Role</strong><button type="button" id="ra-d-close" class="rl-btn rl-btn-xs rl-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('  <div class="rl-drw-bd">');
    sys.htp.p('    <div id="ra-d-err" class="rl-alert" role="alert"></div>');
    sys.htp.p('    <div class="rl-sec rl-grid">');
    sys.htp.p('      <div class="rl-field rl-s12"><label class="rl-lbl" for="fa-role">Workflow Role <span class="rl-req">*</span></label><select id="fa-role" class="rl-sel"></select></div>');
    sys.htp.p('      <div class="rl-field rl-s12 rl-emp-box">');
    sys.htp.p('        <label class="rl-lbl" for="fa-emp-q">Active HR Employee <span class="rl-req">*</span></label>');
    sys.htp.p('        <input type="text" id="fa-emp-q" class="rl-in" placeholder="Type EMP_ID, name, designation, or department..." autocomplete="off">');
    sys.htp.p('        <div id="fa-emp-dd" class="rl-emp-dd"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div id="fa-emp-picked" class="rl-s12 rl-emp-picked">');
    sys.htp.p('        <div id="fa-emp-info"></div>');
    sys.htp.p('        <div class="rl-row"><button type="button" id="fa-use-scope" class="rl-btn rl-btn-xs rl-btn-ins" title="Fill Company, Unit, Location, Department from employee HR profile">Use Emp Scope</button><button type="button" id="fa-emp-clr" class="rl-btn rl-btn-xs rl-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    sys.htp.p('    <div class="rl-sec rl-grid">');
    sys.htp.p('      <div class="rl-s12 rl-sb"><strong style="font-size:12.5px;">Organizational Scope (Optional)</strong><span id="fa-spec-b" class="rl-b rl-b-in">0/4 Global</span></div>');
    sys.htp.p('      <div class="rl-field rl-s6"><label class="rl-lbl" for="fa-comp">Company</label><select id="fa-comp" class="rl-sel"></select></div>');
    sys.htp.p('      <div class="rl-field rl-s6"><label class="rl-lbl" for="fa-unit">Unit / Branch</label><select id="fa-unit" class="rl-sel"></select></div>');
    sys.htp.p('      <div class="rl-field rl-s6"><label class="rl-lbl" for="fa-loc">Location</label><select id="fa-loc" class="rl-sel"></select></div>');
    sys.htp.p('      <div class="rl-field rl-s6"><label class="rl-lbl" for="fa-dept">Department</label><select id="fa-dept" class="rl-sel"></select></div>');
    sys.htp.p('      <div class="rl-s12 rl-help">Leave all blank for Global (0/4). Higher specificity wins first; then lower Priority Number.</div>');
    sys.htp.p('    </div>');

    sys.htp.p('    <div class="rl-sec rl-grid">');
    sys.htp.p('      <div class="rl-field rl-s4"><label class="rl-lbl" for="fa-prio">Priority <span class="rl-req">*</span></label><input type="number" id="fa-prio" class="rl-in" min="1" step="1" value="100"></div>');
    sys.htp.p('      <div class="rl-field rl-s4"><label class="rl-lbl" for="fa-from">Effective From <span class="rl-req">*</span></label><input type="date" id="fa-from" class="rl-in"></div>');
    sys.htp.p('      <div class="rl-field rl-s4"><label class="rl-lbl" for="fa-to">Effective To</label><input type="date" id="fa-to" class="rl-in"></div>');
    sys.htp.p('      <div class="rl-s12 rl-chk"><span><strong>Active Assignment</strong> (participates in workflow resolution)</span><input type="checkbox" id="fa-active" checked></div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="rl-drw-ft"><button type="button" id="ra-d-cancel" class="rl-btn">Cancel</button><button type="button" id="ra-d-save" class="rl-btn rl-btn-in">Save Assignment</button></div>');
    sys.htp.p('</aside>');
    sys.htp.p('</div>');
end;
