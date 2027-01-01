-- =============================================================================
-- Page 133 - Document List & Live Tracking Studio (PL/SQL Dynamic Content Region)
-- Template: Blank with Attributes
-- Requires: 23_document_tracking_api.sql + p133_document_tracking.css +
--           p133_document_tracking_global.js + p133_document_tracking_init.js +
--           2 AJAX Callbacks from p133_document_tracking_ajax.sql
-- =============================================================================
declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_tracking_api.get_page_bootstrap_json;

    sys.htp.p('<div id="df-tr-root" data-page="133">');
    sys.htp.p('<script type="application/json" id="df-tr-init-data">');
    pkg_df_tracking_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    sys.htp.p('<div id="tr-page-alert" class="tr-alert" role="alert"></div>');

    -- Header
    sys.htp.p('<header class="tr-hd">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="tr-row"><h1 class="tr-title">Document List &amp; Live Tracking</h1><span class="tr-b tr-b-in">Real-Time Status</span></div>');
    sys.htp.p('    <p class="tr-sub">Track where every document is pending, who is holding it, how long it has waited, and its full approval route.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="tr-row">');
    sys.htp.p('    <button type="button" id="tr-btn-refresh" class="tr-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <a id="tr-link-create" href="#" class="tr-btn tr-btn-pr"><span class="fa fa-plus"></span> New Document</a>');
    sys.htp.p('  </div>');
    sys.htp.p('</header>');

    -- KPI Strip (clickable quick filters)
    sys.htp.p('<div class="tr-kpis">');
    sys.htp.p('  <div class="tr-kpi" data-kstat="ALL"><div><div class="tr-kpi-l">Total Documents</div><div id="tr-kv-total" class="tr-kpi-v">0</div><div id="tr-ks-total" class="tr-help"></div></div><span class="tr-kpi-ic tr-b-pr"><span class="fa fa-files-o"></span></span></div>');
    sys.htp.p('  <div class="tr-kpi" data-kstat="PENDING_ALL"><div><div class="tr-kpi-l">Pending / Waiting</div><div id="tr-kv-pend" class="tr-kpi-v">0</div><div id="tr-ks-pend" class="tr-help"></div></div><span class="tr-kpi-ic tr-b-in"><span class="fa fa-clock-o"></span></span></div>');
    sys.htp.p('  <div class="tr-kpi" data-kstat="RETURNED"><div><div class="tr-kpi-l">Returned</div><div id="tr-kv-ret" class="tr-kpi-v">0</div><div class="tr-help">Needs revision / action</div></div><span class="tr-kpi-ic tr-b-wn"><span class="fa fa-reply"></span></span></div>');
    sys.htp.p('  <div class="tr-kpi" data-kstat="APPROVED"><div><div class="tr-kpi-l">Approved</div><div id="tr-kv-app" class="tr-kpi-v">0</div><div id="tr-ks-app" class="tr-help"></div></div><span class="tr-kpi-ic tr-b-ok"><span class="fa fa-check-circle"></span></span></div>');
    sys.htp.p('</div>');

    -- Scope Tabs + Filter Bar
    sys.htp.p('<div class="tr-bar">');
    sys.htp.p('  <div class="tr-tabs" id="tr-scope-tabs">');
    sys.htp.p('    <button type="button" class="tr-tab active" data-scope="MY_DOCS"><span class="fa fa-user"></span> My Documents (<span id="tr-tc-my">0</span>)</button>');
    sys.htp.p('    <button type="button" class="tr-tab" data-scope="ACTION_NEEDED"><span class="fa fa-bolt"></span> Action Needed (<span id="tr-tc-act">0</span>)</button>');
    sys.htp.p('    <button type="button" class="tr-tab" data-scope="ALL_VISIBLE"><span class="fa fa-globe"></span> All Accessible (<span id="tr-tc-all">0</span>)</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="tr-row">');
    sys.htp.p('    <input type="text" id="tr-q" class="tr-in" style="width:250px;" placeholder="Search doc no, subject, holder, step..." autocomplete="off">');
    sys.htp.p('    <select id="tr-type-sel" class="tr-sel" style="width:auto;"></select>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Status Filter Pills
    sys.htp.p('<div class="tr-pills-row">');
    sys.htp.p('  <div class="tr-pills" id="tr-status-pills">');
    sys.htp.p('    <button type="button" class="tr-pill active" data-st="ALL">All Statuses</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="PENDING_ALL">Pending / Waiting</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="IN_PROCESS">In Process</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="UNDER_REVIEW">Under Review</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="RETURNED">Returned</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="DRAFT">Draft</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="APPROVED">Approved</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="REJECTED">Rejected</button>');
    sys.htp.p('    <button type="button" class="tr-pill" data-st="CANCELLED">Cancelled</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <span id="tr-result-cnt" class="tr-help"></span>');
    sys.htp.p('</div>');

    -- Tracking Table Card
    sys.htp.p('<section class="tr-pane">');
    sys.htp.p('  <div class="tr-tbl-wrap">');
    sys.htp.p('    <table class="tr-tbl">');
    sys.htp.p('      <thead>');
    sys.htp.p('        <tr>');
    sys.htp.p('          <th style="width:28%;">Document / Subject</th>');
    sys.htp.p('          <th style="width:12%;">Status</th>');
    sys.htp.p('          <th style="width:24%;">Currently Pending At (Step &amp; Holder)</th>');
    sys.htp.p('          <th style="width:12%;">Route Progress</th>');
    sys.htp.p('          <th style="width:10%;">Waiting Time</th>');
    sys.htp.p('          <th style="width:14%;text-align:right;">Actions</th>');
    sys.htp.p('        </tr>');
    sys.htp.p('      </thead>');
    sys.htp.p('      <tbody id="tr-tbody"></tbody>');
    sys.htp.p('    </table>');
    sys.htp.p('  </div>');
    sys.htp.p('</section>');

    -- Backdrop + Slide-over Live Tracking Drawer
    sys.htp.p('<div id="tr-bdp" class="tr-bdp"></div>');
    sys.htp.p('<aside id="tr-drw" class="tr-drw" aria-hidden="true">');
    sys.htp.p('  <div class="tr-drw-hd">');
    sys.htp.p('    <div style="min-width:0;">');
    sys.htp.p('      <div class="tr-row"><strong id="tr-d-docno" class="tr-mono"></strong><span id="tr-d-status" class="tr-b"></span></div>');
    sys.htp.p('      <div id="tr-d-subj" class="tr-d-subj"></div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <button type="button" id="tr-drw-close" class="tr-btn tr-btn-xs tr-btn-gh"><span class="fa fa-times"></span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="tr-d-banner" class="tr-d-banner"></div>');
    sys.htp.p('  <div class="tr-d-tabs" id="tr-d-tabs">');
    sys.htp.p('    <button type="button" class="tr-d-tab active" data-dtab="route"><span class="fa fa-code-fork"></span> Approval Route</button>');
    sys.htp.p('    <button type="button" class="tr-d-tab" data-dtab="timeline"><span class="fa fa-history"></span> Activity Timeline</button>');
    sys.htp.p('    <button type="button" class="tr-d-tab" data-dtab="details"><span class="fa fa-file-text-o"></span> Document Info</button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="tr-d-body" class="tr-drw-bd"></div>');
    sys.htp.p('  <div id="tr-d-foot" class="tr-drw-ft"></div>');
    sys.htp.p('</aside>');

    sys.htp.p('</div>');
end;
