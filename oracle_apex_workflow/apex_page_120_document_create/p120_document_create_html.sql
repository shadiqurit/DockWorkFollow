-- =============================================================================
-- Page 120 - Create / Edit Document Studio (PL/SQL Dynamic Content Region)
-- Template: Blank with Attributes
-- Optional Page Item: P120_DOCUMENT_ID (Hidden, Value Protected: No)
-- Requires: 22_document_create_api.sql + p120_document_create.css +
--           p120_document_create_global.js + p120_document_create_init.js +
--           10 AJAX Callbacks from p120_document_create_ajax.sql
-- =============================================================================
declare
    l_doc_id    number := to_number(nullif(trim(v('P120_DOCUMENT_ID')), ''));
    l_json_clob clob;
begin
    l_json_clob := pkg_df_document_create_api.get_page_bootstrap_json(p_document_id => l_doc_id);

    sys.htp.p('<div id="df-dc-root" data-page="120">');
    sys.htp.p('<script type="application/json" id="df-dc-init-data">');
    pkg_df_document_create_api.emit_clob(l_json_clob);
    sys.htp.p('</script>');

    -- Page Alert Banner
    sys.htp.p('<div id="dc-page-alert" class="dc-alert" role="alert"></div>');

    -- Return Banner (shown automatically when editing a creator-RETURNED document)
    sys.htp.p('<div id="dc-return-banner" class="dc-ret-banner" style="display:none;">');
    sys.htp.p('  <div class="dc-ret-ic"><span class="fa fa-reply"></span></div>');
    sys.htp.p('  <div style="flex:1;">');
    sys.htp.p('    <div class="dc-row" style="justify-content:space-between;">');
    sys.htp.p('      <strong>Document Returned for Revision</strong>');
    sys.htp.p('      <span id="dc-ret-meta" class="dc-help"></span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div id="dc-ret-reason" class="dc-ret-msg"></div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Sticky Studio Header
    sys.htp.p('<header class="dc-hd">');
    sys.htp.p('  <div class="dc-hd-left">');
    sys.htp.p('    <div class="dc-row">');
    sys.htp.p('      <h1 id="dc-page-title" class="dc-title">Create Document</h1>');
    sys.htp.p('      <span id="dc-status-badge" class="dc-b dc-b-mu">NEW DRAFT</span>');
    sys.htp.p('      <span id="dc-docno-badge" class="dc-code" style="display:none;"></span>');
    sys.htp.p('      <span id="dc-dirty-badge" class="dc-b dc-b-wn" style="display:none;"><span class="fa fa-circle"></span> Unsaved Changes</span>');
    sys.htp.p('    </div>');
    sys.htp.p('    <p id="dc-page-sub" class="dc-sub">Compose your document, attach supporting files, verify the live approval route, and submit.</p>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dc-row">');
    sys.htp.p('    <button type="button" id="dc-btn-drafts" class="dc-btn"><span class="fa fa-folder-open-o"></span> My Drafts <span id="dc-drafts-cnt" class="dc-b dc-b-pr">0</span></button>');
    sys.htp.p('    <button type="button" id="dc-btn-new" class="dc-btn"><span class="fa fa-file-o"></span> New</button>');
    sys.htp.p('    <button type="button" id="dc-btn-cancel-doc" class="dc-btn dc-btn-rss" style="display:none;"><span class="fa fa-ban"></span> Cancel</button>');
    sys.htp.p('    <button type="button" id="dc-btn-delete-doc" class="dc-btn dc-btn-rss" style="display:none;"><span class="fa fa-trash"></span> Delete Draft</button>');
    sys.htp.p('    <button type="button" id="dc-btn-save" class="dc-btn dc-btn-ins"><span class="fa fa-floppy-o"></span> Save Draft</button>');
    sys.htp.p('    <button type="button" id="dc-btn-submit" class="dc-btn dc-btn-pr"><span class="fa fa-paper-plane"></span> <span id="dc-btn-submit-lbl">Submit for Approval</span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('</header>');

    -- Main 2-Column Workspace
    sys.htp.p('<div class="dc-layout">');

    -- LEFT: Document Composer Column
    sys.htp.p('  <main class="dc-main">');

    -- Card 1: Document Type Selector
    sys.htp.p('    <section class="dc-card">');
    sys.htp.p('      <div class="dc-card-hd">');
    sys.htp.p('        <div class="dc-row"><span class="dc-step-num">1</span><strong>Document Type</strong></div>');
    sys.htp.p('        <span id="dc-type-lock-note" class="dc-help" style="display:none;"><span class="fa fa-lock"></span> Locked after submission</span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dc-card-bd">');
    sys.htp.p('        <div id="dc-type-grid" class="dc-type-grid"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </section>');

    -- Card 2: Basic Information & Organization Scope
    sys.htp.p('    <section class="dc-card">');
    sys.htp.p('      <div class="dc-card-hd">');
    sys.htp.p('        <div class="dc-row"><span class="dc-step-num">2</span><strong>Basic Information &amp; Organization Scope</strong></div>');
    sys.htp.p('        <span id="dc-creator-chip" class="dc-help"></span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dc-card-bd dc-grid">');
    sys.htp.p('        <div class="dc-field dc-s8">');
    sys.htp.p('          <label class="dc-lbl" for="dc-subject">Document Subject <span class="dc-req">*</span></label>');
    sys.htp.p('          <input type="text" id="dc-subject" class="dc-in" maxlength="500" placeholder="Enter a clear, descriptive subject...">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s4">');
    sys.htp.p('          <label class="dc-lbl" for="dc-date">Document Date <span class="dc-req">*</span></label>');
    sys.htp.p('          <input type="date" id="dc-date" class="dc-in">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s6">');
    sys.htp.p('          <label class="dc-lbl">Priority</label>');
    sys.htp.p('          <div id="dc-priority-pills" class="dc-seg">');
    sys.htp.p('            <button type="button" class="dc-seg-btn" data-val="LOW">Low</button>');
    sys.htp.p('            <button type="button" class="dc-seg-btn active" data-val="NORMAL">Normal</button>');
    sys.htp.p('            <button type="button" class="dc-seg-btn" data-val="HIGH">High</button>');
    sys.htp.p('            <button type="button" class="dc-seg-btn" data-val="URGENT">Urgent</button>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s6">');
    sys.htp.p('          <label class="dc-lbl" for="dc-conf">Confidentiality</label>');
    sys.htp.p('          <select id="dc-conf" class="dc-sel">');
    sys.htp.p('            <option value="NORMAL">Normal (Standard Access)</option>');
    sys.htp.p('            <option value="CONFIDENTIAL">Confidential</option>');
    sys.htp.p('            <option value="RESTRICTED">Restricted</option>');
    sys.htp.p('            <option value="MANAGEMENT_ONLY">Management Only</option>');
    sys.htp.p('          </select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s3">');
    sys.htp.p('          <label class="dc-lbl" for="dc-comp">Company</label>');
    sys.htp.p('          <select id="dc-comp" class="dc-sel"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s3">');
    sys.htp.p('          <label class="dc-lbl" for="dc-unit">Unit / Branch</label>');
    sys.htp.p('          <select id="dc-unit" class="dc-sel"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s3">');
    sys.htp.p('          <label class="dc-lbl" for="dc-loc">Location</label>');
    sys.htp.p('          <select id="dc-loc" class="dc-sel"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s3">');
    sys.htp.p('          <label class="dc-lbl" for="dc-dept">Concerned Department</label>');
    sys.htp.p('          <select id="dc-dept" class="dc-sel"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </section>');

    -- Card 3: Document Body (Modern Rich Text Composer)
    sys.htp.p('    <section class="dc-card">');
    sys.htp.p('      <div class="dc-card-hd">');
    sys.htp.p('        <div class="dc-row"><span class="dc-step-num">3</span><strong>Document Body / Narrative</strong></div>');
    sys.htp.p('        <span id="dc-word-count" class="dc-help">0 words</span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dc-card-bd" style="padding:0;">');
    sys.htp.p('        <div class="dc-rte-bar" id="dc-rte-bar">');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="bold" title="Bold"><span class="fa fa-bold"></span></button>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="italic" title="Italic"><span class="fa fa-italic"></span></button>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="underline" title="Underline"><span class="fa fa-underline"></span></button>');
    sys.htp.p('          <span class="dc-rte-sep"></span>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="formatBlock" data-val="H3" title="Heading">H</button>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="insertUnorderedList" title="Bullet List"><span class="fa fa-list-ul"></span></button>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="insertOrderedList" title="Numbered List"><span class="fa fa-list-ol"></span></button>');
    sys.htp.p('          <span class="dc-rte-sep"></span>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-action="insertTable" title="Insert 2x3 Table"><span class="fa fa-table"></span></button>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" data-cmd="removeFormat" title="Clear Formatting"><span class="fa fa-eraser"></span></button>');
    sys.htp.p('          <span style="flex:1;"></span>');
    sys.htp.p('          <button type="button" class="dc-rte-btn" id="dc-rte-src-btn" title="Toggle HTML Source"><span class="fa fa-code"></span> HTML</button>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div id="dc-body-editor" class="dc-rte-ed" contenteditable="true" data-placeholder="Write the full background, justification, scope, and recommendation..."></div>');
    sys.htp.p('        <textarea id="dc-body-source" class="dc-rte-src" style="display:none;" placeholder="HTML source..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </section>');

    -- Card 4: Procurement Details & Line Items (conditionally visible for purchase types)
    sys.htp.p('    <section id="dc-purchase-card" class="dc-card dc-card-pur" style="display:none;">');
    sys.htp.p('      <div class="dc-card-hd">');
    sys.htp.p('        <div class="dc-row"><span class="dc-step-num dc-step-vi">4</span><strong>Procurement Details &amp; Line Items</strong><span class="dc-b dc-b-vi">Cumulative Ladder Enabled</span></div>');
    sys.htp.p('        <span id="dc-pur-total-pill" class="dc-b dc-b-ok">BDT 0</span>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dc-card-bd dc-grid">');
    sys.htp.p('        <div class="dc-field dc-s6">');
    sys.htp.p('          <label class="dc-lbl" for="dc-primary-item">Primary Item (drives Item Expert) <span class="dc-req">*</span></label>');
    sys.htp.p('          <select id="dc-primary-item" class="dc-sel"></select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s3">');
    sys.htp.p('          <label class="dc-lbl" for="dc-pur-type">Purchase Type</label>');
    sys.htp.p('          <select id="dc-pur-type" class="dc-sel">');
    sys.htp.p('            <option value="PRE_PROCUREMENT">Pre-Procurement Note</option>');
    sys.htp.p('            <option value="DIRECT_PURCHASE">Direct Purchase</option>');
    sys.htp.p('            <option value="CAPITAL_EXPENDITURE">Capital Expenditure (CAPEX)</option>');
    sys.htp.p('            <option value="SERVICE_CONTRACT">Service / AMC Contract</option>');
    sys.htp.p('            <option value="EMERGENCY">Emergency Procurement</option>');
    sys.htp.p('          </select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s3">');
    sys.htp.p('          <label class="dc-lbl" for="dc-req-date">Required By Date</label>');
    sys.htp.p('          <input type="date" id="dc-req-date" class="dc-in">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s4">');
    sys.htp.p('          <label class="dc-lbl" for="dc-currency">Currency</label>');
    sys.htp.p('          <select id="dc-currency" class="dc-sel">');
    sys.htp.p('            <option value="BDT">BDT - Bangladeshi Taka</option>');
    sys.htp.p('            <option value="USD">USD - US Dollar</option>');
    sys.htp.p('            <option value="EUR">EUR - Euro</option>');
    sys.htp.p('          </select>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s4">');
    sys.htp.p('          <label class="dc-lbl" for="dc-amount">Approx. Total Amount <span class="dc-req">*</span></label>');
    sys.htp.p('          <input type="number" id="dc-amount" class="dc-in dc-mono" min="0" step="0.01" placeholder="0.00">');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s4" style="justify-content:flex-end;">');
    sys.htp.p('          <label class="dc-chk-inline"><input type="checkbox" id="dc-auto-sum" checked><span>Auto-sum from line items</span></label>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-field dc-s12">');
    sys.htp.p('          <label class="dc-lbl" for="dc-purpose">Purchase Purpose / Justification</label>');
    sys.htp.p('          <textarea id="dc-purpose" class="dc-ta" maxlength="2000" placeholder="Explain business need, urgency, or budget reference..."></textarea>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div class="dc-s12">');
    sys.htp.p('          <div class="dc-row" style="justify-content:space-between; margin-bottom:8px;">');
    sys.htp.p('            <strong style="font-size:13px;">Additional / Breakdown Line Items</strong>');
    sys.htp.p('            <button type="button" id="dc-btn-add-line" class="dc-btn dc-btn-sm dc-btn-ins"><span class="fa fa-plus"></span> Add Line</button>');
    sys.htp.p('          </div>');
    sys.htp.p('          <div class="dc-tbl-wrap">');
    sys.htp.p('            <table class="dc-tbl">');
    sys.htp.p('              <thead><tr><th style="width:28%;">Item</th><th>Specification / Description</th><th style="width:11%;">Qty</th><th style="width:15%;">Unit Price</th><th style="width:15%;text-align:right;">Line Total</th><th style="width:44px;"></th></tr></thead>');
    sys.htp.p('              <tbody id="dc-lines-tbody"></tbody>');
    sys.htp.p('              <tfoot><tr><td colspan="4" style="text-align:right;font-weight:700;">Lines Subtotal</td><td id="dc-lines-subtotal" class="dc-mono" style="text-align:right;font-weight:800;">0.00</td><td></td></tr></tfoot>');
    sys.htp.p('            </table>');
    sys.htp.p('          </div>');
    sys.htp.p('        </div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </section>');

    -- Card 5: Attachments (Drag-and-Drop AJAX Staging + Committed List)
    sys.htp.p('    <section class="dc-card">');
    sys.htp.p('      <div class="dc-card-hd">');
    sys.htp.p('        <div class="dc-row"><span class="dc-step-num" id="dc-att-step-num">4</span><strong>Supporting Attachments</strong><span id="dc-att-cnt" class="dc-b dc-b-mu">0 files</span></div>');
    sys.htp.p('        <select id="dc-att-type" class="dc-sel" style="width:auto;height:28px;font-size:12px;">');
    sys.htp.p('          <option value="SUPPORTING">Supporting Document</option>');
    sys.htp.p('          <option value="QUOTATION">Vendor Quotation</option>');
    sys.htp.p('          <option value="SPECIFICATION">Technical Specification</option>');
    sys.htp.p('          <option value="COMPARATIVE">Comparative Statement</option>');
    sys.htp.p('          <option value="OTHER">Other</option>');
    sys.htp.p('        </select>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div class="dc-card-bd">');
    sys.htp.p('        <div id="dc-dropzone" class="dc-dropzone">');
    sys.htp.p('          <input type="file" id="dc-file-input" multiple style="display:none;">');
    sys.htp.p('          <div class="dc-dz-ic"><span class="fa fa-cloud-upload"></span></div>');
    sys.htp.p('          <div><strong>Drop files here</strong> or <button type="button" id="dc-btn-browse" class="dc-link-btn">browse from computer</button></div>');
    sys.htp.p('          <div class="dc-help">PDF, Images, Office docs, CSV, ZIP &middot; Max 10 MB per file &middot; Persisted to document version on Submit</div>');
    sys.htp.p('        </div>');
    sys.htp.p('        <div id="dc-att-list" class="dc-att-list"></div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </section>');

    sys.htp.p('  </main>');

    -- RIGHT: Sticky Live Route Intelligence & Readiness Sidebar
    sys.htp.p('  <aside class="dc-side">');

    -- Panel A: Live Approval Route Preview
    sys.htp.p('    <section class="dc-card">');
    sys.htp.p('      <div class="dc-card-hd">');
    sys.htp.p('        <div class="dc-row"><span class="fa fa-code-fork" style="color:var(--in);"></span><strong>Live Approval Route</strong></div>');
    sys.htp.p('        <button type="button" id="dc-btn-sim" class="dc-btn dc-btn-xs dc-btn-gh" title="Refresh route preview"><span class="fa fa-refresh"></span> Refresh</button>');
    sys.htp.p('      </div>');
    sys.htp.p('      <div id="dc-route-body" class="dc-card-bd">');
    sys.htp.p('        <div class="dc-empty-sm">Select a Document Type to preview the exact approval chain and predicted document number.</div>');
    sys.htp.p('      </div>');
    sys.htp.p('    </section>');

    -- Panel B: Submission Readiness Checklist
    sys.htp.p('    <section class="dc-card">');
    sys.htp.p('      <div class="dc-card-hd"><strong><span class="fa fa-check-square-o" style="color:var(--em);"></span> Submission Readiness</strong></div>');
    sys.htp.p('      <div id="dc-checklist" class="dc-card-bd dc-chk-list"></div>');
    sys.htp.p('    </section>');

    sys.htp.p('  </aside>');
    sys.htp.p('</div>');

    -- Backdrop + Slide-over My Drafts & Returned Drawer
    sys.htp.p('<div id="dc-bdp" class="dc-bdp"></div>');
    sys.htp.p('<aside id="dc-drafts-drw" class="dc-drw" aria-hidden="true">');
    sys.htp.p('  <div class="dc-drw-hd">');
    sys.htp.p('    <strong><span class="fa fa-folder-open-o"></span> My Drafts &amp; Returned Documents</strong>');
    sys.htp.p('    <button type="button" id="dc-drw-close" class="dc-btn dc-btn-xs dc-btn-gh"><span class="fa fa-times"></span></button>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div class="dc-drw-sub">');
    sys.htp.p('    <input type="text" id="dc-drw-q" class="dc-in" placeholder="Search subject, type, doc no..." autocomplete="off">');
    sys.htp.p('    <div class="dc-pills" id="dc-drw-pills">');
    sys.htp.p('      <button type="button" class="dc-pill active" data-f="ALL">All</button>');
    sys.htp.p('      <button type="button" class="dc-pill" data-f="RETURNED">Returned</button>');
    sys.htp.p('      <button type="button" class="dc-pill" data-f="DRAFT">Drafts</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('  <div id="dc-drw-list" class="dc-drw-bd"></div>');
    sys.htp.p('</aside>');

    -- Modal: Submit / Resubmit Confirmation
    sys.htp.p('<div id="dc-submit-modal" class="dc-modal" aria-hidden="true">');
    sys.htp.p('  <div class="dc-modal-box">');
    sys.htp.p('    <div class="dc-drw-hd">');
    sys.htp.p('      <strong id="dc-sm-title"><span class="fa fa-paper-plane"></span> Confirm Document Submission</strong>');
    sys.htp.p('      <button type="button" id="dc-sm-close" class="dc-btn dc-btn-xs dc-btn-gh"><span class="fa fa-times"></span></button>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dc-modal-bd">');
    sys.htp.p('      <div id="dc-sm-err" class="dc-alert" role="alert"></div>');
    sys.htp.p('      <div id="dc-sm-summary" class="dc-sm-summary"></div>');
    sys.htp.p('      <div class="dc-field" style="margin-top:12px;">');
    sys.htp.p('        <label class="dc-lbl" for="dc-sm-comment" id="dc-sm-comment-lbl">Submission Comment (optional)</label>');
    sys.htp.p('        <textarea id="dc-sm-comment" class="dc-ta" maxlength="2000" placeholder="Add a note for the first approver..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dc-modal-ft">');
    sys.htp.p('      <button type="button" id="dc-sm-cancel" class="dc-btn">Cancel</button>');
    sys.htp.p('      <button type="button" id="dc-sm-confirm" class="dc-btn dc-btn-pr"><span class="fa fa-paper-plane"></span> Confirm &amp; Submit</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    -- Modal: Cancel Document Confirmation
    sys.htp.p('<div id="dc-cancel-modal" class="dc-modal" aria-hidden="true">');
    sys.htp.p('  <div class="dc-modal-box">');
    sys.htp.p('    <div class="dc-drw-hd">');
    sys.htp.p('      <strong><span class="fa fa-ban" style="color:var(--rs);"></span> Cancel Document</strong>');
    sys.htp.p('      <button type="button" id="dc-cm-close" class="dc-btn dc-btn-xs dc-btn-gh"><span class="fa fa-times"></span></button>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dc-modal-bd">');
    sys.htp.p('      <div id="dc-cm-err" class="dc-alert" role="alert"></div>');
    sys.htp.p('      <p class="dc-sub" style="margin-bottom:10px;">Cancelling marks this document as <strong>CANCELLED</strong> permanently while keeping its audit trail.</p>');
    sys.htp.p('      <div class="dc-field">');
    sys.htp.p('        <label class="dc-lbl" for="dc-cm-reason">Cancellation Reason <span class="dc-req">*</span></label>');
    sys.htp.p('        <textarea id="dc-cm-reason" class="dc-ta" maxlength="2000" placeholder="Enter reason for cancelling this document..."></textarea>');
    sys.htp.p('      </div>');
    sys.htp.p('    </div>');
    sys.htp.p('    <div class="dc-modal-ft">');
    sys.htp.p('      <button type="button" id="dc-cm-back" class="dc-btn">Keep Document</button>');
    sys.htp.p('      <button type="button" id="dc-cm-confirm" class="dc-btn dc-btn-rs"><span class="fa fa-ban"></span> Confirm Cancel</button>');
    sys.htp.p('    </div>');
    sys.htp.p('  </div>');
    sys.htp.p('</div>');

    sys.htp.p('</div>');
end;
