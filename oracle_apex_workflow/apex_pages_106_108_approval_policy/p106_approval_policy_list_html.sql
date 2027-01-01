-- =============================================================================
-- Page 106 - Approval Policies List
-- Paste into: Page 106 -> Region (Type: PL/SQL Dynamic Content) -> Source
-- Template:   Blank with Attributes
-- Requires:   14_approval_rule_api.sql, approval_policy.css, p106_approval_policy_list.js
-- =============================================================================

declare
    l_total_count    number := 0;
    l_current_count  number := 0;
    l_inactive_count number := 0;
    l_wf_count       number := 0;
    l_is_super_admin boolean := (pkg_df_security.is_super_admin = 'Y');
    l_create_url     varchar2(4000);
    l_wf_url         varchar2(4000);
    l_steps_url      varchar2(4000);
    l_preview_url    varchar2(4000);
    l_edit_url       varchar2(4000);
    l_status_cls     varchar2(40);
    l_amt_label      varchar2(120);
    l_eff_label      varchar2(120);
    l_step_idx       pls_integer;
    l_search_blob    varchar2(4000);

    function h(p_v varchar2) return varchar2 is
    begin
        return apex_escape.html(p_v);
    end;

    function ha(p_v varchar2) return varchar2 is
    begin
        return apex_escape.html_attribute(p_v);
    end;
