-- =============================================================================
-- Page 103 - Items and Item Experts Studio (DF_ITEM + DF_ITEM_EXPERT)
-- Paste into: Page 103 -> Region (Type: PL/SQL Dynamic Content) -> Source
-- Template:   Blank with Attributes
-- Requires:
--   1. DB Objects: 18_item_expert_api.sql (V_DF_ITEM_ADMIN, V_DF_ITEM_EXPERT_ADMIN, PKG_DF_ITEM_EXPERT_API)
--   2. CSS:        p103_items_experts.css
--   3. JS Global:  p103_items_experts_global.js
--   4. JS Init:    p103_items_experts_init.js
--   5. AJAX:       p103_items_experts_ajax.sql (7 Ajax Callbacks)
--
-- Separation of concerns:
--   - Zero inline CSS styles for layout/theme; zero inline JavaScript handlers.
--   - Streams bootstrap JSON via PKG_DF_ITEM_EXPERT_API.EMIT_CLOB for instant load.
-- =============================================================================

declare
    l_total_items       number := 0;
    l_active_items      number := 0;
    l_uncovered_items   number := 0;
    l_current_experts   number := 0;
    l_primary_experts   number := 0;
    l_non_curr_experts  number := 0;
    l_json_clob         clob;
begin
    select count(*),
           count(case when active_yn = 'Y' then 1 end),
           count(case when active_yn = 'Y' and current_expert_count = 0 then 1 end)
      into l_total_items, l_active_items, l_uncovered_items
      from v_df_item_admin;

    select count(case when effective_status = 'CURRENT' then 1 end),
           count(case when effective_status = 'CURRENT' and primary_yn = 'Y' then 1 end),
           count(case when effective_status <> 'CURRENT' then 1 end)
      into l_current_experts, l_primary_experts, l_non_curr_experts
      from v_df_item_expert_admin;

    l_json_clob := pkg_df_item_expert_api.get_page_bootstrap_json;

    sys.htp.p('<div id="df-ie-root" data-page="103">');

    -- Embedded JSON bootstrap payload (parsed by DFItemsExpertsPage.init)
    sys.htp.p('<script type="application/json" id="df-ie-init-data">');
    pkg_df_item_expert_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Page Feedback Alert
    sys.htp.p('<div id="ie-page-alert" class="ie-alert" role="alert"></div>');

    -- Header Bar
    sys.htp.p('<div class="ie-header">');
    sys.htp.p('  <div class="ie-title-wrap">');
    sys.htp.p('    <div class="ie-title-row">');
    sys.htp.p('      <h1 class="ie-title">Items &amp; Item Experts</h1>');
    sys.htp.p('      <span class="ie-badge ie-badge-cyan"><span class="fa fa-cubes"></span> DF_ITEM</span>');
    sys.htp.p('      <span class="ie-badge ie-badge-indigo"><span class="fa fa-user-check"></span> DF_ITEM_EXPERT</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <p class="ie-subtitle">Manage procurement items and scope-based primary/backup technical experts per Company, Unit, and Location.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-actions">');
    sys.htp.p('    <button type="button" id="ie-btn-toggle-sim" class="ie-btn ie-btn-indigo-soft"><span class="fa fa-crosshairs"></span> Test Expert Match</button>');
    sys.htp.p('    <a id="ie-link-p113" href="#" class="ie-btn"><span class="fa fa-play-circle"></span> Route Preview</a>');
    sys.htp.p('    <button type="button" id="ie-btn-refresh" class="ie-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <button type="button" id="ie-btn-new-expert" class="ie-btn ie-btn-indigo"><span class="fa fa-user-plus"></span> Assign Expert</button>');
    sys.htp.p('    <button type="button" id="ie-btn-new-item" class="ie-btn ie-btn-primary"><span class="fa fa-plus"></span> New Item</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- KPI Summary Strip (server-rendered for instant first paint, updated via JS)
    sys.htp.p('<div class="ie-kpi-grid">');
    sys.htp.p('  <div class="ie-kpi clickable" id="ie-kpi-card-items" title="Show all items">');
    sys.htp.p('    <div>');
    sys.htp.p('      <div class="ie-kpi-label">Procurement Items</div>');
    sys.htp.p('      <div id="ie-kpi-total-items" class="ie-kpi-val">' || l_total_items || '</div>');
    sys.htp.p('      <div id="ie-kpi-active-items-sub" class="ie-kpi-sub">' || l_active_items || ' active items</div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="ie-kpi-icon ie-kpi-icon-blue"><span class="fa fa-cubes"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-kpi clickable" id="ie-kpi-card-experts" title="View all current experts in Directory">');
    sys.htp.p('    <div>');
    sys.htp.p('      <div class="ie-kpi-label">Active Experts</div>');
    sys.htp.p('      <div id="ie-kpi-curr-experts" class="ie-kpi-val ie-kpi-val-emerald">' || l_current_experts || '</div>');
    sys.htp.p('      <div id="ie-kpi-primary-sub" class="ie-kpi-sub">' || l_primary_experts || ' primary assignments</div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="ie-kpi-icon ie-kpi-icon-emerald"><span class="fa fa-user-check"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-kpi clickable" id="ie-kpi-card-uncovered" title="Filter active items missing an active expert">');
    sys.htp.p('    <div>');
    sys.htp.p('      <div class="ie-kpi-label">Uncovered Active Items</div>');
    sys.htp.p('      <div id="ie-kpi-uncovered" class="ie-kpi-val ie-kpi-val-amber">' || l_uncovered_items || '</div>');
    sys.htp.p('      <div class="ie-kpi-sub">Click to filter missing experts</div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="ie-kpi-icon ie-kpi-icon-amber"><span class="fa fa-exclamation-triangle"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-kpi clickable" id="ie-kpi-card-noncurr" title="View inactive, future, or expired expert assignments">');
    sys.htp.p('    <div>');
    sys.htp.p('      <div class="ie-kpi-label">Inactive / Scheduled / Expired</div>');
    sys.htp.p('      <div id="ie-kpi-noncurr" class="ie-kpi-val ie-kpi-val-indigo">' || l_non_curr_experts || '</div>');
    sys.htp.p('      <div class="ie-kpi-sub">Non-current expert rows</div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="ie-kpi-icon ie-kpi-icon-indigo"><span class="fa fa-calendar-o"></span></div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Collapsible Live Item Expert Resolution Simulator (mirrors PKG_DF_ACTOR.GET_ITEM_EXPERT)
    sys.htp.p('<div id="ie-sim-panel" class="ie-sim-panel">');
    sys.htp.p('  <div class="ie-sim-hd">');
    sys.htp.p('    <h2 class="ie-sim-title"><span class="fa fa-crosshairs"></span> Live Item Expert Resolver (Specificity -&gt; Primary -&gt; Priority -&gt; Effective Date)</h2>');
    sys.htp.p('    <button type="button" id="ie-sim-reset" class="ie-btn ie-btn-sm ie-btn-ghost">Reset</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-sim-bd">');
    sys.htp.p('    <div class="ie-sim-grid">');
    sys.htp.p('      <div class="ie-field"><label class="ie-label" for="sim-item-id">Primary Item</label><select id="sim-item-id" class="ie-select"></select></div>');
    sys.htp.p('      <div class="ie-field"><label class="ie-label" for="sim-company-id">Company</label><select id="sim-company-id" class="ie-select"></select></div>');
    sys.htp.p('      <div class="ie-field"><label class="ie-label" for="sim-unit-id">Unit / Branch</label><select id="sim-unit-id" class="ie-select"></select></div>');
    sys.htp.p('      <div class="ie-field"><label class="ie-label" for="sim-location-id">Location</label><select id="sim-location-id" class="ie-select"></select></div>');
    sys.htp.p('      <div class="ie-field"><label class="ie-label" for="sim-date">As-Of Date</label><input type="date" id="sim-date" class="ie-input"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="ie-sim-result" class="ie-sim-result">Select an Item and optional Company/Unit/Location to preview which active Item Expert will be assigned at submission time.</div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Mode Switcher Bar (Split Studio vs All Experts Directory)
    sys.htp.p('<div class="ie-tabs-bar">');
    sys.htp.p('  <div class="ie-tabs" id="ie-mode-tabs">');
    sys.htp.p('    <button type="button" class="ie-tab-btn active" data-tab="studio"><span class="fa fa-columns"></span> Items &amp; Experts Studio <span id="ie-tab-cnt-items" class="ie-tab-count">' || l_total_items || '</span></button>');
    sys.htp.p('    <button type="button" class="ie-tab-btn" data-tab="directory"><span class="fa fa-table"></span> All Experts Directory <span id="ie-tab-cnt-experts" class="ie-tab-count">' || (l_current_experts + l_non_curr_experts) || '</span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-tabs-hint"><span class="fa fa-info-circle"></span> Resolution order: Highest Scope Specificity (0-3) -&gt; Primary (Y) -&gt; Lowest Priority No -&gt; Newest Effective Date</div>');
    sys.htp.p('</div>');

    -- =========================================================================
    -- TAB 1: SPLIT MASTER-DETAIL STUDIO
    -- =========================================================================
    sys.htp.p('<div id="ie-tab-studio" class="ie-split">');

    -- Left Pane: Item Master Catalog
    sys.htp.p('  <section class="ie-pane">');
    sys.htp.p('    <div class="ie-pane-hd">');
    sys.htp.p('      <div class="ie-pane-hd-row">');
    sys.htp.p('        <h2 class="ie-pane-title"><span class="fa fa-cubes"></span> Item Catalog</h2>');
    sys.htp.p('        <span id="ie-item-count-lbl" class="ie-help">' || l_total_items || ' items</span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ie-search-box">');
    sys.htp.p('        <span class="fa fa-search"></span>');
    sys.htp.p('        <input type="text" id="ie-item-q" class="ie-input" placeholder="Search item code, name, category, expert..." autocomplete="off">');
    sys.htp.p('      </div>');
    sys.htp.p('      <select id="ie-item-cat-filter" class="ie-select" aria-label="Filter items by category"></select>');
    sys.htp.p('      <div class="ie-pills" id="ie-item-status-pills">');
    sys.htp.p('        <button type="button" class="ie-pill-btn active" data-filter="ALL">All</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-filter="ACTIVE">Active</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-filter="UNCOVERED">No Expert</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-filter="INACTIVE">Inactive</button>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="ie-item-list" class="ie-item-list"></div>');
    sys.htp.p('  </section>');

    -- Right Pane: Selected Item Detail & Ranked Expert Assignments
    sys.htp.p('  <section class="ie-pane" id="ie-detail-pane">');
    sys.htp.p('    <div id="ie-detail-content"></div>');
    sys.htp.p('  </section>');

    sys.htp.p('</div>');

    -- =========================================================================
    -- TAB 2: ALL EXPERTS DIRECTORY (CROSS-ITEM MATRIX)
    -- =========================================================================
    sys.htp.p('<div id="ie-tab-directory" class="ie-pane" style="display:none;">');
    sys.htp.p('  <div class="ie-dir-toolbar">');
    sys.htp.p('    <div class="ie-dir-filters">');
    sys.htp.p('      <div class="ie-search-box" style="max-width:280px;">');
    sys.htp.p('        <span class="fa fa-search"></span>');
    sys.htp.p('        <input type="text" id="ie-dir-q" class="ie-input" placeholder="Search employee, EMP_ID, item, scope..." autocomplete="off">');
    sys.htp.p('      </div>');
    sys.htp.p('      <select id="ie-dir-item" class="ie-select ie-select-auto" aria-label="Filter by item"></select>');
    sys.htp.p('      <select id="ie-dir-loc" class="ie-select ie-select-auto" aria-label="Filter by location"></select>');
    sys.htp.p('      <select id="ie-dir-tier" class="ie-select ie-select-auto" aria-label="Filter by role tier">');
    sys.htp.p('        <option value="ALL">All Tiers (Primary &amp; Backup)</option>');
    sys.htp.p('        <option value="Y">Primary Only</option>');
    sys.htp.p('        <option value="N">Backup Only</option>');
    sys.htp.p('      </select>');
    sys.htp.p('      <div class="ie-pills" id="ie-dir-status-pills">');
    sys.htp.p('        <button type="button" class="ie-pill-btn active" data-status="ALL">All</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-status="CURRENT">Current</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-status="FUTURE">Future</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-status="EXPIRED">Expired</button>');
    sys.htp.p('        <button type="button" class="ie-pill-btn" data-status="INACTIVE">Inactive</button>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <span id="ie-dir-count" class="ie-help"></span>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="ie-dir-table-wrap" class="ie-table-scroll"></div>');
    sys.htp.p('</div>');

    -- =========================================================================
    -- SLIDE-OVER BACKDROP + DRAWER A: CREATE / EDIT ITEM (DF_ITEM)
    -- =========================================================================
    sys.htp.p('<div id="ie-backdrop" class="ie-backdrop"></div>');

    sys.htp.p('<aside id="ie-item-drawer" class="ie-drawer" aria-hidden="true">');
    sys.htp.p('  <div class="ie-drawer-hd">');
    sys.htp.p('    <div>');
    sys.htp.p('      <h2 id="ie-item-drawer-title" class="ie-drawer-title">New Procurement Item</h2>');
    sys.htp.p('      <p id="ie-item-drawer-sub" class="ie-drawer-sub">Define item code, name, category, and optional default organization scope.</p>');
    sys.htp.p('    </div>');
    sys.htp.p('    <button type="button" id="ie-item-drawer-close" class="ie-btn ie-btn-icon ie-btn-ghost" title="Close"><span class="fa fa-times"></span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-drawer-bd">');
    sys.htp.p('    <div id="ie-item-drawer-alert" class="ie-alert" role="alert"></div>');
    sys.htp.p('    <div id="ie-item-lock-notice" class="ie-alert ie-alert-info"></div>');

    sys.htp.p('    <div class="ie-section">');
    sys.htp.p('      <div class="ie-section-hd">');
    sys.htp.p('        <h3 class="ie-section-title"><span class="fa fa-cube"></span> Item Identity</h3>');
    sys.htp.p('        <label class="ie-switch" title="Active items appear in Procurement Note LOVs">');
    sys.htp.p('          <input type="checkbox" id="f-item-active" checked>');
    sys.htp.p('          <span class="ie-switch-track"></span>');
    sys.htp.p('          <span id="f-item-active-lbl">Active</span>');
    sys.htp.p('        </label>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ie-form-grid">');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-code">Item Code <span class="ie-req">*</span></label>');
    sys.htp.p('          <input type="text" id="f-item-code" class="ie-input" maxlength="60" placeholder="e.g. IT_LAPTOP or ELEC_MOTOR" autocomplete="off">');
    sys.htp.p('          <span class="ie-help">Uppercase unique code (locked once used in purchases).</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-cat-preset">Existing Category</label>');
    sys.htp.p('          <select id="f-item-cat-preset" class="ie-select"></select>');
    sys.htp.p('          <span class="ie-help">Pick an existing category or enter ID/Code below.</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-12">');
    sys.htp.p('          <label class="ie-label" for="f-item-name">Item Name <span class="ie-req">*</span></label>');
    sys.htp.p('          <input type="text" id="f-item-name" class="ie-input" maxlength="200" placeholder="e.g. IT Equipment / Electrical Spares / Lab Machinery">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-cat-id">Category ID (Optional)</label>');
    sys.htp.p('          <input type="number" id="f-item-cat-id" class="ie-input" min="1" step="1" placeholder="Numeric category ID">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-cat-code">Category Code Label</label>');
    sys.htp.p('          <input type="text" id="f-item-cat-code" class="ie-input" maxlength="60" placeholder="e.g. IT, ELECTRICAL, CIVIL">');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    sys.htp.p('    <div class="ie-section">');
    sys.htp.p('      <div class="ie-section-hd">');
    sys.htp.p('        <h3 class="ie-section-title"><span class="fa fa-building-o"></span> Default Organization Ownership (Optional)</h3>');
    sys.htp.p('        <button type="button" id="f-item-clear-org" class="ie-btn ie-btn-sm ie-btn-ghost">Clear Scope</button>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ie-form-grid">');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-company-id">Company</label>');
    sys.htp.p('          <select id="f-item-company-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-company-code">Company Code Label</label>');
    sys.htp.p('          <input type="text" id="f-item-company-code" class="ie-input" maxlength="30" placeholder="Display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-unit-id">Unit / Branch</label>');
    sys.htp.p('          <select id="f-item-unit-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-unit-code">Unit Code Label</label>');
    sys.htp.p('          <input type="text" id="f-item-unit-code" class="ie-input" maxlength="30" placeholder="Display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-dept-id">Owning Department</label>');
    sys.htp.p('          <select id="f-item-dept-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-item-dept-code">Department Code Label</label>');
    sys.htp.p('          <input type="text" id="f-item-dept-code" class="ie-input" maxlength="200" placeholder="Display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-drawer-ft">');
    sys.htp.p('    <span id="ie-item-drawer-meta" class="ie-help"></span>');
    sys.htp.p('    <div class="ie-btn-group">');
    sys.htp.p('      <button type="button" id="ie-item-btn-cancel" class="ie-btn">Cancel</button>');
    sys.htp.p('      <button type="button" id="ie-item-btn-save" class="ie-btn ie-btn-primary"><span class="fa fa-save"></span> Save Item</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</aside>');

    -- =========================================================================
    -- DRAWER B: CREATE / EDIT ITEM EXPERT (DF_ITEM_EXPERT)
    -- =========================================================================
    sys.htp.p('<aside id="ie-expert-drawer" class="ie-drawer" aria-hidden="true">');
    sys.htp.p('  <div class="ie-drawer-hd">');
    sys.htp.p('    <div>');
    sys.htp.p('      <h2 id="ie-ex-drawer-title" class="ie-drawer-title">Assign Item Expert</h2>');
    sys.htp.p('      <p id="ie-ex-drawer-sub" class="ie-drawer-sub">Assign an active HR employee as Primary or Backup technical expert for an item and scope.</p>');
    sys.htp.p('    </div>');
    sys.htp.p('    <button type="button" id="ie-ex-drawer-close" class="ie-btn ie-btn-icon ie-btn-ghost" title="Close"><span class="fa fa-times"></span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-drawer-bd">');
    sys.htp.p('    <div id="ie-ex-drawer-alert" class="ie-alert" role="alert"></div>');

    sys.htp.p('    <div class="ie-section">');
    sys.htp.p('      <div class="ie-section-hd">');
    sys.htp.p('        <h3 class="ie-section-title"><span class="fa fa-user-check"></span> Expert Assignment</h3>');
    sys.htp.p('        <label class="ie-switch" title="Active expert assignment">');
    sys.htp.p('          <input type="checkbox" id="f-ex-active" checked>');
    sys.htp.p('          <span class="ie-switch-track"></span>');
    sys.htp.p('          <span id="f-ex-active-lbl">Active</span>');
    sys.htp.p('        </label>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ie-form-grid">');
    sys.htp.p('        <div class="ie-field ie-span-12">');
    sys.htp.p('          <label class="ie-label" for="f-ex-item-id">Procurement Item <span class="ie-req">*</span></label>');
    sys.htp.p('          <select id="f-ex-item-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-12">');
    sys.htp.p('          <label class="ie-label" for="f-ex-emp-search">Expert Employee (Active EMPLOYEES) <span class="ie-req">*</span></label>');
    sys.htp.p('          <div class="ie-emp-picker">');
    sys.htp.p('            <div id="f-ex-emp-selected" class="ie-emp-selected"></div>');
    sys.htp.p('            <div class="ie-search-box">');
    sys.htp.p('              <span class="fa fa-search"></span>');
    sys.htp.p('              <input type="text" id="f-ex-emp-search" class="ie-input" placeholder="Type EMP_ID, name, or email to search active employees..." autocomplete="off">');
    sys.htp.p('            </div>');
    sys.htp.p('            <div id="f-ex-emp-dropdown" class="ie-emp-dropdown"></div>');
    sys.htp.p('          </div>');
    sys.htp.p('          <input type="hidden" id="f-ex-emp-id">');
    sys.htp.p('          <span class="ie-help">Must match an active employee in EMPLOYEES (STATUS = 1).</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-8">');
    sys.htp.p('          <label class="ie-label">Expert Tier <span class="ie-req">*</span></label>');
    sys.htp.p('          <div class="ie-seg">');
    sys.htp.p('            <button type="button" id="f-ex-tier-primary" class="ie-seg-btn active-primary" data-primary="Y"><span class="fa fa-star"></span> Primary Expert</button>');
    sys.htp.p('            <button type="button" id="f-ex-tier-backup" class="ie-seg-btn" data-primary="N"><span class="fa fa-shield"></span> Backup Expert</button>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-4">');
    sys.htp.p('          <label class="ie-label" for="f-ex-priority">Priority No <span class="ie-req">*</span></label>');
    sys.htp.p('          <input type="number" id="f-ex-priority" class="ie-input" min="1" step="1" value="100">');
    sys.htp.p('          <span class="ie-help">Lower wins ties.</span>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-eff-from">Effective From <span class="ie-req">*</span></label>');
    sys.htp.p('          <input type="date" id="f-ex-eff-from" class="ie-input">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-eff-to">Effective To</label>');
    sys.htp.p('          <input type="date" id="f-ex-eff-to" class="ie-input">');
    sys.htp.p('          <span class="ie-help">Leave blank for open-ended.</span>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    sys.htp.p('    <div class="ie-section">');
    sys.htp.p('      <div class="ie-section-hd">');
    sys.htp.p('        <h3 class="ie-section-title"><span class="fa fa-map-marker"></span> Scope Applicability (Company / Unit / Location)</h3>');
    sys.htp.p('        <div class="ie-btn-group">');
    sys.htp.p('          <button type="button" id="f-ex-use-emp-scope" class="ie-btn ie-btn-xs ie-btn-indigo-soft" style="display:none;"><span class="fa fa-magic"></span> Use Employee Scope</button>');
    sys.htp.p('          <button type="button" id="f-ex-clear-scope" class="ie-btn ie-btn-xs ie-btn-ghost">Clear to Global</button>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ie-form-grid">');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-company-id">Company</label>');
    sys.htp.p('          <select id="f-ex-company-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-company-code">Company Code Label</label>');
    sys.htp.p('          <input type="text" id="f-ex-company-code" class="ie-input" maxlength="30" placeholder="Optional display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-unit-id">Unit / Branch</label>');
    sys.htp.p('          <select id="f-ex-unit-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-unit-code">Unit Code Label</label>');
    sys.htp.p('          <input type="text" id="f-ex-unit-code" class="ie-input" maxlength="30" placeholder="Optional display snapshot">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-location-id">Location (e.g. Head Office vs Factory)</label>');
    sys.htp.p('          <select id="f-ex-location-id" class="ie-select"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ie-field ie-span-6">');
    sys.htp.p('          <label class="ie-label" for="f-ex-location-code">Location Code Label</label>');
    sys.htp.p('          <input type="text" id="f-ex-location-code" class="ie-input" maxlength="30" placeholder="e.g. HO, FACTORY">');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ie-spec-bar">');
    sys.htp.p('        <span id="f-ex-spec-badge" class="ie-badge ie-badge-indigo">Global 0 / 3</span>');
    sys.htp.p('        <div class="ie-spec-chips" id="f-ex-spec-chips">');
    sys.htp.p('          <span class="ie-spec-chip" data-dim="co">Company +1</span>');
    sys.htp.p('          <span class="ie-spec-chip" data-dim="unit">Unit +1</span>');
    sys.htp.p('          <span class="ie-spec-chip" data-dim="loc">Location +1</span>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ie-drawer-ft">');
    sys.htp.p('    <span id="ie-ex-drawer-meta" class="ie-help"></span>');
    sys.htp.p('    <div class="ie-btn-group">');
    sys.htp.p('      <button type="button" id="ie-ex-btn-cancel" class="ie-btn">Cancel</button>');
    sys.htp.p('      <button type="button" id="ie-ex-btn-save" class="ie-btn ie-btn-indigo"><span class="fa fa-save"></span> Save Expert</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</aside>');

    sys.htp.p('</div>');
end;
