/* ============================================================================
   Page 130 - My Work Inbox (Global Module)
   Load via: Page 130 -> JavaScript -> Function and Global Variable Declaration
             OR Static Application File (#APP_FILES#p130_my_inbox_global.js)
   ============================================================================ */

var DFMyInboxPage = (function () {
  "use strict";

  var S = {
    cfg: null,
    boot: null,
    tab: "approvals",
    approvals: [],
    reviews: [],
    returned: [],
    received: [],
    counts: {},
    urls: {},
    reviewDocId: null,
    busy: false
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
    if (isNaN(n)) return "";
    return (cur ? cur + " " : "") + n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  function fmtWait(hours) {
    if (hours === null || hours === undefined) return { text: "-", cls: "in-b-mu" };
    var h = parseFloat(hours);
    if (isNaN(h) || h < 0) h = 0;
    var text = h < 1 ? Math.max(1, Math.round(h * 60)) + "m"
      : (h < 24 ? h.toFixed(1).replace(/\.0$/, "") + "h"
        : Math.floor(h / 24) + "d" + (Math.round(h % 24) > 0 ? " " + Math.round(h % 24) + "h" : ""));
    var cls = h >= 72 ? "in-b-er" : (h >= 24 ? "in-b-wn" : "in-b-ok");
    return { text: text, cls: cls };
  }

  function priorityBadge(p) {
    if (!p || p === "NORMAL") return "";
    var cls = p === "URGENT" ? "in-b-er" : (p === "HIGH" ? "in-b-wn" : "in-b-mu");
    return '<span class="in-b ' + cls + '">' + esc(p) + "</span>";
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
          reject(new Error(errorThrown || textStatus || "Server error."));
        }
      });
    });
  }

  function showAlert(id, kind, msg) {
    var el = $(id);
    if (!el) return;
    if (!msg) { el.className = "in-alert"; el.innerHTML = ""; return; }
    var ic = kind === "ok" ? "fa-check-circle" : "fa-times-circle";
    el.className = "in-alert show in-alert-" + kind;
    el.innerHTML = '<span class="fa ' + ic + '"></span><span style="flex:1;">' + esc(msg) + '</span>' +
      '<button type="button" class="in-btn in-btn-xs in-btn-gh" onclick="this.parentNode.className=\'in-alert\'">&times;</button>';
  }

  function applyData(res) {
    S.approvals = res.approvals || [];
    S.reviews = res.reviews || [];
    S.returned = res.returned || [];
    S.received = res.received || [];
    S.counts = res.counts || {};
    renderCounts();
    renderQueue();
  }

  function renderCounts() {
    var c = S.counts || {};
    $("in-kv-app").textContent = String(c.approvals || 0);
    $("in-ks-app").textContent = (c.overdue || 0) > 0 ? (c.overdue + " overdue (>72h)") : "All within SLA";
    $("in-kv-rev").textContent = String(c.reviews || 0);
    $("in-kv-ret").textContent = String(c.returned || 0);
    $("in-kv-rec").textContent = String(c.received || 0);
    $("in-ks-rec").textContent = (c.received_unread || 0) + " unread";

    $("in-tc-app").textContent = String(c.approvals || 0);
    $("in-tc-rev").textContent = String(c.reviews || 0);
    $("in-tc-ret").textContent = String(c.returned || 0);
    $("in-tc-rec").textContent = String(c.received || 0);
  }

  function filterRows(rows, hayFn) {
    var q = ($("in-q").value || "").trim().toLowerCase();
    var prio = $("in-prio").value || "ALL";
    return rows.filter(function (r) {
      if (prio !== "ALL" && r.priority_code && r.priority_code !== prio) return false;
      if (q && hayFn(r).toLowerCase().indexOf(q) < 0) return false;
      return true;
    });
  }

  function renderQueue() {
    var box = $("in-queue");
    $("in-prio").style.display = S.tab === "received" ? "none" : "inline-block";

    if (S.tab === "approvals") {
      var apps = filterRows(S.approvals, function (r) {
        return (r.document_no || "") + " " + (r.subject || "") + " " + (r.creator_name || "") + " " + (r.step_name || "") + " " + (r.type_name || "");
      });
      if (!apps.length) {
        box.innerHTML = '<div class="in-empty"><span class="fa fa-check-circle" style="font-size:24px;color:var(--em);display:block;margin-bottom:6px;"></span>No pending approvals in your queue.</div>';
        return;
      }
      box.innerHTML = apps.map(function (r) {
        var w = fmtWait(r.elapsed_hours);
        var actLbl = (r.is_final_yn === "Y" && r.action_required === "APPROVE") ? "FINAL APPROVE" : r.action_required;
        var amt = r.total_amount !== null && r.total_amount !== undefined ? " &middot; <strong>" + esc(fmtMoney(r.total_amount, r.currency_code)) + "</strong>" : "";
        return '<article class="in-card' + (r.priority_code === "URGENT" ? " urgent" : "") + '">' +
          '<div class="in-card-main">' +
            '<div class="in-row">' +
              '<span class="in-code">' + esc(r.document_no || ("#" + r.document_id)) + "</span>" +
              '<span class="in-b in-b-in">' + esc(r.type_name) + "</span>" +
              '<span class="in-b in-b-pr">Step ' + esc(r.step_no) + ": " + esc(r.step_name) + " &middot; " + esc(actLbl) + "</span>" +
              priorityBadge(r.priority_code) +
              '<span class="in-b ' + w.cls + '"><span class="fa fa-clock-o"></span> ' + esc(w.text) + "</span>" +
            "</div>" +
            '<div class="in-card-subj">' + esc(r.subject) + "</div>" +
            '<div class="in-help">By <strong>' + esc(r.creator_name) + "</strong> (" + esc(r.creator_emp_code) + ")" +
              (r.department_name ? " &middot; " + esc(r.department_name) : "") +
              (r.company_code ? " &middot; " + esc(r.company_code) : "") + amt +
              " &middot; Assigned " + esc(r.assigned_at) + "</div>" +
          "</div>" +
          '<div class="in-row">' +
            '<a class="in-btn in-btn-pr" href="' + esc(r.detail_url || "#") + '"><span class="fa fa-external-link"></span> Open &amp; Act</a>' +
          "</div>" +
        "</article>";
      }).join("");
      return;
    }

    if (S.tab === "reviews") {
      var revs = filterRows(S.reviews, function (r) {
        return (r.document_no || "") + " " + (r.subject || "") + " " + (r.requested_by_name || "") + " " + (r.instruction || "");
      });
      if (!revs.length) {
        box.innerHTML = '<div class="in-empty"><span class="fa fa-commenting-o" style="font-size:24px;color:var(--vi);display:block;margin-bottom:6px;"></span>No pending review requests.</div>';
        return;
      }
      box.innerHTML = revs.map(function (r) {
        var w = fmtWait(r.elapsed_hours);
        return '<article class="in-card">' +
          '<div class="in-card-main">' +
            '<div class="in-row">' +
              '<span class="in-code">' + esc(r.document_no || ("#" + r.document_id)) + "</span>" +
              '<span class="in-b in-b-vi">Review Request</span>' +
              '<span class="in-b in-b-mu">' + esc(r.type_name) + "</span>" +
              (r.due_at ? '<span class="in-b in-b-wn">Due ' + esc(r.due_at) + "</span>" : "") +
              '<span class="in-b ' + w.cls + '"><span class="fa fa-clock-o"></span> ' + esc(w.text) + "</span>" +
            "</div>" +
            '<div class="in-card-subj">' + esc(r.subject) + "</div>" +
            '<div class="in-help">Requested by <strong>' + esc(r.requested_by_name) + "</strong> (" + esc(r.requested_by_emp_code) + ") on " + esc(r.assigned_at) + "</div>" +
            (r.instruction ? '<div class="in-callout rev"><strong>Instruction:</strong> ' + esc(r.instruction) + "</div>" : "") +
          "</div>" +
          '<div class="in-row">' +
            '<a class="in-btn" href="' + esc(r.detail_url || "#") + '"><span class="fa fa-eye"></span> Open Document</a>' +
            '<button type="button" class="in-btn in-btn-ok in-quick-rev" data-doc-id="' + esc(r.document_id) + '"><span class="fa fa-check"></span> Complete Review</button>' +
          "</div>" +
        "</article>";
      }).join("");

      box.querySelectorAll(".in-quick-rev").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var id = Number(this.getAttribute("data-doc-id"));
          var item = S.reviews.find(function (x) { return Number(x.document_id) === id; });
          openReviewModal(item);
        });
      });
      return;
    }

    if (S.tab === "returned") {
      var rets = filterRows(S.returned, function (r) {
        return (r.document_no || "") + " " + (r.subject || "") + " " + (r.returned_by_name || "") + " " + (r.return_reason || "");
      });
      if (!rets.length) {
        box.innerHTML = '<div class="in-empty"><span class="fa fa-reply" style="font-size:24px;color:var(--am);display:block;margin-bottom:6px;"></span>No returned documents waiting for you.</div>';
        return;
      }
      box.innerHTML = rets.map(function (r) {
        var isCreator = r.return_kind === "CREATOR";
        return '<article class="in-card returned">' +
          '<div class="in-card-main">' +
            '<div class="in-row">' +
              '<span class="in-code">' + esc(r.document_no || ("#" + r.document_id)) + "</span>" +
              '<span class="in-b in-b-wn">' + (isCreator ? "Returned to Creator" : ("Returned to Step: " + esc(r.step_name || ""))) + "</span>" +
              '<span class="in-b in-b-mu">' + esc(r.type_name) + " &middot; v" + esc(r.version_no) + "</span>" +
              priorityBadge(r.priority_code) +
            "</div>" +
            '<div class="in-card-subj">' + esc(r.subject) + "</div>" +
            '<div class="in-help">Returned by <strong>' + esc(r.returned_by_name || "-") + "</strong>" + (r.returned_at ? " on " + esc(r.returned_at) : "") + "</div>" +
            (r.return_reason ? '<div class="in-callout ret"><strong>Reason:</strong> ' + esc(r.return_reason) + "</div>" : "") +
          "</div>" +
          '<div class="in-row">' +
            (isCreator
              ? '<a class="in-btn in-btn-pr" href="' + esc(r.edit_url || "#") + '"><span class="fa fa-pencil"></span> Revise &amp; Resubmit</a>'
              : '<a class="in-btn in-btn-pr" href="' + esc(r.detail_url || "#") + '"><span class="fa fa-external-link"></span> Open &amp; Act</a>') +
          "</div>" +
        "</article>";
      }).join("");
      return;
    }

    // Tab 4: Received Approved Documents
    var recs = filterRows(S.received, function (r) {
      return (r.document_no || "") + " " + (r.subject || "") + " " + (r.sent_by_name || "") + " " + (r.message || "");
    });
    if (!recs.length) {
      box.innerHTML = '<div class="in-empty"><span class="fa fa-envelope-open-o" style="font-size:24px;color:var(--em);display:block;margin-bottom:6px;"></span>No shared approved documents received yet.</div>';
      return;
    }
    box.innerHTML = recs.map(function (r) {
      var isUnread = r.delivery_status === "UNREAD";
      var stCls = r.delivery_status === "ACKNOWLEDGED" ? "in-b-ok" : (r.delivery_status === "READ" ? "in-b-pr" : "in-b-wn");
      return '<article class="in-card' + (isUnread ? " unread" : "") + '">' +
        '<div class="in-card-main">' +
          '<div class="in-row">' +
            '<span class="in-code">' + esc(r.document_no || ("#" + r.document_id)) + "</span>" +
            '<span class="in-b ' + stCls + '">' + esc(r.delivery_status) + "</span>" +
            '<span class="in-b in-b-mu">' + esc(r.type_name) + "</span>" +
            '<span class="in-b in-b-in">' + (r.recipient_type === "DEPARTMENT" ? ("Dept: " + esc(r.recipient_dept_name || "")) : "Direct Share") + "</span>" +
          "</div>" +
          '<div class="in-card-subj">' + esc(r.subject) + "</div>" +
          '<div class="in-help">Shared by <strong>' + esc(r.sent_by_name) + "</strong> on " + esc(r.sent_at) +
            (r.acknowledged_at ? " &middot; Acknowledged " + esc(r.acknowledged_at) : "") + "</div>" +
          (r.message ? '<div class="in-callout">' + esc(r.message) + "</div>" : "") +
        "</div>" +
        '<div class="in-row">' +
          '<a class="in-btn" href="' + esc(r.detail_url || "#") + '"><span class="fa fa-eye"></span> Open</a>' +
          (r.can_mark_read_yn === "Y" ? '<button type="button" class="in-btn in-mark-read" data-dist="' + esc(r.distribution_id) + '">Mark Read</button>' : "") +
          (r.can_ack_yn === "Y" ? '<button type="button" class="in-btn in-btn-ok in-ack-rec" data-dist="' + esc(r.distribution_id) + '"><span class="fa fa-check"></span> Acknowledge</button>' : "") +
        "</div>" +
      "</article>";
    }).join("");

    box.querySelectorAll(".in-mark-read").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var id = this.getAttribute("data-dist");
        callAjax(S.cfg.callbacks.markViewed, { x01: id })
          .then(function (res) { applyData(res); showAlert("in-page-alert", "ok", res.message); })
          .catch(function (e) { showAlert("in-page-alert", "err", e.message); });
      });
    });
    box.querySelectorAll(".in-ack-rec").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var id = this.getAttribute("data-dist");
        callAjax(S.cfg.callbacks.acknowledgeReceived, { x01: id })
          .then(function (res) { applyData(res); showAlert("in-page-alert", "ok", res.message); })
          .catch(function (e) { showAlert("in-page-alert", "err", e.message); });
      });
    });
  }

  // ---------------------------------------------------------------------------
  // Quick Complete Review Modal
  // ---------------------------------------------------------------------------
  function openReviewModal(item) {
    if (!item) return;
    S.reviewDocId = item.document_id;
    showAlert("in-rm-err", "", "");
    $("in-rm-cmt").value = "";
    $("in-rm-meta").innerHTML = "<strong>" + esc(item.document_no) + " — " + esc(item.subject) + "</strong>" +
      '<div class="in-help" style="margin-top:3px;">Requested by ' + esc(item.requested_by_name) + "</div>" +
      (item.instruction ? '<div style="margin-top:4px;">' + esc(item.instruction) + "</div>" : "");
    $("in-bdp").classList.add("open");
    $("in-rev-modal").classList.add("open");
    $("in-rev-modal").setAttribute("aria-hidden", "false");
  }

  function closeReviewModal() {
    $("in-bdp").classList.remove("open");
    $("in-rev-modal").classList.remove("open");
    $("in-rev-modal").setAttribute("aria-hidden", "true");
  }

  function switchTab(tab) {
    S.tab = tab;
    document.querySelectorAll("#in-tabs .in-tab").forEach(function (b) {
      b.classList.toggle("active", b.getAttribute("data-tab") === tab);
    });
    renderQueue();
  }

  function bindEvents() {
    $("in-btn-refresh").addEventListener("click", function () {
      callAjax(S.cfg.callbacks.refreshInbox)
        .then(function (res) { applyData(res); })
        .catch(function (e) { showAlert("in-page-alert", "err", e.message); });
    });

    document.querySelectorAll("#in-tabs .in-tab").forEach(function (b) {
      b.addEventListener("click", function () { switchTab(this.getAttribute("data-tab")); });
    });
    document.querySelectorAll(".in-kpi[data-ktab]").forEach(function (k) {
      k.addEventListener("click", function () { switchTab(this.getAttribute("data-ktab")); });
    });

    $("in-q").addEventListener("input", renderQueue);
    $("in-prio").addEventListener("change", renderQueue);

    $("in-bdp").addEventListener("click", closeReviewModal);
    $("in-rm-close").addEventListener("click", closeReviewModal);
    $("in-rm-cancel").addEventListener("click", closeReviewModal);

    $("in-rm-confirm").addEventListener("click", function () {
      var cmt = ($("in-rm-cmt").value || "").trim();
      if (!cmt) { showAlert("in-rm-err", "err", "Review remarks are required."); return; }
      $("in-rm-confirm").disabled = true;
      callAjax(S.cfg.callbacks.completeReview, { x01: S.reviewDocId, x02: cmt })
        .then(function (res) {
          $("in-rm-confirm").disabled = false;
          closeReviewModal();
          applyData(res);
          showAlert("in-page-alert", "ok", res.message || "Review completed.");
        })
        .catch(function (e) {
          $("in-rm-confirm").disabled = false;
          showAlert("in-rm-err", "err", e.message);
        });
    });
  }

  function init(cfg) {
    S.cfg = cfg || { callbacks: {} };
    if (S.cfg.defaultTab) S.tab = S.cfg.defaultTab;
    var el = $("df-in-init-data");
    if (!el) return;

    try {
      S.boot = JSON.parse(el.textContent || "{}");
    } catch (e) {
      showAlert("in-page-alert", "err", "Failed to parse Page 130 bootstrap data.");
      return;
    }

    if (S.boot.current_user) {
      $("in-user-chip").textContent = S.boot.current_user.emp_name + " (" + S.boot.current_user.emp_code + ")";
    }
    S.urls = S.boot.urls || {};
    if (S.urls.p120_create) $("in-link-create").setAttribute("href", S.urls.p120_create);
    if (S.urls.p133_tracking) $("in-link-track").setAttribute("href", S.urls.p133_tracking);

    bindEvents();
    applyData(S.boot);
  }

  return { init: init };
})();
