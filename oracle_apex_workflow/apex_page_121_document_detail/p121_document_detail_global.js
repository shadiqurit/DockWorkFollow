/* ============================================================================
   Page 121 - Document Detail & Approval Action Bar (Global Module)
   Load via: Page 121 -> JavaScript -> Function and Global Variable Declaration
             OR Static Application File (#APP_FILES#p121_document_detail_global.js)
   ============================================================================ */

var DFDocumentDetailPage = (function () {
  "use strict";

  var S = {
    cfg: null,
    boot: null,
    doc: null,
    departments: [],
    urls: {},
    activeTab: "details",
    pendingAction: null,
    busy: false,
    acTimer: null
  };

  function $(id) { return document.getElementById(id); }

  function esc(v) {
    if (v === null || v === undefined) return "";
    return String(v)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function fmtMoney(v, cur) {
    var n = parseFloat(v);
    if (isNaN(n)) return "-";
    return (cur ? cur + " " : "") + n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  function fmtBytes(b) {
    var n = parseFloat(b) || 0;
    if (n < 1024) return n + " B";
    if (n < 1048576) return (n / 1024).toFixed(1) + " KB";
    return (n / 1048576).toFixed(2) + " MB";
  }

  function fmtWait(hours) {
    if (hours === null || hours === undefined) return "-";
    var h = parseFloat(hours);
    if (isNaN(h) || h < 0) h = 0;
    if (h < 1) return Math.max(1, Math.round(h * 60)) + " min";
    if (h < 24) return h.toFixed(1).replace(/\.0$/, "") + " hrs";
    var d = Math.floor(h / 24);
    var rem = Math.round(h - d * 24);
    return d + "d" + (rem > 0 ? " " + rem + "h" : "");
  }

  function statusInfo(st) {
    var map = {
      DRAFT:        { cls: "dd-b-mu", lbl: "Draft" },
      SUBMITTED:    { cls: "dd-b-pr", lbl: "Submitted" },
      IN_PROCESS:   { cls: "dd-b-pr", lbl: "In Process" },
      UNDER_REVIEW: { cls: "dd-b-vi", lbl: "Under Review" },
      RETURNED:     { cls: "dd-b-wn", lbl: "Returned" },
      APPROVED:     { cls: "dd-b-ok", lbl: "Approved" },
      CLOSED:       { cls: "dd-b-ok", lbl: "Closed" },
      REJECTED:     { cls: "dd-b-er", lbl: "Rejected" },
      CANCELLED:    { cls: "dd-b-mu", lbl: "Cancelled" }
    };
    return map[st] || { cls: "dd-b-mu", lbl: st || "-" };
  }

  function callAjax(name, data) {
    return new Promise(function (resolve, reject) {
      apex.server.process(name, data || {}, {
        dataType: "json",
        success: function (res) {
          if (res && res.ok === false) reject(new Error(res.error_msg || "Operation failed."));
          else resolve(res || { ok: true });
        },
        error: function (jqXHR, textStatus, errorThrown) {
          var msg = errorThrown || textStatus || "Server error.";
          try {
            var p = JSON.parse(jqXHR.responseText);
            if (p && (p.error_msg || p.error)) msg = p.error_msg || p.error;
          } catch (e) { /* ignore */ }
          reject(new Error(msg));
        }
      });
    });
  }

  function showAlert(id, kind, msg) {
    var el = $(id);
    if (!el) return;
    if (!msg) { el.className = "dd-alert"; el.innerHTML = ""; return; }
    var ic = kind === "ok" ? "fa-check-circle" : (kind === "info" ? "fa-info-circle" : "fa-times-circle");
    el.className = "dd-alert show dd-alert-" + kind;
    el.innerHTML = '<span class="fa ' + ic + '"></span><span style="flex:1;">' + esc(msg) + '</span>' +
      '<button type="button" class="dd-btn dd-btn-xs dd-btn-gh" onclick="this.parentNode.className=\'dd-alert\'">&times;</button>';
  }

  function setBusy(flag) {
    S.busy = !!flag;
    ["dd-am-confirm", "dd-rm-confirm", "dd-rvm-confirm", "dd-crm-confirm"].forEach(function (id) {
      var el = $(id);
      if (el) el.disabled = S.busy;
    });
  }

  // ---------------------------------------------------------------------------
  // Render Header, Tracking Strip & Action Bar
  // ---------------------------------------------------------------------------
  function renderHeader() {
    var d = S.doc;
    var si = statusInfo(d.current_status);
    $("dd-docno").textContent = d.document_no || ("DRAFT #" + d.document_id);
    $("dd-type-badge").textContent = d.type_name || d.type_code;
    $("dd-status-badge").className = "dd-b " + si.cls;
    $("dd-status-badge").textContent = si.lbl;
    $("dd-ver-badge").textContent = "v" + (d.version_no || 1);

    var pb = $("dd-priority-badge");
    if (d.priority_code && d.priority_code !== "NORMAL") {
      pb.className = "dd-b " + (d.priority_code === "URGENT" ? "dd-b-er" : (d.priority_code === "HIGH" ? "dd-b-wn" : "dd-b-mu"));
      pb.textContent = d.priority_code;
      pb.style.display = "inline-flex";
    } else {
      pb.style.display = "none";
    }

    $("dd-subject").textContent = d.subject || "";
    $("dd-meta-line").textContent = "Initiated by " + (d.creator_name || "-") + " (" + (d.creator_emp_code || "-") + ")" +
      (d.department_name ? " · " + d.department_name : "") +
      (d.company_code ? " · " + d.company_code : "") +
      (d.document_date ? " · Dated " + d.document_date : "");

    var editBtn = $("dd-btn-edit");
    if (d.permissions && d.permissions.can_edit_yn === "Y" && S.urls.p120_edit) {
      editBtn.setAttribute("href", S.urls.p120_edit);
      editBtn.style.display = "inline-flex";
    } else {
      editBtn.style.display = "none";
    }

    // Tab counts
    $("dd-tc-route").textContent = String((d.route_steps || []).length);
    $("dd-tc-tl").textContent = String((d.timeline || []).length);
    $("dd-tc-att").textContent = String((d.attachments || []).length);
    $("dd-tc-ver").textContent = String((d.versions || []).length);
    $("dd-tc-dist").textContent = String((d.distributions || []).length);

    var showDist = d.current_status === "APPROVED" || d.current_status === "CLOSED" || (d.distributions && d.distributions.length > 0);
    $("dd-tab-btn-dist").style.display = showDist ? "inline-flex" : "none";
  }

  function renderTrackingStrip() {
    var d = S.doc;
    var stepTxt = d.current_step_name || (d.current_status === "APPROVED" ? "All Steps Completed" : d.current_status);
    var holderTxt = "-";
    if (d.current_status === "UNDER_REVIEW" && d.active_reviewer_name) {
      holderTxt = d.active_reviewer_name + " (" + d.active_reviewer_code + ") [Reviewer]";
    } else if (d.current_assignee_name) {
      holderTxt = d.current_assignee_name + " (" + d.current_assignee_emp_code + ")";
    } else if (d.current_status === "APPROVED") {
      holderTxt = "Approved " + (d.approved_at || "");
    }

    var prog = (d.total_steps && Number(d.total_steps) > 0)
      ? (Number(d.completed_steps || 0) + " of " + Number(d.total_steps) + " steps completed")
      : "Not yet routed";

    $("dd-track-strip").innerHTML =
      '<div class="dd-tbox"><div class="dd-tbox-l">Current Route Step</div><div class="dd-tbox-v">' + esc(stepTxt) + "</div></div>" +
      '<div class="dd-tbox"><div class="dd-tbox-l">Current Holder</div><div class="dd-tbox-v">' + esc(holderTxt) + "</div></div>" +
      '<div class="dd-tbox"><div class="dd-tbox-l">Route Progress</div><div class="dd-tbox-v">' + esc(prog) + "</div></div>" +
      '<div class="dd-tbox"><div class="dd-tbox-l">Waiting Duration</div><div class="dd-tbox-v">' + esc(fmtWait(d.elapsed_hours)) +
        (d.pending_since ? ' <span class="dd-help">since ' + esc(d.pending_since) + "</span>" : "") + "</div></div>";
  }

  function renderActionBar() {
    var bar = $("dd-action-bar");
    var p = (S.doc && S.doc.permissions) || {};

    if (p.has_workflow_task === "Y") {
      bar.className = "dd-action-bar dd-no-print";
      bar.style.display = "flex";
      var req = p.wf_action_required || "APPROVE";
      var primaryBtn = "";
      if (req === "FORWARD") {
        primaryBtn = '<button type="button" class="dd-btn dd-btn-pr" id="dd-go-forward"><span class="fa fa-share"></span> Forward</button>';
      } else if (req === "RECOMMEND") {
        primaryBtn = '<button type="button" class="dd-btn dd-btn-pr" id="dd-go-recommend"><span class="fa fa-thumbs-o-up"></span> Recommend</button>';
      } else {
        primaryBtn = '<button type="button" class="dd-btn dd-btn-ok" id="dd-go-approve"><span class="fa fa-check-circle"></span> ' +
          (p.wf_is_final_yn === "Y" ? "Final Approve" : "Approve") + "</button>";
      }

      var btns = primaryBtn;
      if (p.wf_can_review_yn === "Y") {
        btns += '<button type="button" class="dd-btn dd-btn-vi" id="dd-go-review"><span class="fa fa-commenting-o"></span> Send for Review</button>';
      }
      if (p.wf_can_return_yn === "Y") {
        btns += '<button type="button" class="dd-btn dd-btn-wn" id="dd-go-return"><span class="fa fa-reply"></span> Return</button>';
      }
      if (p.wf_can_reject_yn === "Y") {
        btns += '<button type="button" class="dd-btn dd-btn-rss" id="dd-go-reject"><span class="fa fa-times-circle"></span> Reject</button>';
      }

      bar.innerHTML = '<div>' +
        '<div style="font-weight:700;font-size:13.5px;"><span class="fa fa-bolt" style="color:var(--pr);"></span> Action Required: Step ' + esc(p.wf_step_no) + " — " + esc(p.wf_step_name) + "</div>" +
        '<div class="dd-help">Assigned ' + esc(p.wf_assigned_at || "") + " &middot; Required Action: <strong>" + esc(req) + "</strong></div>" +
      '</div><div class="dd-row">' + btns + "</div>";

      if ($("dd-go-forward")) $("dd-go-forward").addEventListener("click", function () { openWorkflowModal("FORWARD"); });
      if ($("dd-go-recommend")) $("dd-go-recommend").addEventListener("click", function () { openWorkflowModal("RECOMMEND"); });
      if ($("dd-go-approve")) $("dd-go-approve").addEventListener("click", function () { openWorkflowModal("APPROVE"); });
      if ($("dd-go-reject")) $("dd-go-reject").addEventListener("click", function () { openWorkflowModal("REJECT"); });
      if ($("dd-go-return")) $("dd-go-return").addEventListener("click", openReturnModal);
      if ($("dd-go-review")) $("dd-go-review").addEventListener("click", openReviewModal);
      return;
    }

    if (p.has_review_task === "Y") {
      bar.className = "dd-action-bar rev-mode dd-no-print";
      bar.style.display = "flex";
      bar.innerHTML = '<div style="flex:1;">' +
        '<div style="font-weight:700;font-size:13.5px;color:var(--vi);"><span class="fa fa-commenting-o"></span> Review Requested by ' + esc(p.rev_requested_by || "-") + "</div>" +
        '<div style="font-size:12.5px;margin-top:3px;"><strong>Instruction:</strong> ' + esc(p.rev_instruction || "-") +
          (p.rev_due_at ? ' &middot; <span class="dd-b dd-b-wn">Due ' + esc(p.rev_due_at) + "</span>" : "") + "</div>" +
      '</div><div class="dd-row">' +
        '<button type="button" class="dd-btn dd-btn-ok" id="dd-go-crev"><span class="fa fa-check"></span> Complete Review</button>' +
      "</div>";
      $("dd-go-crev").addEventListener("click", openCompleteReviewModal);
      return;
    }

    if (p.my_distribution_id && p.my_delivery_status !== "ACKNOWLEDGED") {
      bar.className = "dd-action-bar dist-mode dd-no-print";
      bar.style.display = "flex";
      bar.innerHTML = '<div>' +
        '<div style="font-weight:700;font-size:13.5px;color:var(--em);"><span class="fa fa-envelope-open-o"></span> Approved Document Shared With You</div>' +
        '<div class="dd-help">Delivery Status: ' + esc(p.my_delivery_status) + "</div>" +
      '</div><div class="dd-row">' +
        '<button type="button" class="dd-btn dd-btn-ok" id="dd-go-ack"><span class="fa fa-check-circle"></span> Acknowledge Receipt</button>' +
      "</div>";
      $("dd-go-ack").addEventListener("click", function () {
        callAjax(S.cfg.callbacks.acknowledgeDistribution, { x01: p.my_distribution_id, x02: S.doc.document_id })
          .then(function (res) {
            if (res.document) { S.doc = res.document; renderAll(); }
            showAlert("dd-page-alert", "ok", res.message || "Receipt acknowledged.");
          })
          .catch(function (e) { showAlert("dd-page-alert", "err", e.message); });
      });
      return;
    }

    bar.style.display = "none";
  }

  // ---------------------------------------------------------------------------
  // Render 6 Tab Panels
  // ---------------------------------------------------------------------------
  function renderDetailsTab() {
    var d = S.doc;
    var html = '<section class="dd-card"><div class="dd-card-hd"><strong>Metadata &amp; Organization Scope</strong><span class="dd-help">Confidentiality: ' + esc(d.confidentiality_level) + '</span></div><div class="dd-card-bd">' +
      '<div class="dd-meta-grid">' +
        '<div class="dd-meta-box"><div class="dd-help">Company</div><strong>' + esc(d.company_name || d.company_code || "-") + "</strong></div>" +
        '<div class="dd-meta-box"><div class="dd-help">Unit / Branch</div><strong>' + esc(d.unit_name || "-") + "</strong></div>" +
        '<div class="dd-meta-box"><div class="dd-help">Location</div><strong>' + esc(d.location_name || "-") + "</strong></div>" +
        '<div class="dd-meta-box"><div class="dd-help">Department</div><strong>' + esc(d.department_name || "-") + "</strong></div>" +
      "</div>" +
      '<div style="font-size:12.5px;font-weight:700;margin-bottom:8px;">Document Content</div>' +
      '<div class="dd-body-prose">' + (d.body_clob || '<span class="dd-help">No narrative body provided.</span>') + "</div>" +
    "</div></section>";

    if (d.is_purchase_yn === "Y") {
      var p = d.purchase || {};
      var lines = d.purchase_items || [];
      html += '<section class="dd-card"><div class="dd-card-hd"><strong><span class="fa fa-shopping-cart" style="color:var(--vi);"></span> Procurement Details</strong><span class="dd-b dd-b-ok">' + esc(fmtMoney(d.total_amount, d.currency_code)) + '</span></div><div class="dd-card-bd">' +
        '<div class="dd-meta-grid">' +
          '<div class="dd-meta-box"><div class="dd-help">Primary Item</div><strong>' + esc(d.primary_item_name || "-") + "</strong></div>" +
          '<div class="dd-meta-box"><div class="dd-help">Purchase Type</div><strong>' + esc(p.purchase_type || "-") + "</strong></div>" +
          '<div class="dd-meta-box"><div class="dd-help">Approx. Amount</div><strong>' + esc(fmtMoney(d.total_amount, d.currency_code)) + "</strong></div>" +
          '<div class="dd-meta-box"><div class="dd-help">Required By</div><strong>' + esc(p.required_date || "-") + "</strong></div>" +
        "</div>";
      if (p.purpose) {
        html += '<div style="margin-bottom:14px;font-size:13px;"><strong>Purpose / Justification:</strong> ' + esc(p.purpose) + "</div>";
      }
      if (lines.length) {
        html += '<div class="dd-tbl-wrap"><table class="dd-tbl"><thead><tr><th>Item</th><th>Specification</th><th style="text-align:right;">Qty</th><th style="text-align:right;">Unit Price</th><th style="text-align:right;">Total</th></tr></thead><tbody>' +
          lines.map(function (ln) {
            return "<tr><td><strong>" + esc(ln.item_name) + '</strong> <span class="dd-help">(' + esc(ln.item_code) + ")</span></td>" +
              "<td>" + esc(ln.description || "-") + "</td>" +
              '<td class="dd-mono" style="text-align:right;">' + esc(ln.qty) + "</td>" +
              '<td class="dd-mono" style="text-align:right;">' + esc(fmtMoney(ln.unit_price)) + "</td>" +
              '<td class="dd-mono" style="text-align:right;font-weight:700;">' + esc(fmtMoney(ln.total_amount)) + "</td></tr>";
          }).join("") +
        "</tbody></table></div>";
      }
      html += "</div></section>";
    }

    var atts = d.attachments || [];
    if (atts.length) {
      html += buildAttachmentsCardHtml(atts);
    }

    $("dd-panel-details").innerHTML = html;
    bindAttachmentButtons($("dd-panel-details"));
  }

  function renderRouteTab() {
    var steps = (S.doc && S.doc.route_steps) || [];
    if (!steps.length) {
      $("dd-panel-route").innerHTML = '<section class="dd-card"><div class="dd-empty">No approval route snapshotted yet.</div></section>';
      return;
    }
    var html = '<section class="dd-card"><div class="dd-card-hd"><strong>Approval Route (Version ' + esc(S.doc.version_no) + ')</strong><span class="dd-help">Snapshotted at submission</span></div><div class="dd-card-bd"><div class="dd-stepper">';
    for (var i = 0; i < steps.length; i++) {
      var st = steps[i];
      var bCls = st.status === "COMPLETED" ? "dd-b-ok" : (st.status === "ACTIVE" ? "dd-b-pr" : (st.status === "RETURNED" ? "dd-b-wn" : "dd-b-mu"));
      html += '<div class="dd-step st-' + esc(st.status) + '">' +
        '<div class="dd-row" style="justify-content:space-between;">' +
          '<strong>' + esc(st.step_no) + ". " + esc(st.step_name) + (st.is_final_yn === "Y" ? ' <span class="dd-b dd-b-ok">Final Authority</span>' : "") + "</strong>" +
          '<span class="dd-b ' + bCls + '">' + esc(st.status === "ACTIVE" ? "WAITING HERE" : st.status) + "</span>" +
        "</div>" +
        '<div style="margin-top:4px;font-size:13px;"><span class="fa fa-user-o"></span> <strong>' + esc(st.assigned_employee_name || "-") + "</strong> (" + esc(st.assigned_emp_code || "-") + ")" +
          (st.assigned_designation ? ' <span class="dd-help">&middot; ' + esc(st.assigned_designation) + "</span>" : "") + "</div>" +
        '<div class="dd-help">' + (st.role_name ? "Role: " + esc(st.role_name) + " &middot; " : "") + "Action: " + esc(st.action_required) + "</div>" +
        (st.delegated_from_name ? '<div class="dd-help" style="color:#b45309;"><span class="fa fa-exchange"></span> Delegated from ' + esc(st.delegated_from_name) + "</div>" : "") +
        (st.started_at || st.completed_at ? '<div class="dd-help" style="margin-top:4px;">' + (st.started_at ? "Started: " + esc(st.started_at) : "") + (st.completed_at ? " &middot; Completed: " + esc(st.completed_at) : "") + "</div>" : "") +
      "</div>";
    }
    html += "</div></div></section>";
    $("dd-panel-route").innerHTML = html;
  }

  function renderTimelineTab() {
    var tl = (S.doc && S.doc.timeline) || [];
    if (!tl.length) {
      $("dd-panel-timeline").innerHTML = '<section class="dd-card"><div class="dd-empty">No history entries recorded.</div></section>';
      return;
    }
    var html = '<section class="dd-card"><div class="dd-card-hd"><strong>Immutable Audit Timeline</strong><span class="dd-help">Newest first</span></div><div class="dd-card-bd"><div class="dd-tl">';
    for (var i = 0; i < tl.length; i++) {
      var ev = tl[i];
      html += '<div class="dd-tl-item">' +
        '<div class="dd-row" style="justify-content:space-between;">' +
          '<div class="dd-row"><span class="dd-b dd-b-in">' + esc(ev.action_type) + "</span>" +
            (ev.from_status || ev.to_status ? '<span class="dd-help">' + esc(ev.from_status || "") + " &rarr; " + esc(ev.to_status || "") + "</span>" : "") +
          '</div><span class="dd-help">' + esc(ev.action_at) + "</span>" +
        "</div>" +
        '<div style="margin-top:5px;font-size:13px;"><strong>' + esc(ev.action_by_name || "-") + "</strong>" +
          (ev.action_by_designation ? ' <span class="dd-help">(' + esc(ev.action_by_designation) + ")</span>" : "") +
          (ev.action_to_name ? ' &rarr; <strong>' + esc(ev.action_to_name) + "</strong>" : "") +
          (ev.step_name ? ' <span class="dd-help">[' + esc(ev.step_name) + "]</span>" : "") + "</div>" +
        (ev.comments ? '<div class="dd-tl-cmt">' + esc(ev.comments) + "</div>" : "") +
      "</div>";
    }
    html += "</div></div></section>";
    $("dd-panel-timeline").innerHTML = html;
  }

  function attachmentUrl(attId, inlineYn) {
    return apex.server.url({
      p_request: "APPLICATION_PROCESS=" + S.cfg.callbacks.downloadAttachment,
      x01: attId,
      x02: inlineYn ? "Y" : "N"
    });
  }

  function classifyAttachmentPreview(att) {
    var mime = String((att && att.mime_type) || "").toLowerCase();
    var name = String((att && att.file_name) || "").toLowerCase();
    var extMatch = name.match(/\.([a-z0-9]+)$/);
    var ext = extMatch ? extMatch[1] : "";

    if (mime.indexOf("image/") === 0 || /^(png|jpe?g|gif|webp|bmp|svg)$/.test(ext)) {
      return "image";
    }
    if (mime === "application/pdf" || ext === "pdf") {
      return "pdf";
    }
    if (mime.indexOf("text/") === 0 || mime === "application/json" || mime === "application/xml" || /^(txt|csv|log|json|xml|html?)$/.test(ext)) {
      return "text";
    }
    return "unsupported";
  }

  function buildAttachmentsCardHtml(atts) {
    return '<section class="dd-card"><div class="dd-card-hd"><strong><span class="fa fa-paperclip" style="color:var(--pr);"></span> Supporting Attachments (' + atts.length + ')</strong><span class="dd-help">Preview or download files</span></div><div class="dd-card-bd"><div class="dd-tbl-wrap"><table class="dd-tbl">' +
      '<thead><tr><th>File Name</th><th>Type</th><th>Version</th><th>Size</th><th>Uploaded</th><th style="text-align:right;">Actions</th></tr></thead><tbody>' +
      atts.map(function (a) {
        return "<tr><td><strong>" + esc(a.file_name) + "</strong></td>" +
          '<td><span class="dd-b dd-b-mu">' + esc(a.attachment_type || "-") + "</span></td>" +
          "<td>v" + esc(a.version_no) + "</td>" +
          '<td class="dd-mono">' + esc(fmtBytes(a.file_size)) + "</td>" +
          '<td class="dd-help">' + esc(a.uploaded_by) + " &middot; " + esc(a.uploaded_at) + "</td>" +
          '<td style="text-align:right;white-space:nowrap;">' +
            '<button type="button" class="dd-btn dd-btn-xs dd-prev-att" data-att="' + esc(a.attachment_id) + '"><span class="fa fa-eye"></span> Preview</button> ' +
            '<button type="button" class="dd-btn dd-btn-xs dd-btn-pr dd-dl-att" data-att="' + esc(a.attachment_id) + '"><span class="fa fa-download"></span> Download</button>' +
          "</td></tr>";
      }).join("") +
    "</tbody></table></div></div></section>";
  }

  function bindAttachmentButtons(container) {
    if (!container) return;
    container.querySelectorAll(".dd-prev-att").forEach(function (btn) {
      btn.addEventListener("click", function () {
        openAttachmentPreviewModal(this.getAttribute("data-att"));
      });
    });
    container.querySelectorAll(".dd-dl-att").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var id = this.getAttribute("data-att");
        window.location.href = attachmentUrl(id, false);
      });
    });
  }

  function openAttachmentPreviewModal(attId) {
    var atts = (S.doc && S.doc.attachments) || [];
    var att = null;
    for (var i = 0; i < atts.length; i++) {
      if (String(atts[i].attachment_id) === String(attId)) { att = atts[i]; break; }
    }
    if (!att) return;

    var inlineUrl = attachmentUrl(att.attachment_id, true);
    var dlUrl = attachmentUrl(att.attachment_id, false);
    var kind = classifyAttachmentPreview(att);

    if (!$("dd-prev-modal")) {
      window.open(inlineUrl, "_blank");
      return;
    }

    $("dd-pm-title").textContent = att.file_name || "Attachment Preview";
    $("dd-pm-meta").textContent = [
      att.attachment_type || "File",
      "v" + att.version_no,
      fmtBytes(att.file_size),
      att.uploaded_by ? "Uploaded by " + att.uploaded_by : ""
    ].filter(Boolean).join(" · ");

    $("dd-pm-newtab").setAttribute("href", inlineUrl);
    $("dd-pm-dl").setAttribute("href", dlUrl);

    var body = $("dd-pm-body");
    if (kind === "image") {
      body.innerHTML = '<img class="dd-prev-img" src="' + esc(inlineUrl) + '" alt="' + esc(att.file_name) + '">';
    } else if (kind === "pdf" || kind === "text") {
      body.innerHTML = '<iframe class="dd-prev-frame" src="' + esc(inlineUrl) + '" title="' + esc(att.file_name) + '"></iframe>';
    } else {
      body.innerHTML = '<div class="dd-prev-fallback">' +
        '<div style="font-size:32px;color:var(--mu);margin-bottom:8px;"><span class="fa fa-file-o"></span></div>' +
        '<div style="font-weight:700;font-size:14px;margin-bottom:4px;">' + esc(att.file_name) + "</div>" +
        '<div class="dd-help" style="margin-bottom:14px;">In-browser preview is not available for this file format (' + esc(att.mime_type || "binary file") + '). You can download it to view locally.</div>' +
        '<a href="' + esc(dlUrl) + '" class="dd-btn dd-btn-pr"><span class="fa fa-download"></span> Download File</a>' +
      "</div>";
    }

    openModal("dd-prev-modal");
  }

  function renderAttachmentsTab() {
    var atts = (S.doc && S.doc.attachments) || [];
    if (!atts.length) {
      $("dd-panel-attachments").innerHTML = '<section class="dd-card"><div class="dd-empty">No attachments uploaded for this document.</div></section>';
      return;
    }
    $("dd-panel-attachments").innerHTML = buildAttachmentsCardHtml(atts);
    bindAttachmentButtons($("dd-panel-attachments"));
  }

  function renderVersionsTab() {
    var vers = (S.doc && S.doc.versions) || [];
    if (!vers.length) {
      $("dd-panel-versions").innerHTML = '<section class="dd-card"><div class="dd-empty">No version snapshots exist yet (created upon submission).</div></section>';
      return;
    }
    var html = '<section class="dd-card"><div class="dd-card-hd"><strong>Immutable Version Snapshots</strong></div><div class="dd-card-bd"><div class="dd-tl">';
    for (var i = 0; i < vers.length; i++) {
      var v = vers[i];
      html += '<div class="dd-tl-item">' +
        '<div class="dd-row" style="justify-content:space-between;">' +
          '<div class="dd-row"><span class="dd-b dd-b-pr">Version ' + esc(v.version_no) + "</span><strong>" + esc(v.subject) + "</strong></div>" +
          '<span class="dd-help">' + esc(v.created_by) + " &middot; " + esc(v.created_at) + "</span>" +
        "</div>" +
        (v.change_reason ? '<div class="dd-help" style="margin-top:4px;"><strong>Reason:</strong> ' + esc(v.change_reason) + "</div>" : "") +
        (v.total_amount !== null && v.total_amount !== undefined ? '<div class="dd-help">Amount: <strong>' + esc(fmtMoney(v.total_amount, S.doc.currency_code)) + "</strong></div>" : "") +
      "</div>";
    }
    html += "</div></div></section>";
    $("dd-panel-versions").innerHTML = html;
  }

  function renderDistributionTab() {
    var d = S.doc;
    var dists = d.distributions || [];
    var canDist = d.permissions && d.permissions.can_distribute_yn === "Y";
    var html = "";

    if (canDist) {
      var deptOpts = '<option value="">-- Select Department --</option>' + S.departments.map(function (dep) {
        return '<option value="' + esc(dep.id) + '">' + esc(dep.label) + "</option>";
      }).join("");

      html += '<section class="dd-card dd-no-print"><div class="dd-card-hd"><strong><span class="fa fa-share-alt" style="color:var(--em);"></span> Distribute Approved Document Internally</strong></div><div class="dd-card-bd">' +
        '<div id="dd-dist-err" class="dd-alert" role="alert"></div>' +
        '<div class="dd-meta-grid" style="grid-template-columns:1fr 2fr 2fr auto;align-items:end;margin-bottom:0;">' +
          '<div class="dd-field"><label class="dd-lbl" for="dd-dist-type">Recipient Type</label><select id="dd-dist-type" class="dd-sel"><option value="EMPLOYEE">Employee</option><option value="DEPARTMENT">Department</option></select></div>' +
          '<div id="dd-dist-emp-wrap" class="dd-field" style="position:relative;"><label class="dd-lbl" for="dd-dist-emp-q">Employee</label><input type="text" id="dd-dist-emp-q" class="dd-in" placeholder="Search employee..." autocomplete="off"><input type="hidden" id="dd-dist-emp-id"><div id="dd-dist-ac" class="dd-ac" style="display:none;"></div></div>' +
          '<div id="dd-dist-dept-wrap" class="dd-field" style="display:none;"><label class="dd-lbl" for="dd-dist-dept">Department</label><select id="dd-dist-dept" class="dd-sel">' + deptOpts + "</select></div>" +
          '<div class="dd-field"><label class="dd-lbl" for="dd-dist-msg">Note (optional)</label><input type="text" id="dd-dist-msg" class="dd-in" maxlength="500" placeholder="For information / action..."></div>' +
          '<button type="button" id="dd-dist-send" class="dd-btn dd-btn-ok"><span class="fa fa-paper-plane"></span> Send</button>' +
        "</div>" +
      "</div></section>";
    }

    html += '<section class="dd-card"><div class="dd-card-hd"><strong>Distribution Log</strong></div><div class="dd-card-bd">';
    if (!dists.length) {
      html += '<div class="dd-empty">This document has not been distributed yet.</div>';
    } else {
      html += '<div class="dd-tbl-wrap"><table class="dd-tbl"><thead><tr><th>Recipient</th><th>Type</th><th>Sent By</th><th>Status</th><th>Message</th></tr></thead><tbody>' +
        dists.map(function (x) {
          var rec = x.recipient_type === "EMPLOYEE"
            ? esc(x.recipient_emp_name || "-") + " (" + esc(x.recipient_emp_code || "-") + ")"
            : esc(x.recipient_dept_name || "-");
          var stCls = x.delivery_status === "ACKNOWLEDGED" ? "dd-b-ok" : (x.delivery_status === "READ" ? "dd-b-pr" : "dd-b-mu");
          return "<tr><td><strong>" + rec + "</strong></td>" +
            '<td><span class="dd-b dd-b-mu">' + esc(x.recipient_type) + "</span></td>" +
            '<td class="dd-help">' + esc(x.sent_by_name) + " &middot; " + esc(x.sent_at) + "</td>" +
            '<td><span class="dd-b ' + stCls + '">' + esc(x.delivery_status) + "</span>" + (x.acknowledged_at ? '<div class="dd-help">' + esc(x.acknowledged_at) + "</div>" : "") + "</td>" +
            "<td>" + esc(x.message || "-") + "</td></tr>";
        }).join("") +
      "</tbody></table></div>";
    }
    html += "</div></section>";

    $("dd-panel-distribution").innerHTML = html;

    if (canDist) {
      $("dd-dist-type").addEventListener("change", function () {
        var isEmp = this.value === "EMPLOYEE";
        $("dd-dist-emp-wrap").style.display = isEmp ? "flex" : "none";
        $("dd-dist-dept-wrap").style.display = isEmp ? "none" : "flex";
      });
      bindEmployeeAutocomplete("dd-dist-emp-q", "dd-dist-emp-id", "dd-dist-ac");
      $("dd-dist-send").addEventListener("click", function () {
        showAlert("dd-dist-err", "", "");
        var rtype = $("dd-dist-type").value;
        var empId = $("dd-dist-emp-id").value;
        var deptId = $("dd-dist-dept").value;
        var msg = ($("dd-dist-msg").value || "").trim();
        if (rtype === "EMPLOYEE" && !empId) { showAlert("dd-dist-err", "err", "Please select an employee from the search list."); return; }
        if (rtype === "DEPARTMENT" && !deptId) { showAlert("dd-dist-err", "err", "Please select a department."); return; }

        callAjax(S.cfg.callbacks.distributeDocument, {
          x01: S.doc.document_id, x02: rtype, x03: rtype === "EMPLOYEE" ? empId : "", x04: rtype === "DEPARTMENT" ? deptId : "", x05: msg
        }).then(function (res) {
          if (res.document) { S.doc = res.document; renderAll(); }
          showAlert("dd-page-alert", "ok", res.message || "Distributed.");
        }).catch(function (e) { showAlert("dd-dist-err", "err", e.message); });
      });
    }
  }

  function renderAll() {
    renderHeader();
    renderTrackingStrip();
    renderActionBar();
    renderDetailsTab();
    renderRouteTab();
    renderTimelineTab();
    renderAttachmentsTab();
    renderVersionsTab();
    renderDistributionTab();
  }

  // ---------------------------------------------------------------------------
  // Employee Autocomplete
  // ---------------------------------------------------------------------------
  function bindEmployeeAutocomplete(inputId, hiddenId, listId) {
    var inp = $(inputId);
    var hid = $(hiddenId);
    var box = $(listId);
    if (!inp || !hid || !box) return;

    function runSearch(term) {
      callAjax(S.cfg.callbacks.searchEmployees, { x01: term })
        .then(function (res) {
          var emps = res.items || res.employees || [];
          if (!emps.length) {
            box.innerHTML = '<div class="dd-ac-item dd-help">No active employees matched.</div>';
            box.style.display = "block";
            return;
          }
          box.innerHTML = emps.map(function (e) {
            var eid = e.id !== undefined ? e.id : e.employee_id;
            var ename = e.name || e.employee_name || "";
            var ecode = e.code || e.employee_code || "";
            var elbl = e.label || (ename + (ecode ? " (" + ecode + ")" : ""));
            return '<div class="dd-ac-item" data-id="' + esc(eid) + '" data-lbl="' + esc(elbl) + '">' +
              "<strong>" + esc(ename) + "</strong>" + (ecode ? " (" + esc(ecode) + ")" : "") +
              (e.designation_name ? '<div class="dd-help">' + esc(e.designation_name) + (e.department_name ? " &middot; " + esc(e.department_name) : "") + "</div>" : "") +
            "</div>";
          }).join("");
          box.style.display = "block";
          box.querySelectorAll(".dd-ac-item[data-id]").forEach(function (it) {
            it.addEventListener("click", function () {
              hid.value = this.getAttribute("data-id");
              inp.value = this.getAttribute("data-lbl");
              box.style.display = "none";
            });
          });
        })
        .catch(function () { box.style.display = "none"; });
    }

    inp.addEventListener("focus", function () {
      if (!hid.value) runSearch((this.value || "").trim());
    });

    inp.addEventListener("input", function () {
      hid.value = "";
      var term = (this.value || "").trim();
      if (S.acTimer) clearTimeout(S.acTimer);
      S.acTimer = setTimeout(function () { runSearch(term); }, 220);
    });

    document.addEventListener("click", function (ev) {
      if (!inp.contains(ev.target) && !box.contains(ev.target)) {
        box.style.display = "none";
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Modals
  // ---------------------------------------------------------------------------
  function closeModals() {
    $("dd-bdp").classList.remove("open");
    ["dd-act-modal", "dd-ret-modal", "dd-rev-modal", "dd-crev-modal", "dd-prev-modal"].forEach(function (id) {
      var m = $(id);
      if (m) { m.classList.remove("open"); m.setAttribute("aria-hidden", "true"); }
    });
    if ($("dd-pm-body")) $("dd-pm-body").innerHTML = "";
  }

  function openModal(id) {
    $("dd-bdp").classList.add("open");
    var m = $(id);
    if (m) { m.classList.add("open"); m.setAttribute("aria-hidden", "false"); }
  }

  function openWorkflowModal(action) {
    S.pendingAction = action;
    showAlert("dd-am-err", "", "");
    $("dd-am-cmt").value = "";
    var reqCmt = (action === "RECOMMEND" || action === "REJECT");
    var titles = { FORWARD: "Forward Document", RECOMMEND: "Recommend Document", APPROVE: "Approve Document", REJECT: "Reject Document" };
    var descs = {
      FORWARD: "Forward this document to the next step in the approval chain.",
      RECOMMEND: "Record your recommendation and advance to the next approver.",
      APPROVE: (S.doc.permissions.wf_is_final_yn === "Y")
        ? "Grant FINAL APPROVAL. The document status will become APPROVED."
        : "Record your approval and advance to the next authority in the cumulative ladder.",
      REJECT: "Permanently REJECT this document. All pending workflow tasks will be cancelled."
    };
    $("dd-am-title").textContent = titles[action] || action;
    $("dd-am-desc").textContent = descs[action] || "";
    $("dd-am-cmt-lbl").innerHTML = reqCmt ? 'Remarks <span class="dd-req">*</span>' : "Remarks (optional)";
    $("dd-am-confirm").className = "dd-btn " + (action === "REJECT" ? "dd-btn-rs" : (action === "APPROVE" ? "dd-btn-ok" : "dd-btn-pr"));
    $("dd-am-confirm").textContent = "Confirm " + action.charAt(0) + action.slice(1).toLowerCase();
    openModal("dd-act-modal");
  }

  function openReturnModal() {
    showAlert("dd-rm-err", "", "");
    $("dd-rm-reason").value = "";
    var targets = (S.doc && S.doc.return_targets) || [];
    $("dd-rm-route").innerHTML = targets.length
      ? targets.map(function (t) { return '<option value="' + esc(t.route_id) + '">' + esc(t.label) + "</option>"; }).join("")
      : '<option value="">-- No earlier steps available --</option>';
    $("dd-rm-mode").value = "CREATOR";
    $("dd-rm-step-wrap").style.display = "none";
    openModal("dd-ret-modal");
  }

  function openReviewModal() {
    showAlert("dd-rvm-err", "", "");
    $("dd-rvm-emp-q").value = "";
    $("dd-rvm-emp-id").value = "";
    $("dd-rvm-due").value = "";
    $("dd-rvm-inst").value = "";
    $("dd-rvm-ac").style.display = "none";
    openModal("dd-rev-modal");
  }

  function openCompleteReviewModal() {
    showAlert("dd-crm-err", "", "");
    $("dd-crm-cmt").value = "";
    openModal("dd-crev-modal");
  }

  // ---------------------------------------------------------------------------
  // Event Binding & Init
  // ---------------------------------------------------------------------------
  function bindEvents() {
    $("dd-bdp").addEventListener("click", closeModals);
    document.querySelectorAll(".dd-m-close").forEach(function (b) { b.addEventListener("click", closeModals); });
    $("dd-btn-print").addEventListener("click", function () {
      if (S.urls && S.urls.p150_print) {
        window.open(S.urls.p150_print, "_blank");
      } else {
        window.print();
      }
    });
    $("dd-btn-refresh").addEventListener("click", function () {
      if (!S.doc) return;
      callAjax(S.cfg.callbacks.getDetail, { x01: S.doc.document_id })
        .then(function (res) { if (res.document) { S.doc = res.document; renderAll(); } })
        .catch(function (e) { showAlert("dd-page-alert", "err", e.message); });
    });

    document.querySelectorAll("#dd-tabs .dd-tab").forEach(function (tab) {
      tab.addEventListener("click", function () {
        S.activeTab = this.getAttribute("data-tab");
        document.querySelectorAll("#dd-tabs .dd-tab").forEach(function (t) { t.classList.toggle("active", t === tab); });
        ["details", "route", "timeline", "attachments", "versions", "distribution"].forEach(function (name) {
          $("dd-panel-" + name).style.display = (name === S.activeTab) ? "block" : "none";
        });
      });
    });

    $("dd-am-confirm").addEventListener("click", function () {
      var cmt = ($("dd-am-cmt").value || "").trim();
      if ((S.pendingAction === "RECOMMEND" || S.pendingAction === "REJECT") && !cmt) {
        showAlert("dd-am-err", "err", "Remarks are required for this action.");
        return;
      }
      setBusy(true);
      callAjax(S.cfg.callbacks.workflowAction, { x01: S.doc.document_id, x02: S.pendingAction, x03: cmt })
        .then(function (res) {
          setBusy(false);
          closeModals();
          if (res.document) { S.doc = res.document; renderAll(); }
          showAlert("dd-page-alert", "ok", res.message || "Action completed.");
        })
        .catch(function (e) { setBusy(false); showAlert("dd-am-err", "err", e.message); });
    });

    $("dd-rm-mode").addEventListener("change", function () {
      $("dd-rm-step-wrap").style.display = (this.value === "SPECIFIC") ? "flex" : "none";
    });

    $("dd-rm-confirm").addEventListener("click", function () {
      var mode = $("dd-rm-mode").value;
      var routeId = mode === "SPECIFIC" ? $("dd-rm-route").value : "";
      var reason = ($("dd-rm-reason").value || "").trim();
      if (!reason) { showAlert("dd-rm-err", "err", "Return reason is required."); return; }
      if (mode === "SPECIFIC" && !routeId) { showAlert("dd-rm-err", "err", "Please choose an earlier step."); return; }
      setBusy(true);
      callAjax(S.cfg.callbacks.returnDocument, { x01: S.doc.document_id, x02: mode, x03: routeId, x04: reason })
        .then(function (res) {
          setBusy(false);
          closeModals();
          if (res.document) { S.doc = res.document; renderAll(); }
          showAlert("dd-page-alert", "ok", res.message || "Document returned.");
        })
        .catch(function (e) { setBusy(false); showAlert("dd-rm-err", "err", e.message); });
    });

    bindEmployeeAutocomplete("dd-rvm-emp-q", "dd-rvm-emp-id", "dd-rvm-ac");
    $("dd-rvm-confirm").addEventListener("click", function () {
      var empId = $("dd-rvm-emp-id").value;
      var due = $("dd-rvm-due").value || "";
      var inst = ($("dd-rvm-inst").value || "").trim();
      if (!empId) { showAlert("dd-rvm-err", "err", "Please select an active reviewer from the search list."); return; }
      if (!inst) { showAlert("dd-rvm-err", "err", "Review instruction is required."); return; }
      setBusy(true);
      callAjax(S.cfg.callbacks.requestReview, { x01: S.doc.document_id, x02: empId, x03: due, x04: inst })
        .then(function (res) {
          setBusy(false);
          closeModals();
          if (res.document) { S.doc = res.document; renderAll(); }
          showAlert("dd-page-alert", "ok", res.message || "Review request sent.");
        })
        .catch(function (e) { setBusy(false); showAlert("dd-rvm-err", "err", e.message); });
    });

    $("dd-crm-confirm").addEventListener("click", function () {
      var cmt = ($("dd-crm-cmt").value || "").trim();
      if (!cmt) { showAlert("dd-crm-err", "err", "Review remarks are required."); return; }
      setBusy(true);
      callAjax(S.cfg.callbacks.completeReview, { x01: S.doc.document_id, x02: cmt })
        .then(function (res) {
          setBusy(false);
          closeModals();
          if (res.document) { S.doc = res.document; renderAll(); }
          showAlert("dd-page-alert", "ok", res.message || "Review completed.");
        })
        .catch(function (e) { setBusy(false); showAlert("dd-crm-err", "err", e.message); });
    });
  }

  function init(cfg) {
    S.cfg = cfg || { callbacks: {} };
    var el = $("df-dd-init-data");
    if (!el) return;

    try {
      S.boot = JSON.parse(el.textContent || "{}");
    } catch (e) {
      showAlert("dd-page-alert", "err", "Failed to parse Page 121 bootstrap data.");
      return;
    }

    S.urls = S.boot.urls || {};
    if (S.urls.p133_tracking) {
      $("dd-link-back").setAttribute("href", S.urls.p133_tracking);
      $("dd-err-back").setAttribute("href", S.urls.p133_tracking);
    }

    if (!S.boot.ok || !S.boot.document) {
      $("dd-error-msg").textContent = S.boot.error_msg || "Document could not be loaded.";
      $("dd-error-state").style.display = "block";
      return;
    }

    S.doc = S.boot.document;
    S.departments = S.boot.departments || [];
    $("dd-shell").style.display = "block";

    bindEvents();
    renderAll();
  }

  return { init: init };
})();
