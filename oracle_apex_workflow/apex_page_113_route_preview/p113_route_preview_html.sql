-- =============================================================================
-- Page 113 - Route Preview and Live Simulator
-- Paste into: Page 113 -> Region (Type: PL/SQL Dynamic Content) -> Source
-- Template:   Blank with Attributes
-- Requires:
--   1. DB Objects: 16_workflow_steps_preview_api.sql (PKG_DF_STEP_PREVIEW_API)
--   2. CSS:        p113_route_preview.css
--   3. JS Global:  p113_route_preview_global.js
--   4. JS Init:    p113_route_preview_init.js
--   5. AJAX:       p113_route_preview_ajax.sql (2 Ajax Callbacks)
-- =============================================================================

declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_step_preview_api.get_p113_bootstrap_json;

    sys.htp.p('<div id="df-rp-root" data-page="113">');

    -- Bootstrap JSON
    sys.htp.p('<script type="application/json" id="df-rp-init-data">');
    pkg_df_step_preview_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Header Bar
    sys.htp.p('<div class="rp-header">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="rp-title-row">');
    sys.htp.p('      <h1 class="rp-title">Route Preview and Live Simulator</h1>');
    sys.htp.p('      <span class="rp-badge rp-badge-emerald"><span class="fa fa-check-circle"></span> Rollback-Safe Engine Test</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <p class="rp-subtitle">Test Head Office, Factory, Company, Item, and Approx. Amount routing using the real PL/SQL engine before going live.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="rp-actions">');
    sys.htp.p('    <a id="rp-link-p109" href="#" class="rp-btn"><span class="fa fa-sitemap"></span> Workflows (109)</a>');
    sys.htp.p('    <a id="rp-link-p111" href="#" class="rp-btn"><span class="fa fa-list-ol"></span> Steps (111)</a>');
    sys.htp.p('    <a id="rp-link-p106" href="#" class="rp-btn"><span class="fa fa-shield"></span> Policies (106)</a>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Two-Column Simulator Layout
    sys.htp.p('<div class="rp-layout">');

    -- Left Column: Scenario / Draft Inputs
    sys.htp.p('  <div class="rp-card">');
    sys.htp.p('    <div class="rp-card-hd">');
    sys.htp.p('      <h2 class="rp-card-title"><span class="fa fa-sliders"></span> Simulation Inputs</h2>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="rp-card-bd">');

    -- Mode Tabs
    sys.htp.p('      <div class="rp-mode-tabs">');
    sys.htp.p('        <button type="button" id="rp-tab-scenario" class="rp-mode-btn active">What-If Scenario</button>');
    sys.htp.p('        <button type="button" id="rp-tab-draft" class="rp-mode-btn">Saved Draft</button>');
    sys.htp.p('      </div>');

    -- Mode B: What-If Scenario Form
    sys.htp.p('      <div id="rp-panel-scenario" class="rp-form-stack">');
    sys.htp.p('        <div class="rp-field">');
    sys.htp.p('          <label class="rp-label" for="rp-type-id">Document Type</label>');
    sys.htp.p('          <select id="rp-type-id" class="rp-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="rp-field">');
    sys.htp.p('          <label class="rp-label" for="rp-creator-search">Applicant / Creator Employee</label>');
    sys.htp.p('          <div class="rp-emp-wrap">');
    sys.htp.p('            <input type="text" id="rp-creator-search" class="rp-input" placeholder="Search employee name or code..." autocomplete="off">');
    sys.htp.p('            <div id="rp-creator-dd" class="rp-emp-dd"></div>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="rp-grid-2">');
    sys.htp.p('          <div class="rp-field"><label class="rp-label" for="rp-company-id">Company</label><select id="rp-company-id" class="rp-select"></select></div>');
    sys.htp.p('          <div class="rp-field"><label class="rp-label" for="rp-location-id">Location (HDO / FAC)</label><select id="rp-location-id" class="rp-select"></select></div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="rp-grid-2">');
    sys.htp.p('          <div class="rp-field"><label class="rp-label" for="rp-unit-id">Unit / Branch</label><select id="rp-unit-id" class="rp-select"></select></div>');
    sys.htp.p('          <div class="rp-field"><label class="rp-label" for="rp-dept-id">Department</label><select id="rp-dept-id" class="rp-select"></select></div>');
    sys.htp.p('        </div>');

    -- Procurement-only fields
    sys.htp.p('        <div id="rp-purchase-fields" class="rp-form-stack">');
    sys.htp.p('          <div class="rp-field"><label class="rp-label" for="rp-item-id">Primary Purchase Item</label><select id="rp-item-id" class="rp-select"></select></div>');
    sys.htp.p('          <div class="rp-field">');
    sys.htp.p('            <label class="rp-label" for="rp-amount">Approx. Amount (BDT)</label>');
    sys.htp.p('            <input type="number" id="rp-amount" class="rp-input" min="0" step="any" value="35000">');
    sys.htp.p('            <div class="rp-presets" id="rp-amount-presets">');
    sys.htp.p('              <button type="button" class="rp-preset-btn" data-amt="8000">8,000</button>');
    sys.htp.p('              <button type="button" class="rp-preset-btn active" data-amt="35000">35,000</button>');
    sys.htp.p('              <button type="button" class="rp-preset-btn" data-amt="150000">150,000</button>');
    sys.htp.p('              <button type="button" class="rp-preset-btn" data-amt="350000">350,000</button>');
    sys.htp.p('              <button type="button" class="rp-preset-btn" data-amt="750000">750,000</button>');
    sys.htp.p('            </div>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');

    -- Mode A: Saved Draft Selector
    sys.htp.p('      <div id="rp-panel-draft" class="rp-form-stack" style="display:none;">');
    sys.htp.p('        <div class="rp-field">');
    sys.htp.p('          <label class="rp-label" for="rp-draft-id">Saved Draft / Returned Document</label>');
    sys.htp.p('          <select id="rp-draft-id" class="rp-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div style="font-size:12px;color:#64748b;">Select any saved DRAFT or RETURNED document to preview the exact route snapshot that will be generated upon submission.</div>');
    sys.htp.p('      </div>');

    sys.htp.p('      <div style="margin-top:16px;">');
    sys.htp.p('        <button type="button" id="rp-btn-run" class="rp-btn rp-btn-primary" style="width:100%;"><span class="fa fa-play"></span> Simulate Approval Route</button>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');

    -- Right Column: Live Resolution Output
    sys.htp.p('  <div class="rp-card">');
    sys.htp.p('    <div class="rp-card-hd">');
    sys.htp.p('      <h2 class="rp-card-title"><span class="fa fa-road"></span> Resolved Approval Route</h2>');
    sys.htp.p('      <label style="font-size:12px;font-weight:600;color:#475569;display:inline-flex;align-items:center;gap:6px;cursor:pointer;">');
    sys.htp.p('        <input type="checkbox" id="rp-show-skipped" checked> Show skipped steps');
    sys.htp.p('      </label>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="rp-card-bd" id="rp-result-body">');
    sys.htp.p('      <div class="rp-empty">Choose your scenario on the left and click <strong>Simulate Approval Route</strong> to inspect workflow selection, actor resolution, delegation, and document numbering.</div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');

    sys.htp.p('</div>');
    sys.htp.p('</div>');
end;
