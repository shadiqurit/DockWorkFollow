/* ============================================================================
   Page 150 - Official Printable Document & Approval Sheet (Global Module)
   Load via: Page 150 -> JavaScript -> Function and Global Variable Declaration
             OR Static Application File (#APP_FILES#p150_print_sheet_global.js)
   ============================================================================ */

var DFPrintSheetPage = (function () {
  "use strict";

  var S = {
    cfg: null,
    boot: null,
    sheet: null,
    urls: {}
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

  function getMonogram(companyName, companyCode) {
    if (companyCode && companyCode.length <= 4) return companyCode.toUpperCase();
    var words = String(companyName || "DF").replace(/[^A-Za-z0-9\s]/g, "").trim().split(/\s+/);
    var skip = { THE: 1, OF: 1, AND: 1, PLC: 1, LTD: 1, LIMITED: 1 };
    var letters = [];
    for (var i = 0; i < words.length && letters.length < 2; i++) {
      var w = words[i].toUpperCase();
      if (w && !skip[w]) letters.push(w.charAt(0));
    }
    return letters.join("") || "DF";
  }

  function filterOfficialActions(hist) {
    var allowed = {
      CREATED: 1,
      FORWARDED: 1,
      RECOMMENDED: 1,
      APPROVED: 1,
      RETURNED: 1,
      RESUBMITTED: 1,
      REJECTED: 1,
      CANCELLED: 1,
      REVIEW_REQUESTED: 1,
      REVIEWED: 1
    };
    var out = [];
    var seenCreated = false;
    for (var i = 0; i < (hist || []).length; i++) {
      var item = hist[i];
      var code = String(item.action || "").trim().toUpperCase();
      if (!allowed[code]) continue;
      if (code === "CREATED") {
        if (seenCreated) continue;
        seenCreated = true;
      }
      out.push(item);
    }
    return out;
  }

  function formatActionMeta(rawAction) {
    var code = String(rawAction || "").trim().toUpperCase();
    if (code === "APPROVE" || code === "APPROVED" || code === "FINAL_APPROVE") {
      return { label: "Approved", cls: "act-approved" };
    }
    if (code === "FORWARD" || code === "FORWARDED" || code === "VERIFY" || code === "VERIFIED" || code === "CHECK" || code === "CHECKED") {
      return { label: "Forwarded", cls: "act-forwarded" };
    }
    if (code === "RECOMMEND" || code === "RECOMMENDED") {
      return { label: "Recommended", cls: "act-forwarded" };
    }
    if (code === "REVIEW_REQUESTED") {
      return { label: "Sent for Review", cls: "act-review-req" };
    }
    if (code === "REVIEW" || code === "REVIEWED") {
      return { label: "Reviewed", cls: "act-reviewed" };
    }
    if (code === "CREATE" || code === "CREATED" || code === "SUBMIT" || code === "SUBMITTED" || code === "INITIATE") {
      return { label: "Created", cls: "act-created" };
    }
    if (code === "RETURN" || code === "RETURNED" || code === "RESUBMIT" || code === "RESUBMITTED") {
      return { label: code.indexOf("RESUB") === 0 ? "Resubmitted" : "Returned", cls: "act-returned" };
    }
    if (code === "REJECT" || code === "REJECTED" || code === "CANCEL" || code === "CANCELLED") {
      return { label: code.indexOf("CAN") === 0 ? "Cancelled" : "Rejected", cls: "act-rejected" };
    }
    var pretty = code
      ? code.replace(/_/g, " ").toLowerCase().replace(/\b\w/g, function (c) { return c.toUpperCase(); })
      : "-";
    return { label: pretty, cls: "act-created" };
  }

  function callAjax(name, data) {
    return new Promise(function (resolve, reject) {
      apex.server.process(name, data || {}, {
        dataType: "json",
        success: function (res) {
          if (res && res.ok === false) reject(new Error(res.error_msg || "Failed to load version."));
          else resolve(res || { ok: true });
        },
        error: function (jqXHR, textStatus, errorThrown) {
          reject(new Error(errorThrown || textStatus || "Server error."));
        }
      });
    });
  }

  function resolveLogoUrl() {
    var cfgUrl = S.cfg && S.cfg.logoUrl ? String(S.cfg.logoUrl).trim() : "";
    if (cfgUrl && cfgUrl.indexOf("#APP_FILES#") === -1) return cfgUrl;
    var rootEl = $("df-pr-root");
    var dataUrl = rootEl ? String(rootEl.getAttribute("data-logo-url") || "").trim() : "";
    if (dataUrl) return dataUrl;
    return cfgUrl;
  }

  function buildLogoHtml(d) {
    var logoUrl = resolveLogoUrl();
    var mono = esc(getMonogram(d.company_name, d.company_code));
    var badge = '<div class="pr-logo-badge">' + mono + "</div>";
    if (!logoUrl) return badge;
    return '<img class="pr-logo-img" src="' + esc(logoUrl) + '" alt="Company Logo" ' +
      'onerror="this.style.display=\'none\';if(this.nextElementSibling){this.nextElementSibling.style.display=\'flex\';}">' +
      '<div class="pr-logo-badge" style="display:none;">' + mono + "</div>";
  }

  function renderSheet() {
    var d = S.sheet;
    if (!d) return;

    var styleMode = $("pr-style-sel") ? $("pr-style-sel").value : "modern";
    var showMeta  = $("pr-opt-meta") ? $("pr-opt-meta").checked : false;
    var showAtt   = $("pr-opt-att") ? $("pr-opt-att").checked : true;
    var showSig   = $("pr-opt-sig") ? $("pr-opt-sig").checked : false;
    var showLog   = $("pr-opt-log") ? $("pr-opt-log").checked : true;
    var actBreak  = $("pr-opt-break") ? $("pr-opt-break").checked : false;
    var compact   = $("pr-opt-compact") ? $("pr-opt-compact").checked : false;

    var sheetEl = $("pr-sheet");
    sheetEl.className = "pr-sheet style-" + styleMode + (compact ? " compact" : "");

    var companyAddr = d.company_address || [d.unit_name, d.location_name].filter(Boolean).join(", ");
    var displayDate = d.document_date_long || d.document_date || "";

    // 1. Repeatable Corporate Letterhead (inside <thead> so it repeats on every printed page)
    var theadHtml = '<thead><tr><td>' +
      '<div class="pr-letterhead">' +
        '<div class="pr-logo-wrap">' + buildLogoHtml(d) + "</div>" +
        '<div class="pr-co-center">' +
          '<div class="pr-co-name">' + esc(d.company_name || "Document Approval System") + "</div>" +
          (companyAddr ? '<div class="pr-co-addr">' + esc(companyAddr) + "</div>" : "") +
          (d.department_name ? '<div class="pr-co-dept">' + esc(d.department_name) + "</div>" : "") +
        "</div>" +
        '<div class="pr-lh-right">' +
          (styleMode === "modern" && d.current_status
            ? '<div class="pr-stamp st-' + esc(d.current_status) + '">' + esc((d.current_status || "").replace(/_/g, " ")) + "</div>"
            : "") +
        "</div>" +
      "</div>" +
    "</td></tr></thead>";

    // 2. Main Document Body Content
    var bodyHtml = "";

    // Document Reference Strip: Left = Doc No, Center = Underlined Doc Type, Right = Date
    bodyHtml += '<div class="pr-ref-bar">' +
      '<div class="pr-ref-no pr-mono">' + esc(d.document_no) + "</div>" +
      '<div class="pr-doc-type-title">' + esc(d.type_name || "Official Document") + "</div>" +
      '<div class="pr-ref-date">Date : <strong>' + esc(displayDate) + "</strong></div>" +
    "</div>";

    // Optional Extended Metadata Table
    if (showMeta) {
      bodyHtml += '<table class="pr-meta-tbl">' +
        "<tr><th>Initiated By</th><td><strong>" + esc(d.creator_name || "-") + "</strong>" +
          (d.creator_emp_code ? " (" + esc(d.creator_emp_code) + ")" : "") +
          (d.creator_designation ? " &mdash; " + esc(d.creator_designation) : "") + "</td>" +
          "<th>Version / Status</th><td>v" + esc(d.selected_version_no) + " &middot; " + esc((d.current_status || "").replace(/_/g, " ")) + "</td></tr>" +
        "<tr><th>Unit / Location</th><td>" + esc([d.unit_name, d.location_name].filter(Boolean).join(" / ") || "-") + "</td>" +
          "<th>Priority / Access</th><td>" + esc(d.priority_code || "-") + " &middot; " + esc(d.confidentiality_level || "-") + "</td></tr>" +
      "</table>";
    }

    // Subject Banner
    bodyHtml += '<div class="pr-subj-bar"><span class="pr-subj-lbl">Subject :</span> ' + esc(d.subject) + "</div>";

    // Rich Narrative Body
    bodyHtml += '<div class="pr-body">' + (d.body_clob || "<em>No document content recorded.</em>") + "</div>";

    // Procurement Summary & Line Items (for Purchase documents)
    if (d.is_purchase_yn === "Y") {
      var p = d.purchase || {};
      var lines = d.purchase_items || [];
      bodyHtml += '<div class="pr-sec-title"><span>Procurement &amp; Financial Summary</span>' +
        '<span class="pr-sec-sub pr-mono">' + esc(fmtMoney(d.total_amount, d.currency_code)) + "</span></div>";
      bodyHtml += '<table class="pr-meta-tbl">' +
        "<tr><th>Primary Item</th><td><strong>" + esc(p.primary_item || "-") + "</strong></td>" +
            "<th>Approx. Total</th><td class=\"pr-mono\" style=\"font-weight:800;\">" + esc(fmtMoney(d.total_amount, d.currency_code)) + "</td></tr>" +
        "<tr><th>Purchase Type</th><td>" + esc(p.purchase_type || "-") + "</td>" +
            "<th>Required By</th><td>" + esc(p.required_date || "-") + "</td></tr>" +
        (p.purpose ? '<tr><th>Purpose</th><td colspan="3">' + esc(p.purpose) + "</td></tr>" : "") +
      "</table>";

      if (lines.length) {
        bodyHtml += '<table class="pr-tbl"><thead><tr><th style="width:6%;">#</th><th style="width:26%;">Item</th><th>Specification</th><th style="width:10%;text-align:right;">Qty</th><th style="width:15%;text-align:right;">Unit Price</th><th style="width:16%;text-align:right;">Total</th></tr></thead><tbody>' +
          lines.map(function (ln, idx) {
            return "<tr><td>" + (idx + 1) + "</td>" +
              "<td><strong>" + esc(ln.item_name) + "</strong>" + (ln.item_code ? " (" + esc(ln.item_code) + ")" : "") + "</td>" +
              "<td>" + esc(ln.description || "-") + "</td>" +
              '<td class="pr-mono" style="text-align:right;">' + esc(ln.qty) + "</td>" +
              '<td class="pr-mono" style="text-align:right;">' + esc(fmtMoney(ln.unit_price)) + "</td>" +
              '<td class="pr-mono" style="text-align:right;font-weight:700;">' + esc(fmtMoney(ln.total_amount)) + "</td></tr>";
          }).join("") +
        "</tbody></table>";
      }
    }

    // Supporting Annexures (Attachments Index)
    var atts = d.attachments || [];
    if (showAtt && atts.length) {
      bodyHtml += '<div class="pr-sec-title"><span>Supporting Attachments</span><span class="pr-sec-sub">' + atts.length + " file(s)</span></div>";
      bodyHtml += '<table class="pr-tbl"><thead><tr><th style="width:6%;">#</th><th>File Name</th><th style="width:16%;">Category</th><th style="width:10%;">Size</th><th style="width:26%;">Uploaded By</th></tr></thead><tbody>' +
        atts.map(function (a, i) {
          return "<tr><td>" + (i + 1) + "</td><td><strong>" + esc(a.file_name) + "</strong></td>" +
            "<td>" + esc(a.attachment_type || "-") + "</td>" +
            '<td class="pr-mono">' + esc(fmtBytes(a.file_size)) + "</td>" +
            "<td>" + esc(a.uploaded_by || "-") + (a.uploaded_at ? " (" + esc(a.uploaded_at) + ")" : "") + "</td></tr>";
        }).join("") +
      "</tbody></table>";
    }

    // Action Taken By Table (Matches PDF 4-column structure: Name | Designation | Remarks | Action)
    var hist = filterOfficialActions(d.history || []);
    if (showLog && hist.length) {
      bodyHtml += '<div class="pr-action-section' + (actBreak ? " pr-page-break" : "") + '">';
      bodyHtml += '<div class="pr-sec-title"><span>Action taken by :</span><span class="pr-sec-sub">' + hist.length + " record(s)</span></div>";
      bodyHtml += '<table class="pr-tbl pr-action-tbl">' +
        "<thead><tr>" +
          "<th>Name</th>" +
          "<th>Designation</th>" +
          "<th>Remarks</th>" +
          "<th>Action</th>" +
        "</tr></thead><tbody>" +
        hist.map(function (h) {
          var act = formatActionMeta(h.action);
          var dt  = h.action_date_12h || h.action_date || "";
          var desigHtml = "";
          if (h.designation_name) {
            desigHtml += '<div class="pr-desig-title">' + esc(h.designation_name) + (h.department_name ? "," : "") + "</div>";
          }
          if (h.department_name) {
            desigHtml += '<div class="pr-desig-dept">' + esc(h.department_name) + "</div>";
          }
          if (!desigHtml) desigHtml = "-";

          return "<tr>" +
            '<td class="col-name">' + esc(h.employee_name || "-") +
              (h.employee_code ? '<span class="pr-emp-code">' + esc(h.employee_code) + "</span>" : "") +
            "</td>" +
            '<td class="col-desig">' + desigHtml + "</td>" +
            '<td class="col-rem">' + esc(h.remarks || "") + "</td>" +
            '<td class="col-act">' +
              '<span class="pr-act-pill ' + act.cls + '">' + esc(act.label) + "</span>" +
              (dt ? '<span class="pr-act-time">' + esc(dt) + "</span>" : "") +
            "</td>" +
          "</tr>";
        }).join("") +
      "</tbody></table>";
      bodyHtml += "</div>";
    }

    // Optional Approval Route Signature Cards
    var sigs = d.signatures || [];
    if (showSig && sigs.length) {
      bodyHtml += '<div class="pr-sec-title"><span>Approval Authority Route</span><span class="pr-sec-sub">Version ' + esc(d.selected_version_no) + "</span></div>";
      bodyHtml += '<div class="pr-sig-grid">';
      for (var i = 0; i < sigs.length; i++) {
        var s = sigs[i];
        var signed = s.status === "COMPLETED";
        var statusClr = signed ? "color:var(--em);" : (s.status === "ACTIVE" ? "color:var(--bl);" : "color:var(--muted);");
        bodyHtml += '<div class="pr-sig-box' + (signed ? " signed" : "") + '">' +
          "<div>" +
            '<div class="pr-sig-step">Step ' + esc(s.step_no) + " &middot; " + esc(s.step_name) + (s.is_final_yn === "Y" ? " (FINAL)" : "") + "</div>" +
            '<div class="pr-sig-name">' + esc(s.employee_name || "-") + "</div>" +
            '<div class="pr-sig-meta">' + esc(s.employee_code || "") + (s.designation_name ? " &middot; " + esc(s.designation_name) : "") + "</div>" +
            (s.delegated_from_name ? '<div class="pr-sig-meta" style="color:var(--am);">Acting for ' + esc(s.delegated_from_name) + "</div>" : "") +
          "</div>" +
          '<div class="pr-sig-foot">' +
            '<span style="' + statusClr + '">' + esc(signed ? (s.action_required === "APPROVE" ? "APPROVED" : "SIGNED") : s.status) + "</span>" +
            '<span style="font-weight:500;color:var(--muted);">' + esc(s.completed_at || "") + "</span>" +
          "</div>" +
        "</div>";
      }
      bodyHtml += "</div>";
    }

    // 3. Repeatable System Footer (inside <tfoot> so it repeats on every printed page)
    var tfootHtml = '<tfoot><tr><td class="pr-footer-wrap">' +
      '<div class="pr-footer">' +
        '<div class="pr-footer-note">This is a system generated report and does not require any signature.</div>' +
        '<div class="pr-footer-audit">Doc #' + esc(d.document_id) + " (v" + esc(d.selected_version_no) + ") &middot; Printed by " +
          esc(d.printed_by) + " on " + esc(d.printed_at) + "</div>" +
      "</div>" +
    "</td></tr></tfoot>";

    sheetEl.innerHTML = '<table class="pr-frame">' + theadHtml + "<tbody><tr><td>" + bodyHtml + "</td></tr></tbody>" + tfootHtml + "</table>";
  }

  function populateVersionSelect() {
    var d = S.sheet;
    var sel = $("pr-ver-sel");
    var vers = (d && d.versions) || [];
    if (!vers.length) {
      sel.innerHTML = '<option value="' + esc(d.selected_version_no) + '">v' + esc(d.selected_version_no) + " (Draft)</option>";
      sel.disabled = true;
      return;
    }
    sel.disabled = false;
    sel.innerHTML = vers.map(function (v) {
      return '<option value="' + esc(v.version_no) + '">v' + esc(v.version_no) + " &mdash; " + esc(v.created_at) + "</option>";
    }).join("");
    sel.value = String(d.selected_version_no);
  }

  function collectPrintHeadTags() {
    var tags = '<base href="' + esc(window.location.href) + '">';
    var links = document.querySelectorAll('link[rel="stylesheet"]');
    for (var i = 0; i < links.length; i++) {
      var href = links[i].getAttribute("href") || "";
      if (href.toLowerCase().indexOf("p150_print_sheet") !== -1) {
        tags += '<link rel="stylesheet" href="' + esc(links[i].href) + '">';
      }
    }
    var styles = document.querySelectorAll("style");
    for (var j = 0; j < styles.length; j++) {
      var cssText = styles[j].textContent || "";
      if (cssText.indexOf("#df-pr-root") !== -1) {
        tags += "<style>" + cssText + "</style>";
      }
    }
    tags += "<style>" +
      "html, body { margin: 0; padding: 0; background: #ffffff; }" +
      "#df-pr-root { padding: 0 !important; margin: 0 !important; background: #ffffff !important; }" +
      "#df-pr-root .pr-sheet { width: 100% !important; max-width: 100% !important; min-height: auto !important; margin: 0 !important; padding: 0 !important; border: 0 !important; border-radius: 0 !important; box-shadow: none !important; }" +
      "#df-pr-root .pr-frame > thead { display: table-header-group; }" +
      "#df-pr-root .pr-frame > tfoot { display: table-footer-group; }" +
      "@page { size: A4 portrait; margin: 12mm 14mm; }" +
      "</style>";
    return tags;
  }

  function imageToDataUrl(img) {
    try {
      if (!img || !img.complete || !img.naturalWidth || !img.naturalHeight) return null;
      var canvas = document.createElement("canvas");
      canvas.width = img.naturalWidth;
      canvas.height = img.naturalHeight;
      var ctx = canvas.getContext("2d");
      ctx.drawImage(img, 0, 0);
      return canvas.toDataURL("image/png");
    } catch (e) {
      return null;
    }
  }

  function buildIsolatedPrintHtml() {
    var sheetEl = $("pr-sheet");
    if (!sheetEl) return "";

    // Clone the sheet and embed loaded images as inline data URLs (or absolute URLs)
    // so the isolated print popup / PDF always displays the logo reliably.
    var clone = sheetEl.cloneNode(true);
    var liveImgs = sheetEl.querySelectorAll("img");
    var cloneImgs = clone.querySelectorAll("img");
    for (var i = 0; i < cloneImgs.length; i++) {
      var liveImg = liveImgs[i];
      var cloneImg = cloneImgs[i];
      if (!liveImg) continue;
      var dataUri = imageToDataUrl(liveImg);
      if (dataUri) {
        cloneImg.setAttribute("src", dataUri);
        cloneImg.removeAttribute("onerror");
      } else if (liveImg.src) {
        cloneImg.setAttribute("src", liveImg.src);
      }
    }

    var d = S.sheet || {};
    var safeTitle = (d.document_no ? d.document_no + " - " : "") + (d.subject || "Official Document");
    return "<!DOCTYPE html><html><head><meta charset=\"utf-8\">" +
      "<title>" + esc(safeTitle) + "</title>" +
      collectPrintHeadTags() +
      "</head><body>" +
      '<div id="df-pr-root">' + clone.outerHTML + "</div>" +
      "</body></html>";
  }

  function triggerWindowPrint(win, onDone) {
    var started = false;
    var finished = false;
    function cleanup() {
      if (finished) return;
      finished = true;
      if (typeof onDone === "function") onDone();
    }

    function doPrint() {
      if (started) return;
      started = true;
      try {
        win.focus();
        win.onafterprint = cleanup;
        win.print();
      } catch (e) {
        cleanup();
      }
    }

    // Wait for logo/body images to finish loading before opening print dialog
    var imgs = win.document ? win.document.images : [];
    var pending = 0;
    for (var i = 0; i < imgs.length; i++) {
      if (!imgs[i].complete) {
        pending++;
        imgs[i].addEventListener("load", function () { if (--pending <= 0) doPrint(); });
        imgs[i].addEventListener("error", function () { if (--pending <= 0) doPrint(); });
      }
    }
    if (pending === 0) {
      setTimeout(doPrint, 120);
    } else {
      setTimeout(doPrint, 1500);
    }
  }

  function printViaIframe(html) {
    var iframe = document.createElement("iframe");
    iframe.style.position = "fixed";
    iframe.style.right = "0";
    iframe.style.bottom = "0";
    iframe.style.width = "0";
    iframe.style.height = "0";
    iframe.style.border = "0";
    iframe.style.visibility = "hidden";
    document.body.appendChild(iframe);

    var doc = iframe.contentWindow.document;
    doc.open();
    doc.write(html);
    doc.close();

    triggerWindowPrint(iframe.contentWindow, function () {
      setTimeout(function () {
        if (iframe.parentNode) iframe.parentNode.removeChild(iframe);
      }, 300);
    });
  }

  function printSheetOnly() {
    var html = buildIsolatedPrintHtml();
    if (!html) return;

    var printWindow = window.open("", "_blank", "width=900,height=1050");
    if (!printWindow || printWindow.closed || typeof printWindow.document === "undefined") {
      // Fallback when browser blocks popups: still prints ONLY the letter via hidden iframe
      printViaIframe(html);
      return;
    }

    printWindow.document.open();
    printWindow.document.write(html);
    printWindow.document.close();

    triggerWindowPrint(printWindow, function () {
      try { printWindow.close(); } catch (e) {}
    });
  }

  function init(cfg) {
    S.cfg = cfg || { callbacks: {} };
    var el = $("df-pr-init-data");
    if (!el) return;

    try {
      S.boot = JSON.parse(el.textContent || "{}");
    } catch (e) {
      $("pr-err-msg").textContent = "Failed to parse Page 150 bootstrap data.";
      $("pr-error").style.display = "block";
      return;
    }

    if (!S.boot.ok || !S.boot.sheet) {
      $("pr-err-msg").textContent = S.boot.error_msg || "Document could not be loaded.";
      $("pr-error").style.display = "block";
      return;
    }

    S.sheet = S.boot.sheet;
    S.urls = S.boot.urls || {};

    if (S.urls.p121_detail) $("pr-btn-back").setAttribute("href", S.urls.p121_detail);
    else if (S.urls.p133_tracking) $("pr-btn-back").setAttribute("href", S.urls.p133_tracking);

    if ($("pr-style-sel") && S.cfg.defaultStyle) {
      $("pr-style-sel").value = S.cfg.defaultStyle;
    }

    $("pr-toolbar").style.display = "flex";
    $("pr-sheet").style.display = "block";

    populateVersionSelect();
    renderSheet();

    $("pr-btn-print").addEventListener("click", printSheetOnly);
    ["pr-style-sel", "pr-opt-meta", "pr-opt-att", "pr-opt-sig", "pr-opt-log", "pr-opt-break", "pr-opt-compact"].forEach(function (id) {
      var ctrl = $(id);
      if (ctrl) ctrl.addEventListener("change", renderSheet);
    });

    $("pr-ver-sel").addEventListener("change", function () {
      var ver = this.value;
      callAjax(S.cfg.callbacks.loadVersion, { x01: S.sheet.document_id, x02: ver })
        .then(function (res) {
          if (res.sheet) { S.sheet = res.sheet; renderSheet(); }
        })
        .catch(function (err) { window.alert(err.message); });
    });
  }

  return { init: init, print: printSheetOnly };
})();
