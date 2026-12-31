/* ============================================================================
   Page 109 - Workflow Master Studio (Global Declaration)
   Oracle APEX 21.2 - DF_WORKFLOW

   Where to place:
     - Option A (Recommended): Upload to Shared Components -> Static Application Files
       and reference #APP_FILES#p109_workflow_global.js in Page 109 -> JavaScript -> File URLs.
     - Option B: Paste directly into Page 109 -> JavaScript ->
       Function and Global Variable Declaration.

   Initialization:
     - Call DFWorkflowPage.init(...) in Page 109 -> JavaScript ->
       Execute when Page Loads (see p109_workflow_init.js).

   AJAX Callbacks used on Page 109:
     - LIST_WORKFLOWS
     - GET_WORKFLOW
     - SAVE_WORKFLOW
     - TOGGLE_WORKFLOW_ACTIVE
     - CREATE_NEW_VERSION
   ============================================================================ */

window.DFWorkflowPage = (function () {
  "use strict";

  var DEFAULTS = {
    rootId: "df-wf-root",
    initDataId: "df-wf-init-data",
    defaultView: "cards",
    defaultActiveOnCreate: false,
    callbacks: {
      list: "LIST_WORKFLOWS",
      get: "GET_WORKFLOW",
      save: "SAVE_WORKFLOW",
      toggle: "TOGGLE_WORKFLOW_ACTIVE",
      newVersion: "CREATE_NEW_VERSION"
    }
  };

  var cfg = null;
  var initialized = false;
  var root = null;
  var dom = {};

  var state = {
    today: "",
    policyPageUrl: "",
    kpis: { total: 0, current: 0, inactive: 0, types_covered: 0 },
    workflows: [],
    lovs: {
      doc_types: [],
      companies: [],
      units: [],
      locations: [],
      departments: []
    },
    filters: {
      q: "",
      typeId: "",
      scope: "ALL",
      status: "ALL",
      view: "cards"
    },
    simWinnerId: null,
    editingId: null,
    editingDocCount: 0,
    isSaving: false
  };

  // ---------------------------------------------------------------------------
  // Utility Helpers
  // ---------------------------------------------------------------------------
  function esc(v) {
    return apex.util.escapeHTML(v === null || v === undefined ? "" : String(v));
  }

  function numOrNull(v) {
    if (v === null || v === undefined || String(v).trim() === "") return null;
    var n = Number(v);
    return isNaN(n) ? null : n;
  }

  function strOrNull(v) {
    if (v === null || v === undefined) return null;
    var s = String(v).trim();
    return s === "" ? null : s;
  }

  function extractAjaxError(jqXHR, textStatus, errorThrown) {
    console.error("APEX AJAX Error:", {
      textStatus: textStatus,
      errorThrown: errorThrown,
      responseText: jqXHR && jqXHR.responseText
    });
    if (errorThrown && String(errorThrown) !== "APEX") {
      return String(errorThrown);
    }
    if (jqXHR && jqXHR.responseText) {
      try {
        var parsed = JSON.parse(jqXHR.responseText);
        if (parsed.error_msg) return parsed.error_msg;
        if (parsed.error) return parsed.error;
        if (parsed.message) return parsed.message;
      } catch (e) {
        return jqXHR.responseText.slice(0, 300);
      }
    }
    return textStatus || "Unexpected server error.";
  }

  function statusBadgeClass(status) {
    switch (status) {
      case "CURRENT": return "wf-badge-current";
      case "FUTURE":  return "wf-badge-future";
      case "EXPIRED": return "wf-badge-expired";
      default:        return "wf-badge-inactive";
    }
  }

  function showAlert(el, kind, msg) {
    if (!el) return;
    var cls = kind === "ok"
      ? "wf-alert-ok"
      : kind === "warn"
      ? "wf-alert-warn"
      : kind === "info"
      ? "wf-alert-info"
      : "wf-alert-err";
    var icon = kind === "ok"
      ? "fa-check-circle"
      : kind === "info"
      ? "fa-info-circle"
      : "fa-exclamation-triangle";
    el.className = "wf-alert show " + cls;
    el.innerHTML = '<span class="fa ' + icon + '"></span><span>' + esc(msg) + "</span>";
    el.scrollIntoView({ behavior: "smooth", block: "nearest" });
  }

  function clearAlert(el) {
    if (!el) return;
    el.className = "wf-alert";
    el.innerHTML = "";
  }

  function populateSelect(selectEl, items, placeholder, selectedVal, labelFn, valFn) {
    if (!selectEl) return;
    var html = '<option value="">' + esc(placeholder) + "</option>";
    for (var i = 0; i < items.length; i++) {
      var val = String(valFn(items[i]));
      var sel = selectedVal !== null && selectedVal !== undefined && String(selectedVal) === val
        ? " selected"
        : "";
      html += '<option value="' + esc(val) + '"' + sel + ">" + esc(labelFn(items[i])) + "</option>";
    }
    selectEl.innerHTML = html;
  }

  function findLovCode(list, idVal) {
    var num = numOrNull(idVal);
    if (num === null) return "";
    for (var i = 0; i < list.length; i++) {
      if (Number(list[i].id) === num) return list[i].code || "";
    }
    return "";
  }

  // ---------------------------------------------------------------------------
  // Centralized APEX AJAX Layer
  // ---------------------------------------------------------------------------
  var api = {
    call: function (processName, data, onSuccess, onError) {
      apex.server.process(processName, data || {}, {
        dataType: "json",
        success: function (res) {
          if (res && res.ok) {
            onSuccess(res);
          } else {
            onError((res && (res.error_msg || res.error)) || "Operation failed.");
          }
        },
        error: function (jqXHR, textStatus, errorThrown) {
          onError(extractAjaxError(jqXHR, textStatus, errorThrown));
        }
      });
    },

    list: function (onSuccess, onError) {
      api.call(cfg.callbacks.list, {}, onSuccess, onError);
    },

    get: function (workflowId, onSuccess, onError) {
      api.call(cfg.callbacks.get, { x01: String(workflowId) }, onSuccess, onError);
    },

    save: function (payload, onSuccess, onError) {
      var chunks = apex.server.chunk(JSON.stringify(payload));
      var f01Arr = Array.isArray(chunks) ? chunks : [chunks];
      api.call(cfg.callbacks.save, { f01: f01Arr }, onSuccess, onError);
    },

    toggleActive: function (workflowId, targetYn, onSuccess, onError) {
      api.call(cfg.callbacks.toggle, { x01: String(workflowId), x02: targetYn }, onSuccess, onError);
    },

    createNewVersion: function (workflowId, copyStepsYn, onSuccess, onError) {
      api.call(cfg.callbacks.newVersion, { x01: String(workflowId), x02: copyStepsYn }, onSuccess, onError);
    }
  };

  // ---------------------------------------------------------------------------
  // Filtering and Client-Side Resolution Simulator
  // ---------------------------------------------------------------------------
  function buildSearchBlob(w) {
    var stepText = (w.steps || []).map(function (s) {
      return (s.step_name || "") + " " + (s.actor_label || "");
    }).join(" ");
    return (
      (w.workflow_code || "") + " " +
      (w.workflow_name || "") + " " +
      (w.type_name || "") + " " +
      (w.type_code || "") + " " +
      (w.scope_summary || "") + " " +
      stepText
    ).toLowerCase();
  }

  function getFilteredWorkflows() {
    var q = state.filters.q.trim().toLowerCase();
    var tId = state.filters.typeId;
    var sc = state.filters.scope;
    var st = state.filters.status;

    return state.workflows.filter(function (w) {
      if (st !== "ALL" && w.effective_status !== st) return false;
      if (tId && String(w.type_id) !== String(tId)) return false;
      if (sc === "GLOBAL" && Number(w.scope_specificity) !== 0) return false;
      if (sc === "SCOPED" && Number(w.scope_specificity) === 0) return false;
      if (q && buildSearchBlob(w).indexOf(q) === -1) return false;
      return true;
    });
  }

  function runMatchSimulator() {
    if (!dom.simPanel || !dom.simPanel.classList.contains("open")) {
      state.simWinnerId = null;
      return;
    }

    var tId = numOrNull(dom.simType.value);
    var cId = numOrNull(dom.simCompany.value);
    var uId = numOrNull(dom.simUnit.value);
    var lId = numOrNull(dom.simLocation.value);
    var dId = numOrNull(dom.simDept.value);
    var asOf = dom.simDate.value || state.today;

    if (!tId) {
      state.simWinnerId = null;
      dom.simResult.className = "wf-sim-result";
      dom.simResult.innerHTML = "Select a Document Type to see which active workflow will be selected at submission time.";
      renderList();
      return;
    }

    var candidates = state.workflows.filter(function (w) {
      if (w.active_yn !== "Y") return false;
      if (Number(w.type_id) !== tId) return false;
      if (w.effective_from && asOf < w.effective_from) return false;
      if (w.effective_to && asOf > w.effective_to) return false;
      if (w.company_id !== null && w.company_id !== undefined && Number(w.company_id) !== cId) return false;
      if (w.unit_id !== null && w.unit_id !== undefined && Number(w.unit_id) !== uId) return false;
      if (w.location_id !== null && w.location_id !== undefined && Number(w.location_id) !== lId) return false;
      if (w.department_id !== null && w.department_id !== undefined && Number(w.department_id) !== dId) return false;
      return true;
    });

    candidates.sort(function (a, b) {
      if (b.scope_specificity !== a.scope_specificity) return b.scope_specificity - a.scope_specificity;
      if (a.priority_no !== b.priority_no) return a.priority_no - b.priority_no;
      if (b.version_no !== a.version_no) return b.version_no - a.version_no;
      return a.workflow_id - b.workflow_id;
    });

    if (candidates.length === 0) {
      state.simWinnerId = null;
      dom.simResult.className = "wf-sim-result empty";
      dom.simResult.innerHTML =
        '<span class="fa fa-exclamation-triangle"></span> <strong>No active workflow matches</strong> this combination on ' +
        esc(asOf) + ". Submitting such a document would raise ORA-20020.";
    } else {
      var win = candidates[0];
      state.simWinnerId = win.workflow_id;
      var extra = candidates.length > 1
        ? " (" + (candidates.length - 1) + " lower-ranked fallback candidate" + (candidates.length > 2 ? "s" : "") + " also matched)"
        : "";
      dom.simResult.className = "wf-sim-result matched";
      dom.simResult.innerHTML =
        '<span class="fa fa-check-circle"></span> <strong>Matched Winner:</strong> ' +
        esc(win.workflow_name) + ' <span class="wf-code-tag">' + esc(win.workflow_code) + " v" + esc(win.version_no) + "</span> " +
        "— Specificity <strong>" + esc(win.scope_specificity) + "/4</strong>, Priority <strong>" + esc(win.priority_no) + "</strong>" +
        esc(extra) + ".";
    }

    renderList();
  }

  // ---------------------------------------------------------------------------
  // UI Renderers
  // ---------------------------------------------------------------------------
  function renderKpis() {
    if (dom.kpiTotal)    dom.kpiTotal.textContent    = state.kpis.total;
    if (dom.kpiCurrent)  dom.kpiCurrent.textContent  = state.kpis.current;
    if (dom.kpiInactive) dom.kpiInactive.textContent = state.kpis.inactive;
    if (dom.kpiTypes)    dom.kpiTypes.textContent    = state.kpis.types_covered;
  }

  function renderStepStripHtml(steps) {
    var activeSteps = (steps || []).filter(function (s) { return s.active_yn === "Y"; });
    if (!activeSteps.length) {
      return '<span class="wf-step-empty"><span class="fa fa-exclamation-triangle"></span> No active workflow steps configured yet</span>';
    }
    var html = "";
    for (var i = 0; i < activeSteps.length; i++) {
      var s = activeSteps[i];
      if (i > 0) html += '<span class="wf-step-arrow fa fa-arrow-right"></span>';
      var title = "Step #" + s.step_no + " (" + s.step_type + " / " + s.action_required + "): " + s.actor_label;
      html +=
        '<span class="wf-step-chip" title="' + esc(title) + '">' +
        '<span class="wf-step-chip-no">#' + esc(s.step_no) + "</span>" +
        "<span>" + esc(s.step_name) + "</span>" +
        '<span class="wf-step-chip-actor">(' + esc(s.actor_label) + ")</span>" +
        "</span>";
    }
    return html;
  }

  function renderCardsHtml(list) {
    var html = "";
    for (var i = 0; i < list.length; i++) {
      var w = list[i];
      var isWinner = state.simWinnerId !== null && w.workflow_id === state.simWinnerId;
      var effText = (w.effective_from_disp || w.effective_from) + " to " + (w.effective_to_disp || "Open-ended");
      var toggleHtml = w.active_yn === "Y"
        ? '<button type="button" class="wf-btn wf-btn-sm wf-btn-danger-soft wf-js-toggle" data-id="' + w.workflow_id + '" data-target="N"><span class="fa fa-ban"></span> Deactivate</button>'
        : '<button type="button" class="wf-btn wf-btn-sm wf-btn-emerald-soft wf-js-toggle" data-id="' + w.workflow_id + '" data-target="Y"><span class="fa fa-check"></span> Activate</button>';

      html += '<article class="wf-card' + (isWinner ? " sim-winner" : "") + '" data-id="' + w.workflow_id + '">';

      html += '  <div class="wf-card-top">';
      html += "    <div>";
      html += '      <div class="wf-meta-row">';
      html += '        <span class="wf-badge wf-badge-indigo">' + esc(w.type_name) + "</span>";
      html += '        <span class="wf-code-tag">' + esc(w.workflow_code) + "</span>";
      html += '        <span class="wf-badge wf-badge-cyan">v' + esc(w.version_no) + "</span>";
      if (isWinner) {
        html += '        <span class="wf-badge wf-badge-emerald"><span class="fa fa-star"></span> Match Winner</span>';
      }
      html += "      </div>";
      html += '      <button type="button" class="wf-card-name wf-js-edit" data-id="' + w.workflow_id + '">' + esc(w.workflow_name) + "</button>";
      html += "    </div>";
      html += '    <span class="wf-badge ' + statusBadgeClass(w.effective_status) + '">' + esc(w.effective_status) + "</span>";
      html += "  </div>";

      html += '  <div class="wf-meta-row">';
      html += '    <span class="wf-badge wf-badge-slate"><span class="fa fa-filter"></span> ' + esc(w.scope_summary) + "</span>";
      html += '    <span class="wf-badge wf-badge-slate">Specificity ' + esc(w.scope_specificity) + "/4</span>";
      html += '    <span class="wf-badge wf-badge-slate">Priority ' + esc(w.priority_no) + "</span>";
      if (w.active_rule_count > 0) {
        html += '    <span class="wf-badge wf-badge-emerald"><span class="fa fa-shield"></span> ' + esc(w.active_rule_count) + " Active Policy</span>";
      }
      if (w.document_count > 0) {
        html += '    <span class="wf-badge wf-badge-slate"><span class="fa fa-file-o"></span> ' + esc(w.document_count) + " Docs</span>";
      }
      html += "  </div>";

      html += '  <div class="wf-step-strip">' + renderStepStripHtml(w.steps) + "</div>";

      html += '  <div class="wf-card-foot">';
      html += '    <span><span class="fa fa-calendar"></span> ' + esc(effText) + " (" + esc(w.active_step_count) + " active steps)</span>";
      html += '    <div class="wf-btn-group">';
      html += '      <button type="button" class="wf-btn wf-btn-sm wf-btn-primary wf-js-edit" data-id="' + w.workflow_id + '"><span class="fa fa-pencil"></span> Edit</button>';
      html += '      <button type="button" class="wf-btn wf-btn-sm wf-js-version" data-id="' + w.workflow_id + '"><span class="fa fa-code-fork"></span> New Version</button>';
      html += "      " + toggleHtml;
      html += "    </div>";
      html += "  </div>";

      html += "</article>";
    }
    return html;
  }

  function renderTableHtml(list) {
    var html =
      '<table class="wf-table">' +
      "<thead><tr>" +
      "<th>Workflow</th><th>Document Type</th><th>Scope &amp; Priority</th><th>Steps / Policies</th><th>Effective Window</th><th>Status</th><th style=\"text-align:right;\">Actions</th>" +
      "</tr></thead><tbody>";

    for (var i = 0; i < list.length; i++) {
      var w = list[i];
      var isWinner = state.simWinnerId !== null && w.workflow_id === state.simWinnerId;
      var effText = (w.effective_from_disp || w.effective_from) + " - " + (w.effective_to_disp || "Open");
      var toggleBtn = w.active_yn === "Y"
        ? '<button type="button" class="wf-btn wf-btn-sm wf-btn-danger-soft wf-js-toggle" data-id="' + w.workflow_id + '" data-target="N" title="Deactivate"><span class="fa fa-ban"></span></button>'
        : '<button type="button" class="wf-btn wf-btn-sm wf-btn-emerald-soft wf-js-toggle" data-id="' + w.workflow_id + '" data-target="Y" title="Activate"><span class="fa fa-check"></span></button>';

      html += '<tr class="' + (isWinner ? "sim-winner" : "") + '">';
      html +=
        '<td><button type="button" class="wf-card-name wf-js-edit" style="margin:0;font-size:13.5px;" data-id="' + w.workflow_id + '">' + esc(w.workflow_name) + "</button>" +
        '<div class="wf-tbl-sub"><span class="wf-code-tag">' + esc(w.workflow_code) + "</span> &middot; v" + esc(w.version_no) +
        (w.document_count > 0 ? " &middot; " + esc(w.document_count) + " docs" : "") + "</div></td>";
      html +=
        '<td><div style="font-weight:600;">' + esc(w.type_name) + '</div><div class="wf-tbl-sub">' + esc(w.type_code) + "</div></td>";
      html +=
        '<td><div>' + esc(w.scope_summary) + '</div><div class="wf-tbl-sub">Specificity ' + esc(w.scope_specificity) + "/4 &middot; Priority " + esc(w.priority_no) + "</div></td>";
      html +=
        '<td><span class="wf-badge wf-badge-slate">' + esc(w.active_step_count) + " steps</span> " +
        (w.active_rule_count > 0 ? '<span class="wf-badge wf-badge-emerald">' + esc(w.active_rule_count) + " rules</span>" : "") + "</td>";
      html += '<td style="white-space:nowrap;font-size:12px;color:#475569;">' + esc(effText) + "</td>";
      html += '<td><span class="wf-badge ' + statusBadgeClass(w.effective_status) + '">' + esc(w.effective_status) + "</span></td>";
      html +=
        '<td style="text-align:right;white-space:nowrap;">' +
        '<div class="wf-btn-group">' +
        '<button type="button" class="wf-btn wf-btn-sm wf-btn-primary wf-js-edit" data-id="' + w.workflow_id + '"><span class="fa fa-pencil"></span> Edit</button>' +
        '<button type="button" class="wf-btn wf-btn-sm wf-js-version" data-id="' + w.workflow_id + '" title="Copy as New Version"><span class="fa fa-code-fork"></span></button>' +
        toggleBtn +
        "</div></td>";
      html += "</tr>";
    }

    html += "</tbody></table>";
    return html;
  }

  function renderList() {
    var filtered = getFilteredWorkflows();
    if (dom.resultCount) {
      dom.resultCount.textContent = filtered.length + (filtered.length === 1 ? " workflow" : " workflows");
    }

    if (state.workflows.length === 0) {
      dom.cardsView.style.display = "none";
      dom.tableView.style.display = "none";
      dom.emptyState.style.display = "block";
      dom.emptyState.innerHTML =
        '<span class="fa fa-sitemap" style="font-size:34px;color:#94a3b8;"></span>' +
        "<h3>No workflows configured yet</h3>" +
        "<p>Create your first workflow definition in DF_WORKFLOW to route documents by document type and scope.</p>" +
        '<button type="button" class="wf-btn wf-btn-primary wf-js-create-empty"><span class="fa fa-plus"></span> Create First Workflow</button>';
      return;
    }

    if (filtered.length === 0) {
      dom.cardsView.style.display = "none";
      dom.tableView.style.display = "none";
      dom.emptyState.style.display = "block";
      dom.emptyState.innerHTML =
        '<span class="fa fa-filter" style="font-size:30px;color:#94a3b8;"></span>' +
        "<h3>No matching workflows</h3>" +
        "<p>Try clearing your search text or changing the document type, scope, or status filter.</p>";
      return;
    }

    dom.emptyState.style.display = "none";
    if (state.filters.view === "cards") {
      dom.cardsView.innerHTML = renderCardsHtml(filtered);
      dom.cardsView.style.display = "grid";
      dom.tableView.style.display = "none";
    } else {
      dom.tableView.innerHTML = renderTableHtml(filtered);
      dom.tableView.style.display = "block";
      dom.cardsView.style.display = "none";
    }
  }

  // ---------------------------------------------------------------------------
  // Drawer Form Controller
  // ---------------------------------------------------------------------------
  function updateDrawerScopeMeter() {
    var dims = {
      co:   !!dom.fCompanyId.value,
      unit: !!dom.fUnitId.value,
      loc:  !!dom.fLocationId.value,
      dept: !!dom.fDeptId.value
    };
    var score = (dims.co ? 1 : 0) + (dims.unit ? 1 : 0) + (dims.loc ? 1 : 0) + (dims.dept ? 1 : 0);
    dom.fSpecBadge.textContent = (score === 0 ? "Global " : "Scoped ") + score + " / 4";

    var chips = root.querySelectorAll("#f-wf-spec-chips .wf-spec-chip");
    for (var i = 0; i < chips.length; i++) {
      chips[i].classList.toggle("on", !!dims[chips[i].getAttribute("data-dim")]);
    }

    dom.fCompanyCode.disabled  = !dims.co;
    dom.fUnitCode.disabled     = !dims.unit;
    dom.fLocationCode.disabled = !dims.loc;
    dom.fDeptCode.disabled     = !dims.dept;
  }

  function syncActiveLabel() {
    dom.fActiveLbl.textContent = dom.fActive.checked ? "Active" : "Inactive (Draft)";
  }

  function suggestNextVersionForCode(code) {
    if (state.editingId !== null) return;
    var upper = (code || "").trim().toUpperCase();
    if (!upper) return;
    var maxVer = 0;
    for (var i = 0; i < state.workflows.length; i++) {
      if ((state.workflows[i].workflow_code || "").toUpperCase() === upper) {
        if (Number(state.workflows[i].version_no) > maxVer) {
          maxVer = Number(state.workflows[i].version_no);
        }
      }
    }
    if (maxVer > 0) {
      dom.fVersion.value = String(maxVer + 1);
    }
  }

  function setIdentityLocks(docCount) {
    var locked = docCount > 0;
    dom.fCode.disabled = locked;
    dom.fType.disabled = locked;
    dom.fVersion.disabled = locked;

    if (locked) {
      showAlert(
        dom.lockNotice,
        "info",
        "This workflow has been used by " + docCount +
        " document(s). Code, Document Type, and Version are locked to preserve history — use New Version to branch."
      );
    } else {
      clearAlert(dom.lockNotice);
    }
  }

  function renderDrawerLinkedSummary(wf) {
    if (!wf || !wf.workflow_id) {
      dom.linkedSection.style.display = "none";
      return;
    }

    var steps = wf.steps || [];
    var rules = wf.approval_rules || [];
    dom.linkedSection.style.display = "block";
    dom.linkedCounts.textContent = steps.length + " steps · " + rules.length + " policies · " + (wf.document_count || 0) + " docs";

    var html = "";
    if (steps.length === 0) {
      html += '<div class="wf-linked-item"><span>No fixed workflow steps configured yet (DF_WORKFLOW_STEP).</span><span class="wf-badge wf-badge-amber">Pending Setup</span></div>';
    } else {
      for (var i = 0; i < steps.length; i++) {
        var s = steps[i];
        html +=
          '<div class="wf-linked-item">' +
          '<div><strong>#' + esc(s.step_no) + " " + esc(s.step_name) + "</strong> " +
          '<span style="color:#64748b;">(' + esc(s.actor_label) + " · " + esc(s.action_required) + ")</span></div>" +
          '<span class="wf-badge ' + (s.active_yn === "Y" ? "wf-badge-current" : "wf-badge-inactive") + '">' +
          (s.active_yn === "Y" ? esc(s.step_type) : "INACTIVE") + "</span>" +
          "</div>";
      }
    }

    if (rules.length > 0) {
      for (var r = 0; r < rules.length; r++) {
        var rl = rules[r];
        html +=
          '<div class="wf-linked-item">' +
          '<div><span class="fa fa-shield" style="color:#059669;"></span> <strong>' + esc(rl.rule_name) + "</strong></div>" +
          '<span class="wf-badge ' + (rl.active_yn === "Y" ? "wf-badge-emerald" : "wf-badge-inactive") + '">' +
          (rl.active_yn === "Y" ? "Active Policy" : "Inactive Policy") + "</span>" +
          "</div>";
      }
    }

    if (state.policyPageUrl) {
      html +=
        '<div style="margin-top:4px;text-align:right;">' +
        '<a class="wf-btn wf-btn-sm wf-btn-ghost" href="' + esc(state.policyPageUrl) + '"><span class="fa fa-external-link"></span> Open Approval Policies (Page 106)</a>' +
        "</div>";
    }

    dom.linkedBody.innerHTML = html;
  }

  function showDrawer() {
    dom.backdrop.classList.add("open");
    dom.drawer.classList.add("open");
    dom.drawer.setAttribute("aria-hidden", "false");
  }

  function closeDrawer() {
    dom.backdrop.classList.remove("open");
    dom.drawer.classList.remove("open");
    dom.drawer.setAttribute("aria-hidden", "true");
    clearAlert(dom.drawerAlert);
  }

  function openCreate() {
    state.editingId = null;
    state.editingDocCount = 0;

    clearAlert(dom.drawerAlert);
    clearAlert(dom.lockNotice);
    dom.drawerTitle.textContent = "Create Workflow";
    dom.drawerSub.textContent = "Register a new workflow master record in DF_WORKFLOW.";
    dom.drawerMeta.textContent = "New record (unsaved)";
    dom.btnSave.innerHTML = '<span class="fa fa-save"></span> Create Workflow';

    dom.fCode.value = "";
    dom.fName.value = "";
    dom.fType.value = "";
    dom.fVersion.value = "1";
    dom.fPriority.value = "100";
    dom.fEffFrom.value = state.today;
    dom.fEffTo.value = "";
    dom.fActive.checked = !!cfg.defaultActiveOnCreate;

    dom.fCompanyId.value = "";
    dom.fCompanyCode.value = "";
    dom.fUnitId.value = "";
    dom.fUnitCode.value = "";
    dom.fLocationId.value = "";
    dom.fLocationCode.value = "";
    dom.fDeptId.value = "";
    dom.fDeptCode.value = "";

    setIdentityLocks(0);
    syncActiveLabel();
    updateDrawerScopeMeter();
    renderDrawerLinkedSummary(null);
    showDrawer();
    dom.fCode.focus();
  }

  function populateDrawerForWorkflow(wf) {
    state.editingId = wf.workflow_id;
    state.editingDocCount = Number(wf.document_count || 0);

    clearAlert(dom.drawerAlert);
    dom.drawerTitle.textContent = "Edit Workflow #" + wf.workflow_id;
    dom.drawerSub.textContent = wf.workflow_code + " (v" + wf.version_no + ") — " + wf.type_name;
    dom.drawerMeta.textContent = "Created by " + (wf.created_by || "-") + (wf.created_at ? " on " + wf.created_at : "");
    dom.btnSave.innerHTML = '<span class="fa fa-save"></span> Save Changes';

    dom.fCode.value = wf.workflow_code || "";
    dom.fName.value = wf.workflow_name || "";
    dom.fType.value = wf.type_id !== null && wf.type_id !== undefined ? String(wf.type_id) : "";
    dom.fVersion.value = wf.version_no !== null && wf.version_no !== undefined ? String(wf.version_no) : "1";
    dom.fPriority.value = wf.priority_no !== null && wf.priority_no !== undefined ? String(wf.priority_no) : "100";
    dom.fEffFrom.value = wf.effective_from || state.today;
    dom.fEffTo.value = wf.effective_to || "";
    dom.fActive.checked = wf.active_yn === "Y";

    dom.fCompanyId.value = wf.company_id !== null && wf.company_id !== undefined ? String(wf.company_id) : "";
    dom.fCompanyCode.value = wf.company_code || "";
    dom.fUnitId.value = wf.unit_id !== null && wf.unit_id !== undefined ? String(wf.unit_id) : "";
    dom.fUnitCode.value = wf.unit_code || "";
    dom.fLocationId.value = wf.location_id !== null && wf.location_id !== undefined ? String(wf.location_id) : "";
    dom.fLocationCode.value = wf.location_code || "";
    dom.fDeptId.value = wf.department_id !== null && wf.department_id !== undefined ? String(wf.department_id) : "";
    dom.fDeptCode.value = wf.department_code || "";

    setIdentityLocks(state.editingDocCount);
    syncActiveLabel();
    updateDrawerScopeMeter();
    renderDrawerLinkedSummary(wf);
    showDrawer();
  }

  function openEdit(workflowId) {
    clearAlert(dom.pageAlert);
    api.get(
      workflowId,
      function (res) {
        if (res.workflow) {
          populateDrawerForWorkflow(res.workflow);
        }
      },
      function (errMsg) {
        showAlert(dom.pageAlert, "err", "Unable to load workflow #" + workflowId + ": " + errMsg);
      }
    );
  }

  function validateForm() {
    var code = dom.fCode.value.trim().toUpperCase();
    var name = dom.fName.value.trim();
    var typeId = dom.fType.value;
    var ver = numOrNull(dom.fVersion.value);
    var prio = numOrNull(dom.fPriority.value);
    var effFrom = dom.fEffFrom.value;
    var effTo = dom.fEffTo.value;

    if (!code) return { field: dom.fCode, msg: "Workflow Code is required." };
    if (!/^[A-Z0-9][A-Z0-9_-]{1,39}$/.test(code)) {
      return { field: dom.fCode, msg: "Workflow Code must be 2-40 characters (A-Z, 0-9, underscore, or hyphen)." };
    }
    if (!typeId) return { field: dom.fType, msg: "Please select a Document Type." };
    if (!name) return { field: dom.fName, msg: "Workflow Name is required." };
    if (!ver || ver < 1 || Math.floor(ver) !== ver) {
      return { field: dom.fVersion, msg: "Version No must be a positive whole number." };
    }
    if (!prio || prio < 1) {
      return { field: dom.fPriority, msg: "Priority No must be at least 1." };
    }
    if (!effFrom) return { field: dom.fEffFrom, msg: "Effective From date is required." };
    if (effTo && effTo < effFrom) {
      return { field: dom.fEffTo, msg: "Effective To cannot be earlier than Effective From." };
    }
    return null;
  }

  function handleSave() {
    if (state.isSaving) return;
    clearAlert(dom.drawerAlert);

    var issue = validateForm();
    if (issue) {
      showAlert(dom.drawerAlert, "err", issue.msg);
      if (issue.field && !issue.field.disabled) issue.field.focus();
      return;
    }

    var payload = {
      workflow_id:     state.editingId,
      workflow_code:   dom.fCode.value.trim().toUpperCase(),
      workflow_name:   dom.fName.value.trim(),
      type_id:         numOrNull(dom.fType.value),
      company_id:      numOrNull(dom.fCompanyId.value),
      company_code:    dom.fCompanyId.value ? strOrNull(dom.fCompanyCode.value) : null,
      unit_id:         numOrNull(dom.fUnitId.value),
      unit_code:       dom.fUnitId.value ? strOrNull(dom.fUnitCode.value) : null,
      location_id:     numOrNull(dom.fLocationId.value),
      location_code:   dom.fLocationId.value ? strOrNull(dom.fLocationCode.value) : null,
      department_id:   numOrNull(dom.fDeptId.value),
      department_code: dom.fDeptId.value ? strOrNull(dom.fDeptCode.value) : null,
      version_no:      numOrNull(dom.fVersion.value),
      priority_no:     numOrNull(dom.fPriority.value),
      effective_from:  dom.fEffFrom.value,
      effective_to:    dom.fEffTo.value || null,
      active_yn:       dom.fActive.checked ? "Y" : "N"
    };

    state.isSaving = true;
    dom.btnSave.disabled = true;
    dom.btnSave.innerHTML = '<span class="fa fa-refresh fa-spin"></span> Saving...';

    api.save(
      payload,
      function (res) {
        state.isSaving = false;
        dom.btnSave.disabled = false;
        applyListResponse(res);
        closeDrawer();
        showAlert(dom.pageAlert, "ok", res.message || "Workflow saved successfully.");
      },
      function (errMsg) {
        state.isSaving = false;
        dom.btnSave.disabled = false;
        dom.btnSave.innerHTML = state.editingId
          ? '<span class="fa fa-save"></span> Save Changes'
          : '<span class="fa fa-save"></span> Create Workflow';
        showAlert(dom.drawerAlert, "err", errMsg);
      }
    );
  }

  function applyListResponse(res) {
    if (res.kpis) state.kpis = res.kpis;
    if (Array.isArray(res.workflows)) state.workflows = res.workflows;
    renderKpis();
    if (dom.simPanel && dom.simPanel.classList.contains("open")) {
      runMatchSimulator();
    } else {
      renderList();
    }
  }

  function refresh() {
    clearAlert(dom.pageAlert);
    dom.btnRefresh.disabled = true;
    api.list(
      function (res) {
        dom.btnRefresh.disabled = false;
        applyListResponse(res);
      },
      function (errMsg) {
        dom.btnRefresh.disabled = false;
        showAlert(dom.pageAlert, "err", "Refresh failed: " + errMsg);
      }
    );
  }

  // ---------------------------------------------------------------------------
  // Event Binding
  // ---------------------------------------------------------------------------
  function bindScopeSync(selectEl, codeInputEl, lovList) {
    selectEl.addEventListener("change", function () {
      if (!selectEl.value) {
        codeInputEl.value = "";
      } else if (!codeInputEl.value.trim()) {
        codeInputEl.value = findLovCode(lovList, selectEl.value);
      }
      updateDrawerScopeMeter();
    });
  }

  function bindEvents() {
    // Top Header Actions
    dom.btnCreate.addEventListener("click", openCreate);
    dom.btnRefresh.addEventListener("click", refresh);
    dom.btnToggleSim.addEventListener("click", function () {
      var willOpen = !dom.simPanel.classList.contains("open");
      dom.simPanel.classList.toggle("open", willOpen);
      if (willOpen) {
        runMatchSimulator();
      } else {
        state.simWinnerId = null;
        renderList();
      }
    });

    // Match Simulator Controls
    dom.simClear.addEventListener("click", function () {
      dom.simType.value = "";
      dom.simCompany.value = "";
      dom.simUnit.value = "";
      dom.simLocation.value = "";
      dom.simDept.value = "";
      dom.simDate.value = state.today;
      runMatchSimulator();
    });
    [dom.simType, dom.simCompany, dom.simUnit, dom.simLocation, dom.simDept, dom.simDate].forEach(function (el) {
      el.addEventListener("change", runMatchSimulator);
    });

    // Filter Toolbar Controls
    dom.filterQ.addEventListener("input", function () {
      state.filters.q = dom.filterQ.value;
      renderList();
    });
    dom.filterType.addEventListener("change", function () {
      state.filters.typeId = dom.filterType.value;
      renderList();
    });
    dom.filterScope.addEventListener("change", function () {
      state.filters.scope = dom.filterScope.value;
      renderList();
    });

    root.querySelector("#wf-status-pills").addEventListener("click", function (ev) {
      var btn = ev.target.closest(".wf-pill-btn");
      if (!btn) return;
      var pills = root.querySelectorAll("#wf-status-pills .wf-pill-btn");
      for (var i = 0; i < pills.length; i++) pills[i].classList.remove("active");
      btn.classList.add("active");
      state.filters.status = btn.getAttribute("data-status");
      renderList();
    });

    root.querySelector("#wf-view-pills").addEventListener("click", function (ev) {
      var btn = ev.target.closest(".wf-pill-btn");
      if (!btn) return;
      var pills = root.querySelectorAll("#wf-view-pills .wf-pill-btn");
      for (var i = 0; i < pills.length; i++) pills[i].classList.remove("active");
      btn.classList.add("active");
      state.filters.view = btn.getAttribute("data-view");
      renderList();
    });

    // Drawer Controls
    dom.drawerClose.addEventListener("click", closeDrawer);
    dom.btnCancel.addEventListener("click", closeDrawer);
    dom.backdrop.addEventListener("click", closeDrawer);
    dom.btnSave.addEventListener("click", handleSave);
    dom.fActive.addEventListener("change", syncActiveLabel);

    dom.fCode.addEventListener("blur", function () {
      dom.fCode.value = dom.fCode.value.trim().toUpperCase().replace(/\s+/g, "_");
      suggestNextVersionForCode(dom.fCode.value);
    });

    dom.btnClearScope.addEventListener("click", function () {
      dom.fCompanyId.value = "";
      dom.fCompanyCode.value = "";
      dom.fUnitId.value = "";
      dom.fUnitCode.value = "";
      dom.fLocationId.value = "";
      dom.fLocationCode.value = "";
      dom.fDeptId.value = "";
      dom.fDeptCode.value = "";
      updateDrawerScopeMeter();
    });

    bindScopeSync(dom.fCompanyId, dom.fCompanyCode, state.lovs.companies);
    bindScopeSync(dom.fUnitId, dom.fUnitCode, state.lovs.units);
    bindScopeSync(dom.fLocationId, dom.fLocationCode, state.lovs.locations);
    bindScopeSync(dom.fDeptId, dom.fDeptCode, state.lovs.departments);

    document.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape" && dom.drawer.classList.contains("open")) {
        closeDrawer();
      }
    });

    // Delegated Card & Table Row Actions
    root.addEventListener("click", function (ev) {
      if (ev.target.closest(".wf-js-create-empty")) {
        openCreate();
        return;
      }

      var editBtn = ev.target.closest(".wf-js-edit");
      if (editBtn) {
        openEdit(Number(editBtn.getAttribute("data-id")));
        return;
      }

      var toggleBtn = ev.target.closest(".wf-js-toggle");
      if (toggleBtn) {
        var wfId = Number(toggleBtn.getAttribute("data-id"));
        var target = toggleBtn.getAttribute("data-target");
        var wf = state.workflows.filter(function (x) { return x.workflow_id === wfId; })[0];
        var label = wf ? wf.workflow_name + " (" + wf.workflow_code + " v" + wf.version_no + ")" : "#" + wfId;
        var verb = target === "Y" ? "Activate" : "Deactivate";

        apex.message.confirm(verb + ' workflow "' + label + '"?', function (ok) {
          if (!ok) return;
          toggleBtn.disabled = true;
          clearAlert(dom.pageAlert);
          api.toggleActive(
            wfId,
            target,
            function (res) {
              applyListResponse(res);
              showAlert(dom.pageAlert, "ok", res.message || "Workflow status updated.");
            },
            function (errMsg) {
              toggleBtn.disabled = false;
              showAlert(dom.pageAlert, "err", errMsg);
            }
          );
        });
        return;
      }

      var verBtn = ev.target.closest(".wf-js-version");
      if (verBtn) {
        var srcId = Number(verBtn.getAttribute("data-id"));
        var srcWf = state.workflows.filter(function (x) { return x.workflow_id === srcId; })[0];
        var srcName = srcWf ? srcWf.workflow_code + " v" + srcWf.version_no : "#" + srcId;

        apex.message.confirm(
          'Create a new inactive draft version from "' + srcName + '" (copying its steps and conditions)?',
          function (ok) {
            if (!ok) return;
            verBtn.disabled = true;
            clearAlert(dom.pageAlert);
            api.createNewVersion(
              srcId,
              "Y",
              function (res) {
                applyListResponse(res);
                showAlert(dom.pageAlert, "ok", res.message || "New draft workflow version created.");
                if (res.workflow_id) {
                  openEdit(res.workflow_id);
                }
              },
              function (errMsg) {
                verBtn.disabled = false;
                showAlert(dom.pageAlert, "err", errMsg);
              }
            );
          }
        );
      }
    });
  }

  // ---------------------------------------------------------------------------
  // DOM Cache and Initialization Entry Point
  // ---------------------------------------------------------------------------
  function cacheDom() {
    dom = {
      pageAlert:     document.getElementById("wf-page-alert"),
      btnToggleSim:  document.getElementById("wf-btn-toggle-sim"),
      btnRefresh:    document.getElementById("wf-btn-refresh"),
      btnCreate:     document.getElementById("wf-btn-create"),

      kpiTotal:      document.getElementById("wf-kpi-total"),
      kpiCurrent:    document.getElementById("wf-kpi-current"),
      kpiInactive:   document.getElementById("wf-kpi-inactive"),
      kpiTypes:      document.getElementById("wf-kpi-types"),

      simPanel:      document.getElementById("wf-sim-panel"),
      simClear:      document.getElementById("wf-sim-clear"),
      simType:       document.getElementById("sim-type-id"),
      simCompany:    document.getElementById("sim-company-id"),
      simUnit:       document.getElementById("sim-unit-id"),
      simLocation:   document.getElementById("sim-location-id"),
      simDept:       document.getElementById("sim-department-id"),
      simDate:       document.getElementById("sim-date"),
      simResult:     document.getElementById("wf-sim-result"),

      filterQ:       document.getElementById("wf-filter-q"),
      filterType:    document.getElementById("wf-filter-type"),
      filterScope:   document.getElementById("wf-filter-scope"),
      resultCount:   document.getElementById("wf-result-count"),
      cardsView:     document.getElementById("wf-cards-view"),
      tableView:     document.getElementById("wf-table-view"),
      emptyState:    document.getElementById("wf-empty-state"),

      backdrop:      document.getElementById("wf-backdrop"),
      drawer:        document.getElementById("wf-drawer"),
      drawerTitle:   document.getElementById("wf-drawer-title"),
      drawerSub:     document.getElementById("wf-drawer-sub"),
      drawerClose:   document.getElementById("wf-drawer-close"),
      drawerAlert:   document.getElementById("wf-drawer-alert"),
      lockNotice:    document.getElementById("wf-lock-notice"),
      drawerMeta:    document.getElementById("wf-drawer-meta"),

      fActive:       document.getElementById("f-wf-active"),
      fActiveLbl:    document.getElementById("f-wf-active-lbl"),
      fCode:         document.getElementById("f-wf-code"),
      fType:         document.getElementById("f-wf-type"),
      fName:         document.getElementById("f-wf-name"),
      fVersion:      document.getElementById("f-wf-version"),
      fPriority:     document.getElementById("f-wf-priority"),
      fSpecBadge:    document.getElementById("f-wf-spec-badge"),
      fEffFrom:      document.getElementById("f-wf-eff-from"),
      fEffTo:        document.getElementById("f-wf-eff-to"),

      btnClearScope: document.getElementById("f-wf-clear-scope"),
      fCompanyId:    document.getElementById("f-wf-company-id"),
      fCompanyCode:  document.getElementById("f-wf-company-code"),
      fUnitId:       document.getElementById("f-wf-unit-id"),
      fUnitCode:     document.getElementById("f-wf-unit-code"),
      fLocationId:   document.getElementById("f-wf-location-id"),
      fLocationCode: document.getElementById("f-wf-location-code"),
      fDeptId:       document.getElementById("f-wf-dept-id"),
      fDeptCode:     document.getElementById("f-wf-dept-code"),

      linkedSection: document.getElementById("wf-linked-section"),
      linkedCounts:  document.getElementById("wf-linked-counts"),
      linkedBody:    document.getElementById("wf-linked-body"),

      btnCancel:     document.getElementById("wf-btn-cancel"),
      btnSave:       document.getElementById("wf-btn-save")
    };
  }

  function populateAllDropdowns() {
    var docLabel = function (d) { return d.name + " (" + d.code + ")"; };
    var idVal    = function (x) { return x.id; };
    var lblVal   = function (x) { return x.label; };

    populateSelect(dom.filterType, state.lovs.doc_types, "All Document Types", "", docLabel, idVal);
    populateSelect(dom.fType, state.lovs.doc_types, "Select Document Type...", "", docLabel, idVal);
    populateSelect(dom.simType, state.lovs.doc_types, "Select Document Type...", "", docLabel, idVal);

    populateSelect(dom.fCompanyId, state.lovs.companies, "All Companies (Global)", "", lblVal, idVal);
    populateSelect(dom.fUnitId, state.lovs.units, "All Units / Branches (Global)", "", lblVal, idVal);
    populateSelect(dom.fLocationId, state.lovs.locations, "All Locations (Global)", "", lblVal, idVal);
    populateSelect(dom.fDeptId, state.lovs.departments, "All Departments (Global)", "", lblVal, idVal);

    populateSelect(dom.simCompany, state.lovs.companies, "Any / None", "", lblVal, idVal);
    populateSelect(dom.simUnit, state.lovs.units, "Any / None", "", lblVal, idVal);
    populateSelect(dom.simLocation, state.lovs.locations, "Any / None", "", lblVal, idVal);
    populateSelect(dom.simDept, state.lovs.departments, "Any / None", "", lblVal, idVal);
    dom.simDate.value = state.today;
  }

  function init(options) {
    if (initialized) return;

    cfg = Object.assign({}, DEFAULTS, options || {});
    cfg.callbacks = Object.assign({}, DEFAULTS.callbacks, (options && options.callbacks) || {});

    root = document.getElementById(cfg.rootId);
    if (!root || root.getAttribute("data-page") !== "109") return;

    var initNode = document.getElementById(cfg.initDataId);
    if (!initNode) return;
    initialized = true;

    var bootstrap = JSON.parse(initNode.textContent);
    state.today         = bootstrap.today || new Date().toISOString().slice(0, 10);
    state.policyPageUrl = bootstrap.policy_page_url || "";
    state.kpis          = bootstrap.kpis || state.kpis;
    state.workflows     = bootstrap.workflows || [];
    state.lovs = {
      doc_types:   bootstrap.doc_types || [],
      companies:   bootstrap.companies || [],
      units:       bootstrap.units || [],
      locations:   bootstrap.locations || [],
      departments: bootstrap.departments || []
    };
    state.filters.view = cfg.defaultView === "table" ? "table" : "cards";

    cacheDom();
    populateAllDropdowns();
    bindEvents();

    // Sync view pill state with configured defaultView
    var viewPills = root.querySelectorAll("#wf-view-pills .wf-pill-btn");
    for (var i = 0; i < viewPills.length; i++) {
      viewPills[i].classList.toggle("active", viewPills[i].getAttribute("data-view") === state.filters.view);
    }

    renderKpis();
    renderList();
  }

  return {
    init: init,
    openCreate: openCreate,
    openEdit: openEdit,
    refresh: refresh
  };
})();
