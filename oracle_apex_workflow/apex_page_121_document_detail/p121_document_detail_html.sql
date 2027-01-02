-- =============================================================================
-- Page 121 - Document Detail & Approval Action Bar (PL/SQL Dynamic Content)
-- Template: Blank with Attributes
-- Page Item: P121_DOCUMENT_ID (Hidden, Value Protected: No)
-- Requires: 24_document_detail_api.sql + p121_document_detail.css +
--           p121_document_detail_global.js + p121_document_detail_init.js +
--           9 AJAX Callbacks from p121_document_detail_ajax.sql
-- =============================================================================
declare
    l_doc_id    number := to_number(nullif(trim(v('P121_DOCUMENT_ID')), ''));
    l_json_clob clob;
begin
    l_json_clob := pkg_df_document_detail_api.get_page_bootstrap_json(p_document_id => l_doc_id);

    sys.htp.p('<div id="df-dd-root" data-page="121">');
    sys.htp.p('<script type="application/json" id="df-dd-init-data">');
    pkg_df_document_detail_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Page Alert
    sys.htp.p('<div id="dd-page-alert" class="dd-alert" role="alert"></div>');

    -- Empty / Error fallback state (shown if no P121_DOCUMENT_ID or access denied)
    sys.htp.p('<div id="dd-error-state" class="dd-card" style="display:none;padding:28px;text-align:center;">');
    sys.htp.p('  <div style="font-size:28px;color:var(--rs);margin-bottom:8px;"><span class="fa fa-lock"></span></div>');
    sys.htp.p('  <h2 id="dd-error-title" style="margin:0 0 6px;">Unable to Open Document</h2>');
    sys.htp.p('  <p id="dd-error-msg" class="dd-sub"></p>');
    sys.htp.p('  <div style="margin-top:14px;"><a id="dd-err-back" href="#" class="dd-btn dd-btn-pr"><span class="fa fa-arrow-left"></span> Back to Document Tracking</a></div>');
    sys.htp.p('</div>');

    -- Main Document Shell
    sys.htp.p('<div id="dd-shell" style="display:none;">');

    -- Top Header
    sys.htp.p('<header class="dd-hd">');
    sys.htp.p('  <div style="min-width:0;flex:1;">');
    sys.htp.p('    <div class="dd-row" style="margin-bottom:4px;">');
    sys.htp.p('      <a id="dd-link-back" href="#" class="dd-btn dd-btn-xs dd-no-print"><span class="fa fa-arrow-left"></span> Tracking</a>');
    sys.htp.p('      <span id="dd-docno" class="dd-code"></span>');
    sys.htp.p('      <span id="dd-type-badge" class="dd-b dd-b-in"></span>');
    sys.htp.p('      <span id="dd-status-badge" class="dd-b"></span>');
    sys.htp.p('      <span id="dd-priority-badge" class="dd-b" style="display:none;"></span>');
    sys.htp.p('      <span id="dd-ver-badge" class="dd-b dd-b-mu"></span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <h1 id="dd-subject" class="dd-title"></h1>');
    sys.htp.p('    <p id="dd-meta-line" class="dd-sub"></p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dd-row dd-no-print">');
    sys.htp.p('    <button type="button" id="dd-btn-refresh" class="dd-btn"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('    <a id="dd-btn-edit" href="#" class="dd-btn dd-btn-wn" style="display:none;"><span class="fa fa-pencil"></span> Edit / Revise</a>');
    sys.htp.p('    <button type="button" id="dd-btn-print" class="dd-btn"><span class="fa fa-print"></span> Print</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</header>');

    -- Live Status & Pending Tracking Strip
    sys.htp.p('<div id="dd-track-strip" class="dd-track-strip"></div>');

    -- Context-Sensitive Action Bar (shown ONLY when user has an active task / review / distribution)
    sys.htp.p('<div id="dd-action-bar" class="dd-action-bar dd-no-print" style="display:none;"></div>');

    -- Tabs Navigation
    sys.htp.p('<div class="dd-tabs-bar dd-no-print">');
    sys.htp.p('  <div class="dd-tabs" id="dd-tabs">');
    sys.htp.p('    <button type="button" class="dd-tab active" data-tab="details"><span class="fa fa-file-text-o"></span> Document Details</button>');
    sys.htp.p('    <button type="button" class="dd-tab" data-tab="route"><span class="fa fa-code-fork"></span> Approval Route (<span id="dd-tc-route">0</span>)</button>');
    sys.htp.p('    <button type="button" class="dd-tab" data-tab="timeline"><span class="fa fa-history"></span> Timeline (<span id="dd-tc-tl">0</span>)</button>');
    sys.htp.p('    <button type="button" class="dd-tab" data-tab="attachments"><span class="fa fa-paperclip"></span> Attachments (<span id="dd-tc-att">0</span>)</button>');
    sys.htp.p('    <button type="button" class="dd-tab" data-tab="versions"><span class="fa fa-clone"></span> Versions (<span id="dd-tc-ver">0</span>)</button>');
    sys.htp.p('    <button type="button" class="dd-tab" id="dd-tab-btn-dist" data-tab="distribution" style="display:none;"><span class="fa fa-share-alt"></span> Distribution (<span id="dd-tc-dist">0</span>)</button>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Tab Panels
    sys.htp.p('<div id="dd-panel-details" class="dd-panel"></div>');
    sys.htp.p('<div id="dd-panel-route" class="dd-panel" style="display:none;"></div>');
    sys.htp.p('<div id="dd-panel-timeline" class="dd-panel" style="display:none;"></div>');
    sys.htp.p('<div id="dd-panel-attachments" class="dd-panel" style="display:none;"></div>');
    sys.htp.p('<div id="dd-panel-versions" class="dd-panel" style="display:none;"></div>');
    sys.htp.p('<div id="dd-panel-distribution" class="dd-panel" style="display:none;"></div>');

    sys.htp.p('</div>'); -- end #dd-shell

    -- Backdrop + Modals
    sys.htp.p('<div id="dd-bdp" class="dd-bdp dd-no-print"></div>');

    -- Modal 1: Workflow Action (Forward / Recommend / Approve / Reject)
    sys.htp.p('<div id="dd-act-modal" class="dd-modal dd-no-print" aria-hidden="true">');
    sys.htp.p('  <div class="dd-modal-box">');
    sys.htp.p('    <div class="dd-modal-hd"><strong id="dd-am-title">Confirm Action</strong><button type="button" class="dd-btn dd-btn-xs dd-btn-gh dd-m-close"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('    <div class="dd-modal-bd">');
    sys.htp.p('      <div id="dd-am-err" class="dd-alert" role="alert"></div>');
    sys.htp.p('      <p id="dd-am-desc" class="dd-sub" style="margin-bottom:10px;"></p>');
    sys.htp.p('      <div class="dd-field">');
    sys.htp.p('        <label class="dd-lbl" for="dd-am-cmt" id="dd-am-cmt-lbl">Remarks</label>');
    sys.htp.p('        <textarea id="dd-am-cmt" class="dd-ta" maxlength="2000" placeholder="Enter your remarks..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dd-modal-ft">');
    sys.htp.p('      <button type="button" class="dd-btn dd-m-close">Cancel</button>');
    sys.htp.p('      <button type="button" id="dd-am-confirm" class="dd-btn dd-btn-pr">Confirm</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Modal 2: Return Document (PREVIOUS / CREATOR / SPECIFIC)
    sys.htp.p('<div id="dd-ret-modal" class="dd-modal dd-no-print" aria-hidden="true">');
    sys.htp.p('  <div class="dd-modal-box">');
    sys.htp.p('    <div class="dd-modal-hd"><strong><span class="fa fa-reply" style="color:#b45309;"></span> Return Document</strong><button type="button" class="dd-btn dd-btn-xs dd-btn-gh dd-m-close"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('    <div class="dd-modal-bd">');
    sys.htp.p('      <div id="dd-rm-err" class="dd-alert" role="alert"></div>');
    sys.htp.p('      <div class="dd-field" style="margin-bottom:10px;">');
    sys.htp.p('        <label class="dd-lbl" for="dd-rm-mode">Return Destination <span class="dd-req">*</span></label>');
    sys.htp.p('        <select id="dd-rm-mode" class="dd-sel">');
    sys.htp.p('          <option value="CREATOR">Return to Document Creator (allows edit &amp; resubmit)</option>');
    sys.htp.p('          <option value="PREVIOUS">Return to Previous Step</option>');
    sys.htp.p('          <option value="SPECIFIC">Return to Specific Earlier Step</option>');
    sys.htp.p('        </select>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div id="dd-rm-step-wrap" class="dd-field" style="margin-bottom:10px;display:none;">');
    sys.htp.p('        <label class="dd-lbl" for="dd-rm-route">Target Earlier Step <span class="dd-req">*</span></label>');
    sys.htp.p('        <select id="dd-rm-route" class="dd-sel"></select>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dd-field">');
    sys.htp.p('        <label class="dd-lbl" for="dd-rm-reason">Return Reason <span class="dd-req">*</span></label>');
    sys.htp.p('        <textarea id="dd-rm-reason" class="dd-ta" maxlength="2000" placeholder="Explain clearly what needs to be revised or clarified..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dd-modal-ft">');
    sys.htp.p('      <button type="button" class="dd-btn dd-m-close">Cancel</button>');
    sys.htp.p('      <button type="button" id="dd-rm-confirm" class="dd-btn dd-btn-wn"><span class="fa fa-reply"></span> Confirm Return</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Modal 3: Send for Review
    sys.htp.p('<div id="dd-rev-modal" class="dd-modal dd-no-print" aria-hidden="true">');
    sys.htp.p('  <div class="dd-modal-box">');
    sys.htp.p('    <div class="dd-modal-hd"><strong><span class="fa fa-commenting-o" style="color:var(--vi);"></span> Send for Review</strong><button type="button" class="dd-btn dd-btn-xs dd-btn-gh dd-m-close"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('    <div class="dd-modal-bd">');
    sys.htp.p('      <div id="dd-rvm-err" class="dd-alert" role="alert"></div>');
    sys.htp.p('      <div class="dd-field" style="margin-bottom:10px;position:relative;">');
    sys.htp.p('        <label class="dd-lbl" for="dd-rvm-emp-q">Reviewer (Active Employee) <span class="dd-req">*</span></label>');
    sys.htp.p('        <input type="text" id="dd-rvm-emp-q" class="dd-in" placeholder="Type employee name or code..." autocomplete="off">');
    sys.htp.p('        <input type="hidden" id="dd-rvm-emp-id">');
    sys.htp.p('        <div id="dd-rvm-ac" class="dd-ac" style="display:none;"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dd-field" style="margin-bottom:10px;">');
    sys.htp.p('        <label class="dd-lbl" for="dd-rvm-due">Due Date (optional)</label>');
    sys.htp.p('        <input type="date" id="dd-rvm-due" class="dd-in">');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dd-field">');
    sys.htp.p('        <label class="dd-lbl" for="dd-rvm-inst">Review Instruction <span class="dd-req">*</span></label>');
    sys.htp.p('        <textarea id="dd-rvm-inst" class="dd-ta" maxlength="2000" placeholder="Specify what the reviewer should verify or comment on..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dd-modal-ft">');
    sys.htp.p('      <button type="button" class="dd-btn dd-m-close">Cancel</button>');
    sys.htp.p('      <button type="button" id="dd-rvm-confirm" class="dd-btn dd-btn-vi"><span class="fa fa-paper-plane"></span> Send for Review</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Modal 4: Complete Review
    sys.htp.p('<div id="dd-crev-modal" class="dd-modal dd-no-print" aria-hidden="true">');
    sys.htp.p('  <div class="dd-modal-box">');
    sys.htp.p('    <div class="dd-modal-hd"><strong><span class="fa fa-check-circle" style="color:var(--em);"></span> Complete Review</strong><button type="button" class="dd-btn dd-btn-xs dd-btn-gh dd-m-close"><span class="fa fa-times"></span></button></div>');
    sys.htp.p('    <div class="dd-modal-bd">');
    sys.htp.p('      <div id="dd-crm-err" class="dd-alert" role="alert"></div>');
    sys.htp.p('      <p class="dd-sub" style="margin-bottom:10px;">Your review remarks will be recorded and control will return to the requesting approver.</p>');
    sys.htp.p('      <div class="dd-field">');
    sys.htp.p('        <label class="dd-lbl" for="dd-crm-cmt">Review Remarks <span class="dd-req">*</span></label>');
    sys.htp.p('        <textarea id="dd-crm-cmt" class="dd-ta" maxlength="2000" placeholder="Enter your technical/financial review findings..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dd-modal-ft">');
    sys.htp.p('      <button type="button" class="dd-btn dd-m-close">Cancel</button>');
    sys.htp.p('      <button type="button" id="dd-crm-confirm" class="dd-btn dd-btn-ok"><span class="fa fa-check"></span> Submit Review</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Modal 5: Attachment Preview
    sys.htp.p('<div id="dd-prev-modal" class="dd-modal dd-no-print" aria-hidden="true">');
    sys.htp.p('  <div class="dd-modal-box dd-modal-xl">');
    sys.htp.p('    <div class="dd-modal-hd">');
    sys.htp.p('      <div style="min-width:0;flex:1;">');
    sys.htp.p('        <strong id="dd-pm-title" style="display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">Attachment Preview</strong>');
    sys.htp.p('        <div id="dd-pm-meta" class="dd-help"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('      <button type="button" class="dd-btn dd-btn-xs dd-btn-gh dd-m-close"><span class="fa fa-times"></span></button>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="dd-pm-body" class="dd-modal-bd dd-prev-bd"></div>');
    sys.htp.p('    <div class="dd-modal-ft">');
    sys.htp.p('      <a id="dd-pm-newtab" href="#" target="_blank" rel="noopener" class="dd-btn"><span class="fa fa-external-link"></span> Open in New Tab</a>');
    sys.htp.p('      <a id="dd-pm-dl" href="#" class="dd-btn dd-btn-pr"><span class="fa fa-download"></span> Download</a>');
    sys.htp.p('      <button type="button" class="dd-btn dd-m-close">Close</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    sys.htp.p('</div>');
end;
