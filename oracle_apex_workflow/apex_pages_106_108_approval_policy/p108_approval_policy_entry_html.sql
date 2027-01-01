-- =============================================================================
-- Page 108 - Approval Policy Studio (Entry / Editor)
-- Paste into: Page 108 -> Region (Type: PL/SQL Dynamic Content) -> Source
-- Template:   Blank with Attributes
-- Page Item:  P108_RULE_ID (Hidden, Value Protected = Yes, SSP Checksum Required)
-- Requires:   14_approval_rule_api.sql, approval_policy.css, p108_approval_policy_entry.js
-- =============================================================================

declare
    l_rule_id        number;
    l_rule           df_approval_rule%rowtype;
    l_is_edit        boolean := false;
    l_is_super_admin boolean := (pkg_df_security.is_super_admin = 'Y');
    l_rule_tx_cnt    number := 0;
    l_list_url  varchar2(4000);
    l_wf_url    varchar2(4000);
    l_prev_url  varchar2(4000);
    l_json_clob clob;

    function h(p_v varchar2) return varchar2 is
    begin
        return apex_escape.html(p_v);
    end;

    function ha(p_v varchar2) return varchar2 is
    begin
        return apex_escape.html_attribute(p_v);
    end;
begin
    begin
        l_rule_id := to_number(v('P108_RULE_ID'));
    exception
        when others then
            l_rule_id := null;
    end;

    l_list_url := apex_page.get_url(p_page => 106);
    l_wf_url   := apex_page.get_url(p_page => 109);
    l_prev_url := apex_page.get_url(p_page => 113);

    if l_rule_id is not null then
        begin
            select * into l_rule from df_approval_rule where rule_id = l_rule_id;
            l_is_edit := true;
            select count(*)
              into l_rule_tx_cnt
              from df_document_route dr
              join df_approval_rule_step s on s.rule_step_id = dr.source_id
             where dr.source_type = 'APPROVAL_RULE'
               and s.rule_id = l_rule_id;
        exception
            when no_data_found then
                l_is_edit := false;
        end;
    end if;

    if not l_is_edit then
        l_rule.rule_id        := null;
        l_rule.approval_mode  := 'CUMULATIVE';
        l_rule.min_amount     := 0;
        l_rule.priority_no    := 100;
        l_rule.effective_from := trunc(sysdate);
        l_rule.active_yn      := 'N';
    end if;

    l_json_clob := pkg_df_approval_rule_api.get_editor_bootstrap_json(p_rule_id => l_rule.rule_id);

    sys.htp.p('<div id="df-ap-root" data-page="108">');

    -- Embedded JSON bootstrap data (consumed by p108_approval_policy_entry.js)
    sys.htp.p('<script type="application/json" id="df-ap-init-data">');
    pkg_df_approval_rule_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Sticky Header Bar
    sys.htp.p('<div class="ap-header ap-header-sticky">');
    sys.htp.p('  <div class="ap-title-wrap">');
    sys.htp.p('    <div class="ap-breadcrumb">');
    sys.htp.p('      <a href="' || ha(l_wf_url) || '"><span class="fa fa-sitemap"></span> Workflows (109)</a>');
    sys.htp.p('      <span>/</span>');
    sys.htp.p('      <a href="' || ha(l_list_url) || '">Approval Policies (106)</a>');
    sys.htp.p('      <span>/</span>');
    sys.htp.p('      <span id="ap-crumb-mode">' ||
              case when l_is_edit then 'Policy #' || l_rule.rule_id else 'New Policy' end || '</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="ap-title-row">');
    sys.htp.p('      <h1 class="ap-title" id="ap-editor-heading">' ||
              case when l_is_edit then h(l_rule.rule_name) else 'Create Approval Policy' end || '</h1>');
    sys.htp.p('      <span class="ap-badge ap-badge-cumulative"><span class="fa fa-shield"></span> CUMULATIVE</span>');
    sys.htp.p('      <span class="ap-badge ap-badge-indigo" id="ap-spec-pill">Specificity 0 / 31</span>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ap-actions">');
    sys.htp.p('    <label class="ap-switch" title="Keep Inactive until your ladder is complete">');
    sys.htp.p('      <input type="checkbox" id="f-active-yn"' ||
              case when l_rule.active_yn = 'Y' then ' checked' else '' end || '>');
    sys.htp.p('      <span class="ap-switch-track"></span>');
    sys.htp.p('      <span id="f-active-label">' ||
              case when l_rule.active_yn = 'Y' then 'Active' else 'Inactive (Draft)' end || '</span>');
    sys.htp.p('    </label>');
    sys.htp.p('    <a class="ap-btn" href="' || ha(l_prev_url) || '"><span class="fa fa-play-circle"></span> Preview (113)</a>');
    sys.htp.p('    <a class="ap-btn" href="' || ha(l_list_url) || '">Cancel</a>');
    if l_is_edit and l_is_super_admin then
        sys.htp.p('    <button type="button" id="ap-btn-delete" class="ap-btn ap-btn-danger-soft"' ||
                  case when l_rule_tx_cnt = 0 then '' else ' disabled title="Cannot delete: ' || l_rule_tx_cnt || ' route transaction(s) reference this policy"' end ||
                  '><span class="fa fa-trash-o"></span> Delete Policy</button>');
    end if;
    sys.htp.p('    <button type="button" id="ap-btn-save" class="ap-btn ap-btn-primary"><span class="fa fa-save"></span> Save Policy</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Feedback Banner
    sys.htp.p('<div id="ap-editor-alert" class="ap-alert"></div>');

    -- 2-Column Studio Grid
    sys.htp.p('<div class="ap-studio">');

    -- LEFT COLUMN: Policy Identity, Scope, and Cumulative Ladder
    sys.htp.p('  <div class="ap-col-main">');

    -- Section 1: Policy Identity and Workflow
    sys.htp.p('    <div class="ap-card">');
    sys.htp.p('      <div class="ap-card-hd">');
    sys.htp.p('        <h2 class="ap-card-title"><span class="fa fa-sliders"></span> Policy Identity and Workflow</h2>');
    sys.htp.p('        <span class="ap-badge ap-badge-slate">Mode: Cumulative (Read-Only)</span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ap-card-bd">');
    sys.htp.p('        <div class="ap-form-grid">');
    sys.htp.p('          <div class="ap-field ap-span-12">');
    sys.htp.p('            <label class="ap-label" for="f-rule-name">Policy Name <span class="ap-req">*</span></label>');
    sys.htp.p('            <input type="text" id="f-rule-name" class="ap-input" maxlength="150" placeholder="e.g. Default Procurement Cumulative Authority" value="' || ha(l_rule.rule_name) || '">');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-6">');
    sys.htp.p('            <label class="ap-label" for="f-type-id">Document Type <span class="ap-req">*</span></label>');
    sys.htp.p('            <select id="f-type-id" class="ap-select"></select>');
    sys.htp.p('            <span class="ap-help">Filters available workflows; saved via Workflow selection.</span>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-6">');
    sys.htp.p('            <label class="ap-label" for="f-workflow-id">Workflow <span class="ap-req">*</span></label>');
    sys.htp.p('            <select id="f-workflow-id" class="ap-select"></select>');
    sys.htp.p('            <span class="ap-help">Target workflow for this approval policy.</span>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div id="ap-fixed-steps-box" class="ap-fixed-box" style="display:none;"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    -- Section 2: Applicability, Scope and Effective Window
    sys.htp.p('    <div class="ap-card">');
    sys.htp.p('      <div class="ap-card-hd">');
    sys.htp.p('        <h2 class="ap-card-title"><span class="fa fa-filter"></span> Applicability, Scope and Effective Window</h2>');
    sys.htp.p('        <button type="button" id="ap-toggle-scope" class="ap-btn ap-btn-sm ap-btn-ghost">Collapse</button>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ap-card-bd" id="ap-scope-body">');
    sys.htp.p('        <div class="ap-form-grid">');
    sys.htp.p('          <div class="ap-field ap-span-4">');
    sys.htp.p('            <label class="ap-label" for="f-min-amount">Minimum Amount <span class="ap-req">*</span></label>');
    sys.htp.p('            <input type="number" id="f-min-amount" class="ap-input" min="0" step="any" value="' ||
              nvl(to_char(l_rule.min_amount, 'TM9', 'NLS_NUMERIC_CHARACTERS=''.,'''), '0') || '">');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-4">');
    sys.htp.p('            <label class="ap-label" for="f-max-amount">Maximum Amount</label>');
    sys.htp.p('            <input type="number" id="f-max-amount" class="ap-input" min="0" step="any" placeholder="Blank = No ceiling" value="' ||
              case when l_rule.max_amount is not null
                   then to_char(l_rule.max_amount, 'TM9', 'NLS_NUMERIC_CHARACTERS=''.,''') end || '">');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-4">');
    sys.htp.p('            <label class="ap-label" for="f-priority-no">Priority No <span class="ap-req">*</span></label>');
    sys.htp.p('            <input type="number" id="f-priority-no" class="ap-input" min="1" step="1" value="' || nvl(to_char(l_rule.priority_no), '100') || '">');
    sys.htp.p('            <span class="ap-help">Lower wins when specificity ties.</span>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-6">');
    sys.htp.p('            <label class="ap-label" for="f-effective-from">Effective From <span class="ap-req">*</span></label>');
    sys.htp.p('            <input type="date" id="f-effective-from" class="ap-input" value="' || to_char(l_rule.effective_from, 'YYYY-MM-DD') || '">');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-6">');
    sys.htp.p('            <label class="ap-label" for="f-effective-to">Effective To</label>');
    sys.htp.p('            <input type="date" id="f-effective-to" class="ap-input" value="' || to_char(l_rule.effective_to, 'YYYY-MM-DD') || '">');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-4">');
    sys.htp.p('            <label class="ap-label" for="f-company-id">Company Scope (+4)</label>');
    sys.htp.p('            <select id="f-company-id" class="ap-select"></select>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-4">');
    sys.htp.p('            <label class="ap-label" for="f-location-id">Location Scope (+2)</label>');
    sys.htp.p('            <select id="f-location-id" class="ap-select"></select>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-4">');
    sys.htp.p('            <label class="ap-label" for="f-unit-id">Unit / Branch Scope (+1)</label>');
    sys.htp.p('            <select id="f-unit-id" class="ap-select"></select>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-6">');
    sys.htp.p('            <label class="ap-label" for="f-category-id">Item Category Scope (+8)</label>');
    sys.htp.p('            <select id="f-category-id" class="ap-select"></select>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="ap-field ap-span-6">');
    sys.htp.p('            <label class="ap-label" for="f-item-id">Specific Item Scope (+16)</label>');
    sys.htp.p('            <select id="f-item-id" class="ap-select"></select>');
    sys.htp.p('            <span class="ap-help">Cascades automatically when Item Category is selected.</span>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="ap-spec-bar">');
    sys.htp.p('          <div style="font-size:12px;font-weight:700;color:#334155;">Specificity Weight Breakdown</div>');
    sys.htp.p('          <div class="ap-spec-chips" id="ap-spec-chips">');
    sys.htp.p('            <span class="ap-spec-chip" data-w="item">Item +16</span>');
    sys.htp.p('            <span class="ap-spec-chip" data-w="cat">Category +8</span>');
    sys.htp.p('            <span class="ap-spec-chip" data-w="co">Company +4</span>');
    sys.htp.p('            <span class="ap-spec-chip" data-w="loc">Location +2</span>');
    sys.htp.p('            <span class="ap-spec-chip" data-w="unit">Unit +1</span>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    -- Section 3: Cumulative Approval Ladder Builder
    sys.htp.p('    <div class="ap-card">');
    sys.htp.p('      <div class="ap-card-hd">');
    sys.htp.p('        <h2 class="ap-card-title"><span class="fa fa-list-ol"></span> Cumulative Approval Ladder</h2>');
    sys.htp.p('        <div style="display:flex;flex-wrap:wrap;gap:8px;">');
    sys.htp.p('          <button type="button" id="ap-btn-template" class="ap-btn ap-btn-sm"><span class="fa fa-bolt"></span> Standard Ladder</button>');
    sys.htp.p('          <button type="button" id="ap-btn-renumber" class="ap-btn ap-btn-sm"><span class="fa fa-sort-numeric-asc"></span> Auto-Number</button>');
    sys.htp.p('          <button type="button" id="ap-btn-add-step" class="ap-btn ap-btn-sm ap-btn-primary"><span class="fa fa-plus"></span> Add Step</button>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ap-card-bd">');
    sys.htp.p('        <div id="ap-ladder-health" class="ap-alert" style="margin-bottom:14px;"></div>');
    sys.htp.p('        <div id="ap-step-list" class="ap-step-list"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');

    sys.htp.p('  </div>');

    -- RIGHT STICKY COLUMN: Real-Time Cumulative Route Simulator
    sys.htp.p('  <div class="ap-col-side">');
    sys.htp.p('    <div class="ap-card">');
    sys.htp.p('      <div class="ap-card-hd">');
    sys.htp.p('        <h2 class="ap-card-title"><span class="fa fa-play"></span> Live Route Simulator</h2>');
    sys.htp.p('        <span class="ap-badge ap-badge-cumulative">Real-Time</span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="ap-card-bd">');
    sys.htp.p('        <div class="ap-field">');
    sys.htp.p('          <label class="ap-label" for="f-test-amount">Test Approx. Amount (BDT)</label>');
    sys.htp.p('          <input type="number" id="f-test-amount" class="ap-input" min="0" step="any" value="150000">');
    sys.htp.p('          <div class="ap-sim-presets" id="ap-sim-presets">');
    sys.htp.p('            <button type="button" class="ap-preset-btn" data-amt="10000">10,000</button>');
    sys.htp.p('            <button type="button" class="ap-preset-btn" data-amt="50000">50,000</button>');
    sys.htp.p('            <button type="button" class="ap-preset-btn active" data-amt="150000">150,000</button>');
    sys.htp.p('            <button type="button" class="ap-preset-btn" data-amt="200000">200,000</button>');
    sys.htp.p('            <button type="button" class="ap-preset-btn" data-amt="350000">350,000</button>');
    sys.htp.p('            <button type="button" class="ap-preset-btn" data-amt="500000">500,000</button>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div id="ap-sim-status" style="margin-top:12px;"></div>');
    sys.htp.p('        <div id="ap-sim-timeline" class="ap-timeline"></div>');
    sys.htp.p('        <p class="ap-help" style="margin-top:14px;">');
    sys.htp.p('          Preview reflects cumulative ceiling cutoff (Option B). At runtime, <strong>PKG_DF_RULE.BUILD_ROUTE</strong> also removes duplicate employees and the document creator.');
    sys.htp.p('        </p>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');

    sys.htp.p('</div>');
    sys.htp.p('</div>');
end;
