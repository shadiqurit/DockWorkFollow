-- =============================================================================
-- Page 109 - Workflow Master Studio (DF_WORKFLOW)
-- Paste into: Page 109 -> Region (Type: PL/SQL Dynamic Content) -> Source
-- Template:   Blank with Attributes
-- Requires:
--   1. DB Objects: 15_workflow_api.sql (V_DF_WORKFLOW_ADMIN, PKG_DF_WORKFLOW_API)
--   2. CSS:        p109_workflow.css
--   3. JS Global:  p109_workflow_global.js
--   4. JS Init:    p109_workflow_init.js
--   5. AJAX:       p109_workflow_ajax.sql (5 Ajax Callbacks)
--
-- Separation of concerns:
--   - Zero inline CSS styles for layout/theme; zero inline JavaScript handlers.
--   - Streams bootstrap JSON via PKG_DF_WORKFLOW_API.EMIT_CLOB for instant load.
-- =============================================================================

declare
    l_total_count    number := 0;
    l_current_count  number := 0;
    l_inactive_count number := 0;
    l_types_count    number := 0;
    l_json_clob      clob;
begin
    select count(*),
           count(case when effective_status = 'CURRENT' then 1 end),
           count(case when effective_status = 'INACTIVE' then 1 end),
           count(distinct case when effective_status = 'CURRENT' then type_id end)
      into l_total_count, l_current_count, l_inactive_count, l_types_count
      from v_df_workflow_admin;

    l_json_clob := pkg_df_workflow_api.get_page_bootstrap_json;

    sys.htp.p('<div id="df-wf-root" data-page="109">');

    -- Embedded JSON bootstrap payload (parsed by DFWorkflowPage.init)
    sys.htp.p('<script type="application/json" id="df-wf-init-data">');
    pkg_df_workflow_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Page Feedback Alert
    sys.htp.p('<div id="wf-page-alert" class="wf-alert" role="alert"></div>');

    -- Header Bar
    sys.htp.p('<div class="wf-header">');
    sys.htp.p('  <div class="wf-title-wrap">');
    sys.htp.p('    <div class="wf-title-row">');
    sys.htp.p('      <h1 class="wf-title">Workflow Master</h1>');
    sys.htp.p('      <span class="wf-badge wf-badge-cyan"><span class="fa fa-sitemap"></span> DF_WORKFLOW</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <p class="wf-subtitle">Configure document workflows, organizational scopes, priority ordering, effective windows, and versions.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wf-actions">');
    sys.htp.p('    <a id="wf-link-p111" href="#" class="wf-btn"><span class="fa fa-list-ol"></span> Steps (111)</a>');
    sys.htp.p('    <a id="wf-link-p106" href="#" class="wf-btn"><span class="fa fa-shield"></span> Policies (106)</a>');
    sys.htp.p('    <a id="wf-link-p113" href="#" class="wf-btn"><span class="fa fa-play-circle"></span> Preview (113)</a>');
    sys.htp.p('    <button type="button" id="wf-btn-toggle-sim" class="wf-btn wf-btn-indigo-soft"><span class="fa fa-crosshairs"></span> Test Match</button>');
    sys.htp.p('    <button type="button" id="wf-btn-refresh" class="wf-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <button type="button" id="wf-btn-create" class="wf-btn wf-btn-primary"><span class="fa fa-plus"></span> New Workflow</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- KPI Summary Strip (server-rendered for instant first paint, updated via JS)
    sys.htp.p('<div class="wf-kpi-grid">');
    sys.htp.p('  <div class="wf-kpi">');
    sys.htp.p('    <div><div class="wf-kpi-label">Total Workflows</div><div id="wf-kpi-total" class="wf-kpi-val">' || l_total_count || '</div></div>');
    sys.htp.p('    <div class="wf-kpi-icon wf-kpi-icon-blue"><span class="fa fa-sitemap"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wf-kpi">');
    sys.htp.p('    <div><div class="wf-kpi-label">Current Active</div><div id="wf-kpi-current" class="wf-kpi-val wf-kpi-val-emerald">' || l_current_count || '</div></div>');
    sys.htp.p('    <div class="wf-kpi-icon wf-kpi-icon-emerald"><span class="fa fa-check-circle"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wf-kpi">');
    sys.htp.p('    <div><div class="wf-kpi-label">Inactive / Draft</div><div id="wf-kpi-inactive" class="wf-kpi-val wf-kpi-val-slate">' || l_inactive_count || '</div></div>');
    sys.htp.p('    <div class="wf-kpi-icon wf-kpi-icon-slate"><span class="fa fa-clock-o"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wf-kpi">');
    sys.htp.p('    <div><div class="wf-kpi-label">Document Types Covered</div><div id="wf-kpi-types" class="wf-kpi-val wf-kpi-val-indigo">' || l_types_count || '</div></div>');
    sys.htp.p('    <div class="wf-kpi-icon wf-kpi-icon-indigo"><span class="fa fa-file-text-o"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Collapsible Workflow Match Simulator (mirrors PKG_DF_RULE.FIND_WORKFLOW)
    sys.htp.p('<div id="wf-sim-panel" class="wf-sim-panel">');
    sys.htp.p('  <div class="wf-sim-hd">');
    sys.htp.p('    <h2 class="wf-sim-title"><span class="fa fa-crosshairs"></span> Live Workflow Resolution Tester (Specificity -> Priority -> Version)</h2>');
    sys.htp.p('    <button type="button" id="wf-sim-clear" class="wf-btn wf-btn-sm wf-btn-ghost">Reset</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wf-sim-bd">');
    sys.htp.p('    <div class="wf-sim-grid">');
    sys.htp.p('      <div class="wf-field"><label class="wf-label" for="sim-type-id">Document Type</label><select id="sim-type-id" class="wf-select"></select></div>');
    sys.htp.p('      <div class="wf-field"><label class="wf-label" for="sim-company-id">Company</label><select id="sim-company-id" class="wf-select"></select></div>');
    sys.htp.p('      <div class="wf-field"><label class="wf-label" for="sim-unit-id">Unit / Branch</label><select id="sim-unit-id" class="wf-select"></select></div>');
    sys.htp.p('      <div class="wf-field"><label class="wf-label" for="sim-location-id">Location</label><select id="sim-location-id" class="wf-select"></select></div>');
    sys.htp.p('      <div class="wf-field"><label class="wf-label" for="sim-department-id">Department</label><select id="sim-department-id" class="wf-select"></select></div>');
    sys.htp.p('      <div class="wf-field"><label class="wf-label" for="sim-date">As-Of Date</label><input type="date" id="sim-date" class="wf-input"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="wf-sim-result" class="wf-sim-result">Select a Document Type to see which active workflow will be selected at submission time.</div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Search, Filters, and View Switch Toolbar
    sys.htp.p('<div class="wf-toolbar">');
    sys.htp.p('  <div class="wf-toolbar-left">');
    sys.htp.p('    <div class="wf-search-box">');
    sys.htp.p('      <span class="fa fa-search"></span>');
    sys.htp.p('      <input type="text" id="wf-filter-q" class="wf-input" placeholder="Search code, name, document type, scope, steps..." autocomplete="off">');
    sys.htp.p('    </div>');
    sys.htp.p('    <select id="wf-filter-type" class="wf-select wf-select-auto" aria-label="Filter by document type"></select>');
    sys.htp.p('    <select id="wf-filter-scope" class="wf-select wf-select-auto" aria-label="Filter by scope">');
    sys.htp.p('      <option value="ALL">All Scopes</option>');
    sys.htp.p('      <option value="GLOBAL">Global Only (0/4)</option>');
    sys.htp.p('      <option value="SCOPED">Scoped Only (1-4/4)</option>');
    sys.htp.p('    </select>');
    sys.htp.p('    <div class="wf-pills" id="wf-status-pills">');
    sys.htp.p('      <button type="button" class="wf-pill-btn active" data-status="ALL">All</button>');
    sys.htp.p('      <button type="button" class="wf-pill-btn" data-status="CURRENT">Current</button>');
    sys.htp.p('      <button type="button" class="wf-pill-btn" data-status="INACTIVE">Inactive</button>');
    sys.htp.p('      <button type="button" class="wf-pill-btn" data-status="FUTURE">Future</button>');
    sys.htp.p('      <button type="button" class="wf-pill-btn" data-status="EXPIRED">Expired</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wf-toolbar-right">');
    sys.htp.p('    <span id="wf-result-count" class="wf-result-count">' || l_total_count || ' workflows</span>');
    sys.htp.p('    <div class="wf-pills" id="wf-view-pills">');
    sys.htp.p('      <button type="button" class="wf-pill-btn active" data-view="cards"><span class="fa fa-th-large"></span> Cards</button>');
    sys.htp.p('      <button type="button" class="wf-pill-btn" data-view="table"><span class="fa fa-list"></span> Table</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Dynamic Content Containers (rendered by DFWorkflowPage)
    sys.htp.p('<div id="wf-cards-view" class="wf-card-grid"></div>');
    sys.htp.p('<div id="wf-table-view" class="wf-table-wrap" style="display:none;"></div>');
    sys.htp.p('<div id="wf-empty-state" class="wf-empty" style="display:none;"></div>');

    -- Slide-Over Create / Edit Workflow Drawer
    sys.htp.p('<div id="wf-backdrop" class="wf-backdrop"></div>');
    sys.htp.p('<aside id="wf-drawer" class="wf-drawer" aria-hidden="true">');

    sys.htp.p('  <div class="wf-drawer-hd">');
    sys.htp.p('    <div>');
    sys.htp.p('      <h2 id="wf-drawer-title" class="wf-drawer-title">Create Workflow</h2>');
    sys.htp.p('      <p id="wf-drawer-sub" class="wf-drawer-sub">Define workflow identity, document type, organizational scope, and effective period.</p>');
    sys.htp.p('    </div>');
    sys.htp.p('    <button type="button" id="wf-drawer-close" class="wf-btn wf-btn-icon wf-btn-ghost" title="Close"><span class="fa fa-times"></span></button>');
    sys.htp.p('  </div>');

    sys.htp.p('  <div class="wf-drawer-bd">');
    sys.htp.p('    <div id="wf-drawer-alert" class="wf-alert" role="alert"></div>');
    sys.htp.p('    <div id="wf-lock-notice" class="wf-alert wf-alert-info"></div>');

    -- Drawer Section 1: Core Identity
    sys.htp.p('    <div class="wf-section">');
    sys.htp.p('      <div class="wf-section-hd">');
    sys.htp.p('        <h3 class="wf-section-title"><span class="fa fa-id-card-o"></span> Workflow Identity</h3>');
    sys.htp.p('        <label class="wf-switch" title="Activate workflow for live routing">');
    sys.htp.p('          <input type="checkbox" id="f-wf-active">');
    sys.htp.p('          <span class="wf-switch-track"></span>');
    sys.htp.p('          <span id="f-wf-active-lbl">Inactive (Draft)</span>');
    sys.htp.p('        </label>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="wf-form-grid">');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-code">Workflow Code <span class="wf-req">*</span></label>');
    sys.htp.p('          <input type="text" id="f-wf-code" class="wf-input" maxlength="40" placeholder="e.g. PUR_STANDARD" autocomplete="off">');
    sys.htp.p('          <span class="wf-help">Uppercase letters, digits, _ or - (unique with version).</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-type">Document Type <span class="wf-req">*</span></label>');
    sys.htp.p('          <select id="f-wf-type" class="wf-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-12">');
    sys.htp.p('          <label class="wf-label" for="f-wf-name">Workflow Name <span class="wf-req">*</span></label>');
    sys.htp.p('          <input type="text" id="f-wf-name" class="wf-input" maxlength="150" placeholder="e.g. Procurement Note Standard Workflow">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-4">');
    sys.htp.p('          <label class="wf-label" for="f-wf-version">Version No <span class="wf-req">*</span></label>');
    sys.htp.p('          <input type="number" id="f-wf-version" class="wf-input" min="1" step="1" value="1">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-4">');
    sys.htp.p('          <label class="wf-label" for="f-wf-priority">Priority No <span class="wf-req">*</span></label>');
    sys.htp.p('          <input type="number" id="f-wf-priority" class="wf-input" min="1" step="1" value="100">');
    sys.htp.p('          <span class="wf-help">Lower wins on equal specificity.</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-4">');
    sys.htp.p('          <label class="wf-label">Specificity Score</label>');
    sys.htp.p('          <div><span id="f-wf-spec-badge" class="wf-badge wf-badge-indigo">Global 0 / 4</span></div>');
    sys.htp.p('          <span class="wf-help">Higher specificity matches first.</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-eff-from">Effective From <span class="wf-req">*</span></label>');
    sys.htp.p('          <input type="date" id="f-wf-eff-from" class="wf-input">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-eff-to">Effective To</label>');
    sys.htp.p('          <input type="date" id="f-wf-eff-to" class="wf-input">');
    sys.htp.p('          <span class="wf-help">Leave blank for open-ended validity.</span>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    -- Drawer Section 2: Organizational Scope
    sys.htp.p('    <div class="wf-section">');
    sys.htp.p('      <div class="wf-section-hd">');
    sys.htp.p('        <h3 class="wf-section-title"><span class="fa fa-building-o"></span> Organizational Scope (Optional)</h3>');
    sys.htp.p('        <button type="button" id="f-wf-clear-scope" class="wf-btn wf-btn-sm wf-btn-ghost">Clear to Global</button>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="wf-form-grid">');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-company-id">Company</label>');
    sys.htp.p('          <select id="f-wf-company-id" class="wf-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-company-code">Company Code Label</label>');
    sys.htp.p('          <input type="text" id="f-wf-company-code" class="wf-input" maxlength="30" placeholder="Optional display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-unit-id">Unit / Branch</label>');
    sys.htp.p('          <select id="f-wf-unit-id" class="wf-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-unit-code">Unit Code Label</label>');
    sys.htp.p('          <input type="text" id="f-wf-unit-code" class="wf-input" maxlength="30" placeholder="Optional display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-location-id">Location</label>');
    sys.htp.p('          <select id="f-wf-location-id" class="wf-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-location-code">Location Code Label</label>');
    sys.htp.p('          <input type="text" id="f-wf-location-code" class="wf-input" maxlength="30" placeholder="Optional display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-dept-id">Department</label>');
    sys.htp.p('          <select id="f-wf-dept-id" class="wf-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="wf-field wf-span-6">');
    sys.htp.p('          <label class="wf-label" for="f-wf-dept-code">Department Code Label</label>');
    sys.htp.p('          <input type="text" id="f-wf-dept-code" class="wf-input" maxlength="200" placeholder="Optional display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="wf-spec-bar">');
    sys.htp.p('        <span class="wf-label">Active Scope Dimensions</span>');
    sys.htp.p('        <div class="wf-spec-chips" id="f-wf-spec-chips">');
    sys.htp.p('          <span class="wf-spec-chip" data-dim="co">Company +1</span>');
    sys.htp.p('          <span class="wf-spec-chip" data-dim="unit">Unit +1</span>');
    sys.htp.p('          <span class="wf-spec-chip" data-dim="loc">Location +1</span>');
    sys.htp.p('          <span class="wf-spec-chip" data-dim="dept">Department +1</span>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    -- Drawer Section 3: Linked Steps and Approval Policies (visible in Edit mode)
    sys.htp.p('    <div id="wf-linked-section" class="wf-section" style="display:none;">');
    sys.htp.p('      <div class="wf-section-hd">');
    sys.htp.p('        <h3 class="wf-section-title"><span class="fa fa-link"></span> Linked Steps and Approval Policies</h3>');
    sys.htp.p('        <span id="wf-linked-counts" class="wf-badge wf-badge-slate"></span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div id="wf-linked-body" class="wf-linked-list"></div>');
    sys.htp.p('    </div>');

    sys.htp.p('  </div>');

    sys.htp.p('  <div class="wf-drawer-ft">');
    sys.htp.p('    <span id="wf-drawer-meta" class="wf-help"></span>');
    sys.htp.p('    <div class="wf-btn-group">');
    sys.htp.p('      <button type="button" id="wf-btn-cancel" class="wf-btn">Cancel</button>');
    sys.htp.p('      <button type="button" id="wf-btn-save" class="wf-btn wf-btn-primary"><span class="fa fa-save"></span> Save Workflow</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');

    sys.htp.p('</aside>');
    sys.htp.p('</div>');
end;
