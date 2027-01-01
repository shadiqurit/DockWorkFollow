/* ============================================================================
   Page 150 - Official Printable Approval Sheet (Global Module)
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

  function renderSheet() {
    var d = S.sheet;
    if (!d) return;

    var showAtt = $("pr-opt-att").checked;
    var showLog = $("pr-opt-log").checked;
    var compact = $("pr-opt-compact").checked;

    var sheetEl = $("pr-sheet");
    sheetEl.className = "pr-sheet" + (compact ? " compact" : "");

    var html = "";

    // 1. Corporate Letterhead
    html += '<div class="pr-letterhead">' +
      "<div>" +
        '<div class="pr-co-name">' + esc(d.company_name || "Document Approval System") + "</div>" +
        '<div class="pr-co-sub">' +
          [d.unit_name, d.location_name, d.department_name].filter(Boolean).map(esc).join(" &middot; ") +
        "</div>" +
        '<div class="pr-doc-type">' + esc(d.type_name) + " — Official Approval Sheet</div>" +
      "</div>" +
      '<div style="text-align:right;">' +
        '<div class="pr-stamp st-' + esc(d.current_status) + '">' + esc((d.current_status || "").replace(/_/g, " ")) + "</div>" +
        '<div class="pr-mono" style="margin-top:6px;font-weight:700;">' + esc(d.document_no) + "</div>" +
        '<div class="pr-co-sub">Version ' + esc(d.selected_version_no) + " &middot; Date: " + esc(d.document_date) + "</div>" +
      "</div>" +
    "</div>";

    // 2. Structured Metadata Table
    html += '<table class="pr-meta-tbl">' +
      "<tr><th>Document No</th><td class=\"pr-mono\" style=\"font-weight:700;\">" + esc(d.document_no) + "</td>" +
          "<th>Document Date</th><td>" + esc(d.document_date) + "</td></tr>" +
      "<tr><th>Initiated By</th><td><strong>" + esc(d.creator_name || "-") + "</strong> (" + esc(d.creator_emp_code || "-") + ")" +
          (d.creator_designation ? " — " + esc(d.creator_designation) : "") + "</td>" +
          "<th>Department</th><td>" + esc(d.department_name || "-") + "</td></tr>" +
      "<tr><th>Company / Unit</th><td>" + esc(d.company_name || d.company_code || "-") + (d.unit_name ? " / " + esc(d.unit_name) : "") + "</td>" +
          "<th>Location</th><td>" + esc(d.location_name || "-") + "</td></tr>" +
      "<tr><th>Priority / Access</th><td>" + esc(d.priority_code) + " &middot; " + esc(d.confidentiality_level) + "</td>" +
          "<th>Submitted / Approved</th><td>" + esc(d.submitted_at || "-") + (d.approved_at ? " / " + esc(d.approved_at) : "") + "</td></tr>" +
    "</table>";

    // 3. Subject & Narrative Body
    html += '<div class="pr-subj-bar">Subject: ' + esc(d.subject) + "</div>";
    html += '<div class="pr-sec-title">1. Document Details / Narrative</div>';
    html += '<div class="pr-body">' + (d.body_clob || "<em>No narrative body recorded.</em>") + "</div>";

    // 4. Procurement Summary & Line Items
    if (d.is_purchase_yn === "Y") {
      var p = d.purchase || {};
      var lines = d.purchase_items || [];
      html += '<div class="pr-sec-title">2. Procurement &amp; Financial Summary</div>';
      html += '<table class="pr-meta-tbl">' +
        "<tr><th>Primary Item</th><td><strong>" + esc(p.primary_item || "-") + "</strong></td>" +
            "<th>Approx. Total Amount</th><td class=\"pr-mono\" style=\"font-weight:800;\">" + esc(fmtMoney(d.total_amount, d.currency_code)) + "</td></tr>" +
        "<tr><th>Purchase Type</th><td>" + esc(p.purchase_type || "-") + "</td>" +
            "<th>Required By</th><td>" + esc(p.required_date || "-") + "</td></tr>" +
        (p.purpose ? '<tr><th>Purpose / Justification</th><td colspan="3">' + esc(p.purpose) + "</td></tr>" : "") +
      "</table>";

      if (lines.length) {
        html += '<table class="pr-tbl"><thead><tr><th style="width:6%;">#</th><th style="width:26%;">Item</th><th>Specification</th><th style="width:10%;text-align:right;">Qty</th><th style="width:15%;text-align:right;">Unit Price</th><th style="width:16%;text-align:right;">Total</th></tr></thead><tbody>' +
          lines.map(function (ln, idx) {
            return "<tr><td>" + (idx + 1) + "</td>" +
              "<td><strong>" + esc(ln.item_name) + "</strong> (" + esc(ln.item_code) + ")</td>" +
              "<td>" + esc(ln.description || "-") + "</td>" +
              '<td class="pr-mono" style="text-align:right;">' + esc(ln.qty) + "</td>" +
              '<td class="pr-mono" style="text-align:right;">' + esc(fmtMoney(ln.unit_price)) + "</td>" +
              '<td class="pr-mono" style="text-align:right;font-weight:700;">' + esc(fmtMoney(ln.total_amount)) + "</td></tr>";
          }).join("") +
        "</tbody></table>";
      }
    }

    // 5. Supporting Annexures (Attachments Index)
    var atts = d.attachments || [];
    if (showAtt && atts.length) {
      html += '<div class="pr-sec-title">Supporting Annexures / Attachments (' + atts.length + ")</div>";
      html += '<table class="pr-tbl"><thead><tr><th>#</th><th>File Name</th><th>Category</th><th>Ver.</th><th>Size</th><th>Uploaded</th></tr></thead><tbody>' +
        atts.map(function (a, i) {
          return "<tr><td>" + (i + 1) + "</td><td><strong>" + esc(a.file_name) + "</strong></td>" +
            "<td>" + esc(a.attachment_type) + "</td><td>v" + esc(a.version_no) + "</td>" +
            '<td class="pr-mono">' + esc(fmtBytes(a.file_size)) + "</td>" +
            "<td>" + esc(a.uploaded_by) + " (" + esc(a.uploaded_at) + ")</td></tr>";
        }).join("") +
      "</tbody></table>";
    }

    // 6. Formal Approval Signature Matrix
    var sigs = d.signatures || [];
    if (sigs.length) {
      html += '<div class="pr-sec-title">Approval Authority Signatures (Route Version ' + esc(d.selected_version_no) + ")</div>";
      html += '<div class="pr-sig-grid">';
      for (var i = 0; i < sigs.length; i++) {
        var s = sigs[i];
        var signed = s.status === "COMPLETED";
        var statusClr = signed ? "color:var(--em);" : (s.status === "ACTIVE" ? "color:var(--pr);" : "color:var(--mu);");
        html += '<div class="pr-sig-box' + (signed ? " signed" : "") + '">' +
          "<div>" +
            '<div class="pr-sig-step">Step ' + esc(s.step_no) + " &middot; " + esc(s.step_name) + (s.is_final_yn === "Y" ? " (FINAL)" : "") + "</div>" +
            '<div class="pr-sig-name">' + esc(s.employee_name || "-") + "</div>" +
            '<div class="pr-sig-meta">' + esc(s.employee_code || "") + (s.designation_name ? " &middot; " + esc(s.designation_name) : "") + "</div>" +
            (s.delegated_from_name ? '<div class="pr-sig-meta" style="color:var(--am);">Acting for ' + esc(s.delegated_from_name) + "</div>" : "") +
          "</div>" +
          '<div class="pr-sig-foot">' +
            '<span style="' + statusClr + '">' + esc(signed ? (s.action_required === "APPROVE" ? "APPROVED" : "SIGNED") : s.status) + "</span>" +
            '<span style="font-weight:500;color:var(--mu);">' + esc(s.completed_at || "") + "</span>" +
          "</div>" +
        "</div>";
      }
      html += "</div>";
    }

    // 7. Complete Chronological Action & Remarks Table
    var hist = d.history || [];
    if (showLog && hist.length) {
      html += '<div class="pr-sec-title">Chronological Workflow &amp; Remarks Log</div>';
      html += '<table class="pr-tbl"><thead><tr><th style="width:16%;">Date &amp; Time</th><th style="width:22%;">Employee</th><th style="width:17%;">Role / Step</th><th style="width:13%;">Action</th><th>Remarks</th></tr></thead><tbody>' +
        hist.map(function (h) {
          return "<tr>" +
            '<td class="pr-mono">' + esc(h.action_date) + "</td>" +
            "<td><strong>" + esc(h.employee_name || "-") + "</strong> (" + esc(h.employee_code || "-") + ")" +
              (h.designation_name ? '<div style="font-size:10.5px;color:var(--mu);">' + esc(h.designation_name) + "</div>" : "") + "</td>" +
            "<td>" + esc(h.step_name || "-") + "</td>" +
            "<td><strong>" + esc(h.action) + "</strong></td>" +
            '<td style="white-space:pre-wrap;">' + esc(h.remarks || "-") + "</td>" +
          "</tr>";
        }).join("") +
      "</tbody></table>";
    }

    // 8. System Audit Footer
    html += '<div class="pr-footer">' +
      "<span>System-generated official approval record &middot; Document ID #" + esc(d.document_id) + " (v" + esc(d.selected_version_no) + ")</span>" +
      "<span>Printed by " + esc(d.printed_by) + " on " + esc(d.printed_at) + "</span>" +
    "</div>";

    sheetEl.innerHTML = html;
  }

  function populateVersionSelect() {
    var d = S.sheet;
    var sel = $("pr-ver-sel");
    var vers = (d && d.versions) || [];
    if (!vers.length) {
      sel.innerHTML = '<option value="' + esc(d.selected_version_no) + '">v' + esc(d.selected_version_no) + " (Working Draft)</option>";
      sel.disabled = true;
      return;
    }
    sel.disabled = false;
    sel.innerHTML = vers.map(function (v) {
      return '<option value="' + esc(v.version_no) + '">v' + esc(v.version_no) + " — " + esc(v.created_at) + "</option>";
    }).join("");
    sel.value = String(d.selected_version_no);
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

    $("pr-toolbar").style.display = "flex";
    $("pr-sheet").style.display = "block";

    populateVersionSelect();
    renderSheet();

    $("pr-btn-print").addEventListener("click", function () { window.print(); });
    $("pr-opt-att").addEventListener("change", renderSheet);
    $("pr-opt-log").addEventListener("change", renderSheet);
    $("pr-opt-compact").addEventListener("change", renderSheet);

    $("pr-ver-sel").addEventListener("change", function () {
      var ver = this.value;
      callAjax(S.cfg.callbacks.loadVersion, { x01: S.sheet.document_id, x02: ver })
        .then(function (res) {
          if (res.sheet) { S.sheet = res.sheet; renderSheet(); }
        })
        .catch(function (err) { window.alert(err.message); });
    });
  }

  return { init: init };
})();