begin
    select count(*),
           count(case when effective_status = 'CURRENT' then 1 end),
           count(case when effective_status = 'INACTIVE' then 1 end),
           count(distinct case when effective_status = 'CURRENT' then workflow_id end)
      into l_total_count, l_current_count, l_inactive_count, l_wf_count
      from v_df_approval_rule_admin;

    l_create_url := apex_page.get_url(
        p_page        => 108,
        p_clear_cache => '108'
    );
    l_wf_url      := apex_page.get_url(p_page => 109);
    l_steps_url   := apex_page.get_url(p_page => 111);
    l_preview_url := apex_page.get_url(p_page => 113);

    sys.htp.p('<div id="df-ap-root" data-page="106">');

    -- Feedback Banner
    sys.htp.p('<div id="ap-list-alert" class="ap-alert"></div>');

    -- Header Bar
    sys.htp.p('<div class="ap-header">');
    sys.htp.p('  <div class="ap-title-wrap">');
    sys.htp.p('    <div class="ap-title-row">');
    sys.htp.p('      <h1 class="ap-title">Approval Policies</h1>');
    sys.htp.p('      <span class="ap-badge ap-badge-cumulative"><span class="fa fa-shield"></span> Cumulative Engine</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <p class="ap-subtitle">Manage amount-tiered authority ladders, organizational scopes, and effective windows for workflows.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ap-actions">');
    sys.htp.p('    <a class="ap-btn" href="' || ha(l_wf_url) || '"><span class="fa fa-sitemap"></span> Workflows (109)</a>');
    sys.htp.p('    <a class="ap-btn" href="' || ha(l_steps_url) || '"><span class="fa fa-list-ol"></span> Steps (111)</a>');
    sys.htp.p('    <a class="ap-btn" href="' || ha(l_preview_url) || '"><span class="fa fa-play-circle"></span> Preview (113)</a>');
    sys.htp.p('    <button type="button" class="ap-btn" onclick="window.location.reload()"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <a class="ap-btn ap-btn-primary" href="' || ha(l_create_url) || '"><span class="fa fa-plus"></span> New Approval Policy</a>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- KPI Summary Strip
    sys.htp.p('<div class="ap-kpi-grid">');
    sys.htp.p('  <div class="ap-kpi"><div><div class="ap-kpi-label">Total Policies</div><div class="ap-kpi-val">' || l_total_count || '</div></div>' ||
              '<div class="ap-kpi-icon" style="background:#eff6ff;color:#2563eb;"><span class="fa fa-sliders"></span></div></div>');
    sys.htp.p('  <div class="ap-kpi"><div><div class="ap-kpi-label">Current Active</div><div class="ap-kpi-val" style="color:#059669;">' || l_current_count || '</div></div>' ||
              '<div class="ap-kpi-icon" style="background:#ecfdf5;color:#059669;"><span class="fa fa-check-circle"></span></div></div>');
    sys.htp.p('  <div class="ap-kpi"><div><div class="ap-kpi-label">Inactive / Draft</div><div class="ap-kpi-val" style="color:#475569;">' || l_inactive_count || '</div></div>' ||
              '<div class="ap-kpi-icon" style="background:#f1f5f9;color:#475569;"><span class="fa fa-clock-o"></span></div></div>');
    sys.htp.p('  <div class="ap-kpi"><div><div class="ap-kpi-label">Workflows Covered</div><div class="ap-kpi-val" style="color:#4f46e5;">' || l_wf_count || '</div></div>' ||
              '<div class="ap-kpi-icon" style="background:#eef2ff;color:#4f46e5;"><span class="fa fa-sitemap"></span></div></div>');
    sys.htp.p('</div>');

    -- Search, Filter and View Switch Toolbar
    sys.htp.p('<div class="ap-toolbar">');
    sys.htp.p('  <div class="ap-toolbar-left" style="flex:1;">');
    sys.htp.p('    <div class="ap-search-box">');
    sys.htp.p('      <span class="fa fa-search"></span>');
    sys.htp.p('      <input type="text" id="ap-filter-q" class="ap-input" placeholder="Search policy name, workflow, item, scope..." autocomplete="off">');
    sys.htp.p('    </div>');
    sys.htp.p('    <select id="ap-filter-type" class="ap-select" style="width:auto;min-width:190px;">');
    sys.htp.p('      <option value="">All Document Types</option>');
    for dt in (select distinct type_id, type_name from v_df_approval_rule_admin order by type_name) loop
        sys.htp.p('      <option value="' || dt.type_id || '">' || h(dt.type_name) || '</option>');
    end loop;
    sys.htp.p('    </select>');
    sys.htp.p('    <div class="ap-pills" id="ap-status-pills">');
    sys.htp.p('      <button type="button" class="ap-pill-btn active" data-status="ALL">All</button>');
    sys.htp.p('      <button type="button" class="ap-pill-btn" data-status="CURRENT">Current</button>');
    sys.htp.p('      <button type="button" class="ap-pill-btn" data-status="INACTIVE">Inactive</button>');
    sys.htp.p('      <button type="button" class="ap-pill-btn" data-status="FUTURE">Future</button>');
    sys.htp.p('      <button type="button" class="ap-pill-btn" data-status="EXPIRED">Expired</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="ap-toolbar-right">');
    sys.htp.p('    <span id="ap-result-count" style="font-size:12px;font-weight:600;color:#64748b;">' || l_total_count || ' policies</span>');
    sys.htp.p('    <div class="ap-pills" id="ap-view-pills">');
    sys.htp.p('      <button type="button" class="ap-pill-btn active" data-view="cards"><span class="fa fa-th-large"></span> Cards</button>');
    sys.htp.p('      <button type="button" class="ap-pill-btn" data-view="table"><span class="fa fa-list"></span> Table</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    if l_total_count = 0 then
        sys.htp.p('<div class="ap-empty">');
        sys.htp.p('  <span class="fa fa-shield" style="font-size:34px;color:#94a3b8;"></span>');
        sys.htp.p('  <h3>No approval policies configured yet</h3>');
        sys.htp.p('  <p>Create your first cumulative approval rule to define amount-based approval ceilings for a workflow.</p>');
        sys.htp.p('  <a class="ap-btn ap-btn-primary" href="' || ha(l_create_url) || '"><span class="fa fa-plus"></span> Create First Approval Policy</a>');
        sys.htp.p('</div>');
    else
        -- Cards View
        sys.htp.p('<div id="ap-cards-view" class="ap-card-grid">');
        for r in (
            select *
              from v_df_approval_rule_admin
             order by case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      type_name,
                      scope_specificity desc,
                      priority_no,
                      rule_id
        ) loop
            l_edit_url := apex_page.get_url(
                p_page        => 108,
                p_clear_cache => '108',
                p_items       => 'P108_RULE_ID',
                p_values      => to_char(r.rule_id)
            );
            l_status_cls := case r.effective_status
                when 'CURRENT'  then 'ap-badge-current'
                when 'FUTURE'   then 'ap-badge-future'
                when 'EXPIRED'  then 'ap-badge-expired'
                else 'ap-badge-inactive'
            end;
            l_amt_label := pkg_df_approval_rule_api.fmt_amount(r.min_amount) || ' - ' ||
                           case when r.max_amount is null then 'Unlimited'
                                else pkg_df_approval_rule_api.fmt_amount(r.max_amount) end;
            l_eff_label := to_char(r.effective_from, 'DD-Mon-YYYY') || ' to ' ||
                           case when r.effective_to is null then 'Open-ended'
                                else to_char(r.effective_to, 'DD-Mon-YYYY') end;
            l_search_blob := lower(
                r.rule_name || ' ' || r.type_name || ' ' || r.type_code || ' ' ||
                r.workflow_name || ' ' || r.workflow_code || ' ' ||
                r.scope_summary || ' ' || nvl(r.item_name, '') || ' ' || nvl(r.item_code, '')
            );

            sys.htp.p('<div class="ap-policy-card ap-filterable" data-status="' || ha(r.effective_status) ||
                      '" data-type="' || r.type_id || '" data-search="' || ha(l_search_blob) || '">');

            sys.htp.p('  <div class="ap-policy-top">');
            sys.htp.p('    <div>');
            sys.htp.p('      <div class="ap-meta-row">');
            sys.htp.p('        <span class="ap-badge ap-badge-indigo">' || h(r.type_name) || '</span>');
            sys.htp.p('        <span class="ap-badge ap-badge-slate">' || h(r.workflow_name) || ' v' || r.version_no || '</span>');
            sys.htp.p('        <span class="ap-badge ap-badge-cumulative">' || h(r.approval_mode) || '</span>');
            sys.htp.p('      </div>');
            sys.htp.p('      <a class="ap-policy-name" href="' || ha(l_edit_url) || '">' || h(r.rule_name) || '</a>');
            sys.htp.p('    </div>');
            sys.htp.p('    <span class="ap-badge ' || l_status_cls || '">' || h(r.effective_status) || '</span>');
            sys.htp.p('  </div>');

            sys.htp.p('  <div class="ap-meta-row">');
            sys.htp.p('    <span class="ap-badge ap-badge-slate"><span class="fa fa-calculator"></span> Range: ' || h(l_amt_label) || '</span>');
            sys.htp.p('    <span class="ap-badge ap-badge-slate"><span class="fa fa-filter"></span> Scope: ' || h(r.scope_summary) || '</span>');
            sys.htp.p('    <span class="ap-badge ap-badge-slate">Specificity ' || r.scope_specificity || '/31</span>');
            sys.htp.p('    <span class="ap-badge ap-badge-slate">Priority ' || r.priority_no || '</span>');
            sys.htp.p('  </div>');

            -- Mini Cumulative Ladder Strip
            sys.htp.p('  <div class="ap-ladder-strip">');
            l_step_idx := 0;
            for s in (
                select step_no, step_name, actor_type, actor_id, actor_emp_id, approval_limit
                  from df_approval_rule_step
                 where rule_id = r.rule_id
                   and active_yn = 'Y'
                 order by step_no
            ) loop
                l_step_idx := l_step_idx + 1;
                if l_step_idx > 1 then
                    sys.htp.p('    <span class="ap-ladder-arrow fa fa-arrow-right"></span>');
                end if;
                sys.htp.p('    <span class="ap-ladder-chip" title="' ||
                          ha('Step ' || s.step_no || ': ' || pkg_df_approval_rule_api.fmt_actor_label(
                              s.actor_type,
                              case when s.actor_type = 'EMPLOYEE' then coalesce(to_char(s.actor_emp_id), s.actor_id) else s.actor_id end)) || '">');
                sys.htp.p('      <span>' || h(s.step_name) || '</span>');
                sys.htp.p('      <span class="ap-chip-limit">' ||
                          case when s.approval_limit is null then 'Unlimited'
                               else 'Up to ' || pkg_df_approval_rule_api.fmt_amount(s.approval_limit) end ||
                          '</span>');
                sys.htp.p('    </span>');
            end loop;
            if l_step_idx = 0 then
                sys.htp.p('    <span style="font-size:12px;color:#b45309;font-weight:600;"><span class="fa fa-exclamation-triangle"></span> No active approval steps configured yet</span>');
            end if;
            sys.htp.p('  </div>');

            sys.htp.p('  <div class="ap-policy-foot">');
            sys.htp.p('    <span><span class="fa fa-calendar"></span> ' || h(l_eff_label) || ' (' || r.active_step_count || ' active steps)</span>');
            sys.htp.p('    <div style="display:flex;gap:6px;">');
            sys.htp.p('      <a class="ap-btn ap-btn-sm ap-btn-primary" href="' || ha(l_edit_url) || '"><span class="fa fa-pencil"></span> Edit</a>');
            sys.htp.p('      <button type="button" class="ap-btn ap-btn-sm ap-js-clone" data-id="' || r.rule_id || '" data-name="' || ha(r.rule_name) || '"><span class="fa fa-copy"></span> Clone</button>');
            if r.active_yn = 'Y' then
                sys.htp.p('      <button type="button" class="ap-btn ap-btn-sm ap-btn-danger-soft ap-js-toggle" data-id="' || r.rule_id || '" data-target="N" data-name="' || ha(r.rule_name) || '"><span class="fa fa-ban"></span> Deactivate</button>');
            else
                sys.htp.p('      <button type="button" class="ap-btn ap-btn-sm ap-btn-emerald-soft ap-js-toggle" data-id="' || r.rule_id || '" data-target="Y" data-name="' || ha(r.rule_name) || '"><span class="fa fa-check"></span> Activate</button>');
            end if;
            if l_is_super_admin then
                sys.htp.p('      <button type="button" class="ap-btn ap-btn-sm ap-btn-danger-soft ap-js-delete" data-id="' || r.rule_id || '" data-name="' || ha(r.rule_name) || '"' ||
                          case when r.can_delete_yn = 'Y' then '' else ' disabled title="Cannot delete: ' || r.tx_usage_count || ' route transaction(s) reference this policy"' end ||
                          '><span class="fa fa-trash-o"></span> Delete</button>');
            end if;
            sys.htp.p('    </div>');
            sys.htp.p('  </div>');
            sys.htp.p('</div>');
        end loop;
        sys.htp.p('</div>');

        -- Table View (toggled via JS)
        sys.htp.p('<div id="ap-table-view" class="ap-table-wrap" style="display:none;">');
        sys.htp.p('  <table class="ap-table">');
        sys.htp.p('    <thead><tr>');
        sys.htp.p('      <th>Policy Name</th><th>Workflow / Type</th><th>Scope</th><th>Amount Range</th><th>Steps</th><th>Effective</th><th>Status</th><th style="text-align:right;">Actions</th>');
        sys.htp.p('    </tr></thead>');
        sys.htp.p('    <tbody>');
        for r in (
            select *
              from v_df_approval_rule_admin
             order by case effective_status
                          when 'CURRENT'  then 1
                          when 'FUTURE'   then 2
                          when 'INACTIVE' then 3
                          else 4
                      end,
                      type_name,
                      scope_specificity desc,
                      priority_no,
                      rule_id
        ) loop
            l_edit_url := apex_page.get_url(
                p_page        => 108,
                p_clear_cache => '108',
                p_items       => 'P108_RULE_ID',
                p_values      => to_char(r.rule_id)
            );
            l_status_cls := case r.effective_status
                when 'CURRENT'  then 'ap-badge-current'
                when 'FUTURE'   then 'ap-badge-future'
                when 'EXPIRED'  then 'ap-badge-expired'
                else 'ap-badge-inactive'
            end;
            l_amt_label := pkg_df_approval_rule_api.fmt_amount(r.min_amount) || ' - ' ||
                           case when r.max_amount is null then 'Unlimited'
                                else pkg_df_approval_rule_api.fmt_amount(r.max_amount) end;
            l_eff_label := to_char(r.effective_from, 'DD-Mon-YYYY') ||
                           case when r.effective_to is null then ' +'
                                else ' - ' || to_char(r.effective_to, 'DD-Mon-YYYY') end;
            l_search_blob := lower(
                r.rule_name || ' ' || r.type_name || ' ' || r.type_code || ' ' ||
                r.workflow_name || ' ' || r.workflow_code || ' ' ||
                r.scope_summary || ' ' || nvl(r.item_name, '') || ' ' || nvl(r.item_code, '')
            );

            sys.htp.p('    <tr class="ap-filterable-row" data-status="' || ha(r.effective_status) ||
                      '" data-type="' || r.type_id || '" data-search="' || ha(l_search_blob) || '">');
            sys.htp.p('      <td><a style="font-weight:700;color:#0f172a;" href="' || ha(l_edit_url) || '">' || h(r.rule_name) || '</a>' ||
                      '<div style="font-size:11px;color:#059669;font-weight:700;">' || h(r.approval_mode) || ' · Priority ' || r.priority_no || '</div></td>');
            sys.htp.p('      <td><div style="font-weight:600;">' || h(r.workflow_name) || ' v' || r.version_no || '</div>' ||
                      '<div style="font-size:11.5px;color:#64748b;">' || h(r.type_name) || '</div></td>');
            sys.htp.p('      <td><div>' || h(r.scope_summary) || '</div><div style="font-size:11px;color:#64748b;">Score ' || r.scope_specificity || '/31</div></td>');
            sys.htp.p('      <td style="white-space:nowrap;font-weight:600;">' || h(l_amt_label) || '</td>');
            sys.htp.p('      <td><span class="ap-badge ap-badge-slate">' || r.active_step_count || ' active</span></td>');
            sys.htp.p('      <td style="white-space:nowrap;font-size:12px;color:#475569;">' || h(l_eff_label) || '</td>');
            sys.htp.p('      <td><span class="ap-badge ' || l_status_cls || '">' || h(r.effective_status) || '</span></td>');
            sys.htp.p('      <td style="text-align:right;white-space:nowrap;">');
            sys.htp.p('        <a class="ap-btn ap-btn-sm ap-btn-primary" href="' || ha(l_edit_url) || '"><span class="fa fa-pencil"></span> Edit</a>');
            sys.htp.p('        <button type="button" class="ap-btn ap-btn-sm ap-js-clone" data-id="' || r.rule_id || '" data-name="' || ha(r.rule_name) || '" title="Clone"><span class="fa fa-copy"></span></button>');
            if r.active_yn = 'Y' then
                sys.htp.p('        <button type="button" class="ap-btn ap-btn-sm ap-btn-danger-soft ap-js-toggle" data-id="' || r.rule_id || '" data-target="N" data-name="' || ha(r.rule_name) || '" title="Deactivate"><span class="fa fa-ban"></span></button>');
            else
                sys.htp.p('        <button type="button" class="ap-btn ap-btn-sm ap-btn-emerald-soft ap-js-toggle" data-id="' || r.rule_id || '" data-target="Y" data-name="' || ha(r.rule_name) || '" title="Activate"><span class="fa fa-check"></span></button>');
            end if;
            if l_is_super_admin then
                sys.htp.p('        <button type="button" class="ap-btn ap-btn-sm ap-btn-danger-soft ap-js-delete" data-id="' || r.rule_id || '" data-name="' || ha(r.rule_name) || '"' ||
                          case when r.can_delete_yn = 'Y' then ' title="Delete"' else ' disabled title="Cannot delete: ' || r.tx_usage_count || ' route transaction(s) reference this policy"' end ||
                          '><span class="fa fa-trash-o"></span></button>');
            end if;
            sys.htp.p('      </td>');
            sys.htp.p('    </tr>');
        end loop;
        sys.htp.p('    </tbody>');
        sys.htp.p('  </table>');
        sys.htp.p('</div>');

        sys.htp.p('<div id="ap-no-match" class="ap-empty" style="display:none;">');
        sys.htp.p('  <span class="fa fa-filter" style="font-size:30px;color:#94a3b8;"></span>');
        sys.htp.p('  <h3>No matching policies</h3>');
        sys.htp.p('  <p>Try clearing your search term or switching the status filter.</p>');
        sys.htp.p('</div>');
    end if;

    sys.htp.p('</div>');
end;
