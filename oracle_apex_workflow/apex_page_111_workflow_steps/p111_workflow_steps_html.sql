-- =============================================================================
-- Page 111 - Workflow Steps and Conditions Studio (DF_WORKFLOW_STEP + DF_WORKFLOW_CONDITION)
-- Paste into: Page 111 -> Region (Type: PL/SQL Dynamic Content) -> Source
-- Template:   Blank with Attributes
-- Page Item:  P111_WORKFLOW_ID (Hidden, Value Protected: Yes, optional link param)
-- Requires:
--   1. DB Objects: 16_workflow_steps_preview_api.sql (PKG_DF_STEP_PREVIEW_API)
--   2. CSS:        p111_workflow_steps.css
--   3. JS Global:  p111_workflow_steps_global.js
--   4. JS Init:    p111_workflow_steps_init.js
--   5. AJAX:       p111_workflow_steps_ajax.sql (3 Ajax Callbacks)
-- =============================================================================

declare
    l_wf_id     number;
    l_json_clob clob;
begin
    begin
        l_wf_id := to_number(v('P111_WORKFLOW_ID'));
    exception
        when others then
            l_wf_id := null;
    end;

    l_json_clob := pkg_df_step_preview_api.get_p111_bootstrap_json(l_wf_id);

    sys.htp.p('<div id="df-wfs-root" data-page="111">');

    -- Bootstrap JSON payload
    sys.htp.p('<script type="application/json" id="df-wfs-init-data">');
    pkg_df_step_preview_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Feedback Banner
    sys.htp.p('<div id="wfs-page-alert" class="wfs-alert" role="alert"></div>');

    -- Header Bar
    sys.htp.p('<div class="wfs-header">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="wfs-title-row">');
    sys.htp.p('      <h1 class="wfs-title">Workflow Steps and Conditions</h1>');
    sys.htp.p('      <span class="wfs-badge wfs-badge-cyan"><span class="fa fa-list-ol"></span> DF_WORKFLOW_STEP</span>');
    sys.htp.p('      <span class="wfs-badge wfs-badge-indigo"><span class="fa fa-filter"></span> DF_WORKFLOW_CONDITION</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <p class="wfs-subtitle">Design ordered approval steps and whitelisted runtime conditions per Company, Head Office, and Factory workflow.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="wfs-actions">');
    sys.htp.p('    <a id="wfs-link-p109" href="#" class="wfs-btn"><span class="fa fa-sitemap"></span> Workflows (109)</a>');
    sys.htp.p('    <a id="wfs-link-p113" href="#" class="wfs-btn wfs-btn-indigo-soft"><span class="fa fa-play-circle"></span> Route Preview (113)</a>');
    sys.htp.p('    <button type="button" id="wfs-btn-save" class="wfs-btn wfs-btn-emerald"><span class="fa fa-save"></span> Save Steps</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Workflow Selector Bar
    sys.htp.p('<div class="wfs-picker-card">');
    sys.htp.p('  <div class="wfs-picker-grid">');
    sys.htp.p('    <div class="wfs-field">');
    sys.htp.p('      <label class="wfs-label" for="wfs-workflow-select">Select Workflow to Configure</label>');
    sys.htp.p('      <select id="wfs-workflow-select" class="wfs-select"></select>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="wfs-actions">');
    sys.htp.p('      <button type="button" id="wfs-btn-tpl-std" class="wfs-btn wfs-btn-sm"><span class="fa fa-magic"></span> Standard Template</button>');
    sys.htp.p('      <button type="button" id="wfs-btn-tpl-pur" class="wfs-btn wfs-btn-sm"><span class="fa fa-shopping-cart"></span> Procurement Template</button>');
    sys.htp.p('      <button type="button" id="wfs-btn-renumber" class="wfs-btn wfs-btn-sm"><span class="fa fa-sort-numeric-asc"></span> Renumber 10,20..</button>');
    sys.htp.p('      <button type="button" id="wfs-btn-add-step" class="wfs-btn wfs-btn-sm wfs-btn-primary"><span class="fa fa-plus"></span> Add Step</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="wfs-wf-meta" class="wfs-meta-strip"></div>');
    sys.htp.p('</div>');

    -- Main Two-Column Studio
    sys.htp.p('<div class="wfs-layout">');

    -- Left Column: Steps + Inline Conditions Designer
    sys.htp.p('  <div class="wfs-card">');
    sys.htp.p('    <div class="wfs-card-hd">');
    sys.htp.p('      <h2 class="wfs-card-title"><span class="fa fa-tasks"></span> Fixed Workflow Steps</h2>');
    sys.htp.p('      <span id="wfs-step-count-badge" class="wfs-badge wfs-badge-slate">0 steps</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="wfs-card-bd">');
    sys.htp.p('      <div id="wfs-step-list" class="wfs-step-list"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');

    -- Right Column: Live Health Check + Linked Approval Policies + Reserved Numbers
    sys.htp.p('  <div class="wfs-side-stack">');

    sys.htp.p('    <div class="wfs-card">');
    sys.htp.p('      <div class="wfs-card-hd">');
    sys.htp.p('        <h2 class="wfs-card-title"><span class="fa fa-heartbeat"></span> Configuration Health</h2>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="wfs-card-bd" id="wfs-health-box"></div>');
    sys.htp.p('    </div>');

    sys.htp.p('    <div class="wfs-card">');
    sys.htp.p('      <div class="wfs-card-hd">');
    sys.htp.p('        <h2 class="wfs-card-title"><span class="fa fa-shield"></span> Linked Approval Policies</h2>');
    sys.htp.p('        <a id="wfs-link-p106" href="#" class="wfs-btn wfs-btn-xs">Open 106</a>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="wfs-card-bd" id="wfs-linked-rules"></div>');
    sys.htp.p('    </div>');

    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    sys.htp.p('</div>');
end;
