-- =============================================================================
-- Page 130 - My Work Inbox (PL/SQL Dynamic Content Region)
-- Template: Blank with Attributes
-- Requires: 25_my_inbox_api.sql + p130_my_inbox.css +
--           p130_my_inbox_global.js + p130_my_inbox_init.js +
--           4 AJAX Callbacks from p130_my_inbox_ajax.sql
-- =============================================================================
declare
    l_json_clob clob;
begin
    l_json_clob := pkg_df_my_inbox_api.get_page_bootstrap_json;

    sys.htp.p('<div id="df-in-root" data-page="130">');
    sys.htp.p('<script type="application/json" id="df-in-init-data">');
    pkg_df_my_inbox_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    sys.htp.p('<div id="in-page-alert" class="in-alert" role="alert"></div>');

    -- Header
    sys.htp.p('<header class="in-hd">');
    sys.htp.p('  <div>');
    sys.htp.p('    <div class="in-row"><h1 class="in-title">My Work Inbox</h1><span id="in-user-chip" class="in-b in-b-in"></span></div>');
    sys.htp.p('    <p class="in-sub">Your pending approvals, review requests, returned documents, and shared approved documents in one workspace.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="in-row">');
    sys.htp.p('    <button type="button" id="in-btn-refresh" class="in-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <a id="in-link-track" href="#" class="in-btn"><span class="fa fa-list-alt"></span> All Tracking</a>');
    sys.htp.p('    <a id="in-link-create" href="#" class="in-btn in-btn-pr"><span class="fa fa-plus"></span> New Document</a>');
    sys.htp.p('  </div>');
    sys.htp.p('</header>');

    -- 4 Clickable KPI Cards
    sys.htp.p('<div class="in-kpis">');
    sys.htp.p('  <div class="in-kpi" data-ktab="approvals"><div><div class="in-kpi-l">Pending Approvals</div><div id="in-kv-app" class="in-kpi-v">0</div><div id="in-ks-app" class="in-help"></div></div><span class="in-kpi-ic in-b-pr"><span class="fa fa-check-square-o"></span></span></div>');
    sys.htp.p('  <div class="in-kpi" data-ktab="reviews"><div><div class="in-kpi-l">Review Requests</div><div id="in-kv-rev" class="in-kpi-v">0</div><div class="in-help">Awaiting your remarks</div></div><span class="in-kpi-ic in-b-vi"><span class="fa fa-commenting-o"></span></span></div>');
    sys.htp.p('  <div class="in-kpi" data-ktab="returned"><div><div class="in-kpi-l">Returned to Me</div><div id="in-kv-ret" class="in-kpi-v">0</div><div class="in-help">Revision / re-action</div></div><span class="in-kpi-ic in-b-wn"><span class="fa fa-reply"></span></span></div>');
    sys.htp.p('  <div class="in-kpi" data-ktab="received"><div><div class="in-kpi-l">Received Documents</div><div id="in-kv-rec" class="in-kpi-v">0</div><div id="in-ks-rec" class="in-help"></div></div><span class="in-kpi-ic in-b-ok"><span class="fa fa-envelope-open-o"></span></span></div>');
    sys.htp.p('</div>');

    -- Tabs + Search Bar
    sys.htp.p('<div class="in-bar">');
    sys.htp.p('  <div class="in-tabs" id="in-tabs">');
    sys.htp.p('    <button type="button" class="in-tab active" data-tab="approvals"><span class="fa fa-check-square-o"></span> Pending Approvals <span id="in-tc-app" class="in-cnt">0</span></button>');
    sys.htp.p('    <button type="button" class="in-tab" data-tab="reviews"><span class="fa fa-commenting-o"></span> Review Requests <span id="in-tc-rev" class="in-cnt">0</span></button>');
    sys.htp.p('    <button type="button" class="in-tab" data-tab="returned"><span class="fa fa-reply"></span> Returned <span id="in-tc-ret" class="in-cnt">0</span></button>');
    sys.htp.p('    <button type="button" class="in-tab" data-tab="received"><span class="fa fa-envelope-open-o"></span> Received <span id="in-tc-rec" class="in-cnt">0</span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="in-row">');
    sys.htp.p('    <input type="text" id="in-q" class="in-in" style="width:240px;" placeholder="Filter doc no, subject, sender..." autocomplete="off">');
    sys.htp.p('    <select id="in-prio" class="in-sel" style="width:auto;">');
    sys.htp.p('      <option value="ALL">All Priorities</option>');
    sys.htp.p('      <option value="URGENT">Urgent</option>');
    sys.htp.p('      <option value="HIGH">High</option>');
    sys.htp.p('      <option value="NORMAL">Normal</option>');
    sys.htp.p('      <option value="LOW">Low</option>');
    sys.htp.p('    </select>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Queue Container
    sys.htp.p('<div id="in-queue" class="in-queue"></div>');

    -- Backdrop + Quick Complete Review Modal
    sys.htp.p('<div id="in-bdp" class="in-bdp"></div>');
    sys.htp.p('<div id="in-rev-modal" class="in-modal" aria-hidden="true">');
    sys.htp.p('  <div class="in-modal-box">');
    sys.htp.p('    <div class="in-modal-hd"><strong><span class="fa fa-check-circle" style="color:var(--em);"></span> Complete Review</strong><button type="button" id="in-rm-close" class="in-btn in-btn-xs in-btn-gh"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('    <div class="in-modal-bd">');
    sys.htp.p('      <div id="in-rm-err" class="in-alert" role="alert"></div>');
    sys.htp.p('      <div id="in-rm-meta" class="in-callout" style="margin-bottom:12px;"></div>');
    sys.htp.p('      <div class="in-field">');
    sys.htp.p('        <label class="in-lbl" for="in-rm-cmt">Review Remarks <span class="in-req">*</span></label>');
    sys.htp.p('        <textarea id="in-rm-cmt" class="in-ta" maxlength="2000" placeholder="Enter your review findings and remarks..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="in-modal-ft">');
    sys.htp.p('      <button type="button" id="in-rm-cancel" class="in-btn">Cancel</button>');
    sys.htp.p('      <button type="button" id="in-rm-confirm" class="in-btn in-btn-ok"><span class="fa fa-check"></span> Submit Review</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    sys.htp.p('</div>');
end;
