/* ============================================================================
   Page 133 - Document List & Live Tracking Studio (Global Module)
   Load via: Page 133 -> JavaScript -> Function and Global Variable Declaration
             OR Static Application File (#APP_FILES#p133_document_tracking_global.js)
   ============================================================================ */

var DFDocumentTrackingPage = (function () {
  "use strict";

  var S = {
    cfg: null,
    boot: null,
    scope: "MY_DOCS",
    status: "ALL",
    typeId: "",
    search: "",
    kpis: {},
    docs: [],
    urls: {},
    activeDoc: null,
    drawerTab: "route",
    searchTimer: null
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
    if (hours === null || hours === undefined) return { text: "-", cls: "tr-help" };
    var h = parseFloat(hours);
    if (isNaN(h) || h < 0) h = 0;
    var text;
    if (h < 1) {
      text = Math.max(1, Math.round(h * 60)) + "m";
    } else if (h < 24) {
      text = h.toFixed(1).replace(/\.0$/, "") + "h";
    } else {
      var d = Math.floor(h / 24);
      var rem = Math.round(h - d * 24);
      text = d + "d" + (rem > 0 ? " " + rem + "h" : "");
    }
    var cls = h >= 72 ? "tr-wait-er" : (h >= 24 ? "tr-wait-wn" : "tr-wait-ok");
    return { text: text, cls: cls };
  }

  function statusBadge(st) {
    var map = {
      DRAFT:        { cls: "tr-b-mu", lbl: "Draft" },
      SUBMITTED:    { cls: "tr-b-pr", lbl: "Submitted" },
      IN_PROCESS:   { cls: "tr-b-pr", lbl: "In Process" },
      UNDER_REVIEW: { cls: "tr-b-vi", lbl: "Under Review" },
      RETURNED:     { cls: "tr-b-wn", lbl: "Returned" },
      APPROVED:     { cls: "tr-b-ok", lbl: "Approved" },
      CLOSED:       { cls: "tr-b-ok", lbl: "Closed" },
      REJECTED:     { cls: "tr-b-er", lbl: "Rejected" },
      CANCELLED:    { cls: "tr-b-mu", lbl: "Cancelled" }
    };
    var m = map[st] || { cls: "tr-b-mu", lbl: st || "-" };
    return '<span class="tr-b ' + m.cls + '">' + esc(m.lbl) + "</span>";
  }

  function priorityBadge(p) {
    if (!p || p === "NORMAL") return "";
    var cls = p === "URGENT" ? "tr-b-er" : (p === "HIGH" ? "tr-b-wn" : "tr-b-mu");
    return '<span class="tr-b ' + cls + '">' + esc(p) + "</span>";
  }

  function callAjax(name, data) {
    return new Promise(function (resolve, reject) {
      apex.server.process(name, data || {}, {
        dataType: "json",
        success: function (res) {
          if (res && res.ok === false) reject(new Error(res.error_msg || "Request failed."));
          else resolve(res || { ok: true });
        },
        error: function (jqXHR, textStatus, errorThrown) {
          reject(new Error(errorThrown || textStatus || "Server error."));
        }
      });
    });
  }

  function showAlert(msg) {
    var el = $("tr-page-alert");
    if (!el) return;
    if (!msg) { el.className = "tr-alert"; el.innerHTML = ""; return; }
    el.className = "tr-alert show tr-alert-err";
    el.innerHTML = '<span class="fa fa-times-circle"></span><span style="flex:1;">' + esc(msg) + '</span>' +
      '<button type="button" class="tr-btn tr-btn-xs tr-btn-gh" onclick="this.parentNode.className=\'tr-alert\'">&times;</button>';
  }

  function urlForEdit(doc) {
    if (doc && doc.edit_url) return doc.edit_url;
    return "#";
  }

  function urlForDetail(doc) {
    if (doc && doc.detail_url) return doc.detail_url;
    return "#";
  }

  function urlForPrint(doc) {
    if (doc && doc.print_url) return doc.print_url;
    if (doc && doc.document_id && S.urls && S.urls.p150_print_tpl) {
      return S.urls.p150_print_tpl.replace("__DOC_ID__", encodeURIComponent(String(doc.document_id)));
    }
    return "#";
  }

  // ---------------------------------------------------------------------------
  // Render KPIs & Table
  // ---------------------------------------------------------------------------
  function renderKpis() {
    var k = S.kpis || {};
    $("tr-kv-total").textContent = String(k.total || 0);
    $("tr-ks-total").textContent = (k.draft || 0) + " draft(s)";
    $("tr-kv-pend").textContent = String(k.pending_all || 0);
    $("tr-ks-pend").textContent = (k.in_process || 0) + " in process, " + (k.under_review || 0) + " under review";
    $("tr-kv-ret").textContent = String(k.returned || 0);
    $("tr-kv-app").textContent = String(k.approved || 0);
    $("tr-ks-app").textContent = (k.rejected || 0) + " rejected, " + (k.cancelled || 0) + " cancelled";
  }

  function renderPendingCell(d) {
    if (d.current_status === "DRAFT") {
      return '<div class="tr-help"><span class="fa fa-pencil"></span> Not submitted yet (Creator draft)</div>';
    }
    if (d.current_status === "APPROVED" || d.current_status === "CLOSED") {
      return '<div style="color:var(--em);font-weight:600;"><span class="fa fa-check-circle"></span> Completed' +
        (d.approved_at ? '<div class="tr-help">Approved ' + esc(d.approved_at) + "</div>" : "") + "</div>";
    }
    if (d.current_status === "REJECTED") {
      return '<div style="color:var(--rs);font-weight:600;"><span class="fa fa-times-circle"></span> Rejected</div>';
    }
    if (d.current_status === "CANCELLED") {
      return '<div class="tr-help"><span class="fa fa-ban"></span> Cancelled</div>';
    }
    if (d.current_status === "RETURNED" && !d.current_step_name) {
      return '<div><strong style="color:#b45309;"><span class="fa fa-reply"></span> Returned to Creator</strong>' +
        '<div class="tr-help">' + esc(d.creator_name || "-") + " (" + esc(d.creator_emp_code || "-") + ")</div></div>";
    }

    var html = '<div><strong>' + esc(d.current_step_name || "Workflow Step") + "</strong>";
    if (d.current_assignee_name) {
      html += '<div class="tr-help"><span class="fa fa-user-o"></span> ' + esc(d.current_assignee_name) +
        " (" + esc(d.current_assignee_emp_code || "") + ")" +
        (d.current_assignee_designation ? " &middot; " + esc(d.current_assignee_designation) : "") + "</div>";
    }
    if (d.current_status === "UNDER_REVIEW" && d.active_reviewer_name) {
      html += '<div class="tr-help" style="color:var(--vi);font-weight:600;"><span class="fa fa-commenting-o"></span> Awaiting Review: ' +
        esc(d.active_reviewer_name) + " (" + esc(d.active_reviewer_code || "") + ")</div>";
    }
    html += "</div>";
    return html;
  }

  function renderProgressCell(d) {
    var tot = Number(d.total_steps || 0);
    var done = Number(d.completed_steps || 0);
    if (!tot) return '<span class="tr-help">-</span>';
    var pct = Math.min(100, Math.round((done / tot) * 100));
    var cls = d.current_status === "APPROVED" ? "ok" : (d.current_status === "RETURNED" ? "wn" : "");
    return '<div class="tr-help" style="font-weight:700;">' + done + " / " + tot + " steps (" + pct + '%)</div>' +
      '<div class="tr-prog"><div class="tr-prog-bar ' + cls + '" style="width:' + pct + '%;"></div></div>';
  }

  function renderTable() {
    var tbody = $("tr-tbody");
    $("tr-result-cnt").textContent = S.docs.length + (S.docs.length === 1 ? " document" : " documents");

    if (!S.docs.length) {
      tbody.innerHTML = '<tr><td colspan="6" class="tr-empty">No documents match the current filters.</td></tr>';
      return;
    }

    tbody.innerHTML = S.docs.map(function (d) {
      var w = fmtWait(d.elapsed_hours);
      var rowCls = d.action_needed_yn === "Y" ? "tr-row-act" : "";
      var docNoHtml = d.document_no
        ? '<span class="tr-code">' + esc(d.document_no) + "</span>"
        : '<span class="tr-code">DRAFT #' + esc(d.document_id) + "</span>";
      var amtHtml = d.total_amount !== null && d.total_amount !== undefined
        ? ' &middot; <strong>' + esc(fmtMoney(d.total_amount, d.currency_code)) + "</strong>" : "";

      var actions = '<button type="button" class="tr-btn tr-btn-xs tr-btn-ins tr-act-track" data-id="' + esc(d.document_id) + '"><span class="fa fa-eye"></span> Track</button>';
      if (d.can_edit_yn === "Y") {
        actions += ' <a class="tr-btn tr-btn-xs tr-btn-wn tr-act-link" href="' + esc(urlForEdit(d)) + '"><span class="fa fa-pencil"></span> ' +
          (d.current_status === "RETURNED" ? "Revise" : "Edit") + "</a>";
      } else {
        actions += ' <a class="tr-btn tr-btn-xs tr-act-link" href="' + esc(urlForDetail(d)) + '"><span class="fa fa-external-link"></span> Open</a>';
      }
      actions += ' <a class="tr-btn tr-btn-xs tr-act-link" href="' + esc(urlForPrint(d)) + '" target="_blank" rel="noopener" title="Print Document"><span class="fa fa-print"></span> Print</a>';

      return '<tr class="' + rowCls + '" data-id="' + esc(d.document_id) + '">' +
        "<td>" +
          '<div class="tr-row">' + docNoHtml + '<span class="tr-b tr-b-mu">' + esc(d.type_code) + "</span>" + priorityBadge(d.priority_code) +
            (d.action_needed_yn === "Y" ? '<span class="tr-b tr-b-wn"><span class="fa fa-bolt"></span> Your Action</span>' : "") +
          "</div>" +
          '<div class="tr-subj">' + esc(d.subject) + "</div>" +
          '<div class="tr-help">' + esc(d.department_name || "") + (d.company_code ? " &middot; " + esc(d.company_code) : "") + amtHtml + "</div>" +
        "</td>" +
        "<td>" + statusBadge(d.current_status) +
          '<div class="tr-help" style="margin-top:4px;">' + esc(d.updated_at || "") + "</div>" +
        "</td>" +
        "<td>" + renderPendingCell(d) + "</td>" +
        "<td>" + renderProgressCell(d) + "</td>" +
        '<td><div class="' + w.cls + '">' + esc(w.text) + "</div>" +
          (d.pending_since ? '<div class="tr-help">since ' + esc(d.pending_since) + "</div>" : "") +
        "</td>" +
        '<td style="text-align:right;white-space:nowrap;">' + actions + "</td>" +
      "</tr>";
    }).join("");

    tbody.querySelectorAll("tr[data-id]").forEach(function (tr) {
      tr.addEventListener("click", function (ev) {
        if (ev.target.closest("a.tr-act-link")) return;
        openTrackingDrawer(Number(this.getAttribute("data-id")));
      });
    });
  }

  // ---------------------------------------------------------------------------
  // Refresh List via AJAX
  // ---------------------------------------------------------------------------
  function loadList() {
    showAlert("");
    callAjax(S.cfg.callbacks.listTracking, {
      x01: S.scope,
      x02: S.status,
      x03: S.typeId,
      x04: S.search
    }).then(function (res) {
      S.kpis = res.kpis || {};
      S.docs = res.documents || [];
      renderKpis();
      renderTable();
    }).catch(function (err) {
      showAlert(err.message);
    });
  }

  // ---------------------------------------------------------------------------
  // Live Tracking Slide-Over Drawer
  // ---------------------------------------------------------------------------
  function openTrackingDrawer(docId) {
    $("tr-bdp").classList.add("open");
    $("tr-drw").classList.add("open");
    $("tr-drw").setAttribute("aria-hidden", "false");
    $("tr-d-docno").textContent = "Loading...";
    $("tr-d-status").className = "tr-b tr-b-mu";
    $("tr-d-status").textContent = "";
    $("tr-d-subj").textContent = "";
    $("tr-d-banner").innerHTML = "";
    $("tr-d-body").innerHTML = '<div class="tr-empty"><span class="fa fa-spinner fa-spin"></span> Loading live tracking details...</div>';
    $("tr-d-foot").innerHTML = "";

    callAjax(S.cfg.callbacks.getDocumentTracking, { x01: docId })
      .then(function (res) {
        S.activeDoc = res.document;
        S.drawerTab = "route";
        renderDrawer();
      })
      .catch(function (err) {
        $("tr-d-body").innerHTML = '<div class="tr-empty" style="color:var(--rs);">' + esc(err.message) + "</div>";
      });
  }

  function closeDrawer() {
    $("tr-bdp").classList.remove("open");
    $("tr-drw").classList.remove("open");
    $("tr-drw").setAttribute("aria-hidden", "true");
  }

  function renderDrawer() {
    var d = S.activeDoc;
    if (!d) return;

    $("tr-d-docno").textContent = d.document_no || ("DRAFT #" + d.document_id);
    $("tr-d-status").outerHTML = statusBadge(d.current_status).replace('class="tr-b', 'id="tr-d-status" class="tr-b');
    $("tr-d-subj").textContent = d.subject || "";

    // Banner: Where is it waiting right now?
    var w = fmtWait(d.elapsed_hours);
    var bannerHtml = '<div class="tr-row" style="justify-content:space-between;">' +
      "<div>" + renderPendingCell(d) + "</div>" +
      (d.elapsed_hours !== null && d.elapsed_hours !== undefined
        ? '<div style="text-align:right;"><div class="tr-help">Waiting</div><div class="' + w.cls + '">' + esc(w.text) + "</div></div>"
        : "") +
    "</div>";
    $("tr-d-banner").innerHTML = bannerHtml;

    // Update active tab pill
    document.querySelectorAll("#tr-d-tabs .tr-d-tab").forEach(function (t) {
      t.classList.toggle("active", t.getAttribute("data-dtab") === S.drawerTab);
    });

    // Tab body
    if (S.drawerTab === "route") {
      renderDrawerRoute(d);
    } else if (S.drawerTab === "timeline") {
      renderDrawerTimeline(d);
    } else {
      renderDrawerDetails(d);
    }

    // Footer actions
    var ft = '<button type="button" class="tr-btn" id="tr-ft-close">Close</button>';
    ft += '<a class="tr-btn" href="' + esc(urlForPrint(d)) + '" target="_blank" rel="noopener"><span class="fa fa-print"></span> Print</a>';
    if (d.can_edit_yn === "Y") {
      ft += '<a class="tr-btn tr-btn-pr" href="' + esc(urlForEdit(d)) + '"><span class="fa fa-pencil"></span> ' +
        (d.current_status === "RETURNED" ? "Revise & Resubmit" : "Edit Draft") + "</a>";
    } else {
      ft += '<a class="tr-btn tr-btn-pr" href="' + esc(urlForDetail(d)) + '"><span class="fa fa-external-link"></span> Open Document Detail</a>';
    }
    $("tr-d-foot").innerHTML = ft;
    $("tr-ft-close").addEventListener("click", closeDrawer);
  }

  function renderDrawerRoute(d) {
    var steps = d.route_steps || [];
    if (!steps.length) {
      $("tr-d-body").innerHTML = '<div class="tr-empty">No route steps snapshotted yet. Route is generated upon submission.</div>';
      return;
    }

    var html = '<div class="tr-stepper">';
    for (var i = 0; i < steps.length; i++) {
      var st = steps[i];
      var badgeCls = st.status === "COMPLETED" ? "tr-b-ok" : (st.status === "ACTIVE" ? "tr-b-pr" : (st.status === "RETURNED" ? "tr-b-wn" : "tr-b-mu"));
      var stLbl = st.status === "ACTIVE" ? "WAITING HERE" : st.status;
      html += '<div class="tr-step st-' + esc(st.status) + '">' +
        '<div class="tr-row" style="justify-content:space-between;">' +
          '<strong>' + esc(st.step_no) + ". " + esc(st.step_name) + (st.is_final_yn === "Y" ? ' <span class="tr-b tr-b-ok">Final</span>' : "") + "</strong>" +
          '<span class="tr-b ' + badgeCls + '">' + esc(stLbl) + "</span>" +
        "</div>" +
        '<div style="margin-top:4px;font-size:12.5px;"><span class="fa fa-user-o"></span> <strong>' + esc(st.assigned_employee_name || "-") + "</strong> (" + esc(st.assigned_emp_code || "-") + ")" +
          (st.assigned_designation ? ' <span class="tr-help">&middot; ' + esc(st.assigned_designation) + "</span>" : "") +
        "</div>" +
        (st.role_name ? '<div class="tr-help">Role: ' + esc(st.role_name) + " &middot; Action: " + esc(st.action_required) + "</div>" : '<div class="tr-help">Action: ' + esc(st.action_required) + "</div>") +
        (st.delegated_from_name ? '<div class="tr-help" style="color:#b45309;"><span class="fa fa-exchange"></span> Delegated from ' + esc(st.delegated_from_name) + "</div>" : "") +
        (st.started_at || st.completed_at
          ? '<div class="tr-help" style="margin-top:4px;">' +
              (st.started_at ? "Started: " + esc(st.started_at) : "") +
              (st.completed_at ? " &middot; Completed: " + esc(st.completed_at) : "") +
            "</div>" : "") +
      "</div>";
    }
    html += "</div>";
    $("tr-d-body").innerHTML = html;
  }

  function renderDrawerTimeline(d) {
    var tl = d.timeline || [];
    if (!tl.length) {
      $("tr-d-body").innerHTML = '<div class="tr-empty">No activity recorded yet.</div>';
      return;
    }
    var html = '<div class="tr-tl">';
    for (var i = 0; i < tl.length; i++) {
      var ev = tl[i];
      html += '<div class="tr-tl-item">' +
        '<div class="tr-row" style="justify-content:space-between;">' +
          '<span class="tr-b tr-b-in">' + esc(ev.action_type) + "</span>" +
          '<span class="tr-help">' + esc(ev.action_at) + "</span>" +
        "</div>" +
        '<div style="margin-top:5px;font-size:12.5px;"><strong>' + esc(ev.action_by_name || "-") + "</strong>" +
          (ev.action_to_name ? ' &rarr; <strong>' + esc(ev.action_to_name) + "</strong>" : "") +
          (ev.step_name ? ' <span class="tr-help">(' + esc(ev.step_name) + ")</span>" : "") +
        "</div>" +
        (ev.comments ? '<div class="tr-tl-cmt">' + esc(ev.comments) + "</div>" : "") +
      "</div>";
    }
    html += "</div>";
    $("tr-d-body").innerHTML = html;
  }

  function renderDrawerDetails(d) {
    var html = '<div class="tr-meta-grid">' +
      '<div class="tr-meta-box"><div class="tr-help">Document Type</div><strong>' + esc(d.type_name) + "</strong></div>" +
      '<div class="tr-meta-box"><div class="tr-help">Creator</div><strong>' + esc(d.creator_name) + " (" + esc(d.creator_emp_code) + ")</strong></div>" +
      '<div class="tr-meta-box"><div class="tr-help">Department / Company</div><strong>' + esc(d.department_name || "-") + (d.company_code ? " / " + esc(d.company_code) : "") + "</strong></div>" +
      '<div class="tr-meta-box"><div class="tr-help">Date / Version</div><strong>' + esc(d.document_date || "-") + " &middot; v" + esc(d.version_no) + "</strong></div>";

    if (d.is_purchase_yn === "Y") {
      html += '<div class="tr-meta-box"><div class="tr-help">Primary Item</div><strong>' + esc(d.primary_item_name || "-") + "</strong></div>" +
        '<div class="tr-meta-box"><div class="tr-help">Approx. Amount</div><strong>' + esc(fmtMoney(d.total_amount, d.currency_code)) + "</strong></div>";
    }
    html += "</div>";

    if (d.attachments && d.attachments.length) {
      html += '<div style="margin-bottom:12px;"><strong style="font-size:12.5px;">Attachments (' + d.attachments.length + ")</strong>" +
        d.attachments.map(function (a) {
          return '<div class="tr-help" style="margin-top:3px;"><span class="fa fa-paperclip"></span> ' + esc(a.file_name) + " (v" + esc(a.version_no) + ")</div>";
        }).join("") + "</div>";
    }

    html += '<div style="margin-bottom:6px;"><strong style="font-size:12.5px;">Document Content</strong></div>' +
      '<div class="tr-body-box">' + (d.body_clob || '<span class="tr-help">No body content.</span>') + "</div>";
    $("tr-d-body").innerHTML = html;
  }

  // ---------------------------------------------------------------------------
  // Event Binding & Init
  // ---------------------------------------------------------------------------
  function syncStatusPills() {
    document.querySelectorAll("#tr-status-pills .tr-pill").forEach(function (p) {
      p.classList.toggle("active", p.getAttribute("data-st") === S.status);
    });
  }

  function bindEvents() {
    $("tr-btn-refresh").addEventListener("click", loadList);
    $("tr-drw-close").addEventListener("click", closeDrawer);
    $("tr-bdp").addEventListener("click", closeDrawer);

    document.querySelectorAll("#tr-scope-tabs .tr-tab").forEach(function (btn) {
      btn.addEventListener("click", function () {
        S.scope = this.getAttribute("data-scope");
        document.querySelectorAll("#tr-scope-tabs .tr-tab").forEach(function (b) {
          b.classList.toggle("active", b === btn);
        });
        loadList();
      });
    });

    document.querySelectorAll("#tr-status-pills .tr-pill").forEach(function (p) {
      p.addEventListener("click", function () {
        S.status = this.getAttribute("data-st");
        syncStatusPills();
        loadList();
      });
    });

    document.querySelectorAll(".tr-kpi[data-kstat]").forEach(function (card) {
      card.addEventListener("click", function () {
        S.status = this.getAttribute("data-kstat");
        syncStatusPills();
        loadList();
      });
    });

    $("tr-type-sel").addEventListener("change", function () {
      S.typeId = this.value;
      loadList();
    });

    $("tr-q").addEventListener("input", function () {
      S.search = this.value;
      if (S.searchTimer) clearTimeout(S.searchTimer);
      S.searchTimer = setTimeout(loadList, 280);
    });

    document.querySelectorAll("#tr-d-tabs .tr-d-tab").forEach(function (t) {
      t.addEventListener("click", function () {
        S.drawerTab = this.getAttribute("data-dtab");
        renderDrawer();
      });
    });
  }

  function init(cfg) {
    S.cfg = cfg || { callbacks: {} };
    if (S.cfg.defaultScope) S.scope = S.cfg.defaultScope;
    var el = $("df-tr-init-data");
    if (!el) return;

    try {
      S.boot = JSON.parse(el.textContent || "{}");
    } catch (e) {
      showAlert("Failed to parse Page 133 bootstrap data.");
      return;
    }

    S.kpis = S.boot.kpis || {};
    S.docs = S.boot.documents || [];
    S.urls = S.boot.urls || {};

    if (S.urls.p120_create) $("tr-link-create").setAttribute("href", S.urls.p120_create);

    var tc = S.boot.tab_counts || {};
    $("tr-tc-my").textContent = String(tc.my_docs || 0);
    $("tr-tc-act").textContent = String(tc.action_needed || 0);
    $("tr-tc-all").textContent = String(tc.all_visible || 0);

    var types = S.boot.document_types || [];
    $("tr-type-sel").innerHTML = '<option value="">All Document Types</option>' + types.map(function (t) {
      return '<option value="' + esc(t.type_id) + '">' + esc(t.type_name) + "</option>";
    }).join("");

    bindEvents();
    renderKpis();
    renderTable();
  }

  return { init: init };
})();
