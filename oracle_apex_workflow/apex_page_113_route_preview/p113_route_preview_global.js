/* ============================================================================
   Page 113 - Route Preview and Live Simulator (Global JS Module)
   Upload to: Shared Components -> Static Application Files (#APP_FILES#p113_route_preview_global.js)
   Or paste into: Page 113 -> JavaScript -> Function and Global Variable Declaration
   ============================================================================ */

var DFRoutePreviewPage = (function () {
  "use strict";

  function esc(v) {
    if (v === null || v === undefined) return "";
    return String(v)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function init(cfg) {
    var root = document.getElementById("df-rp-root");
    if (!root) return;

    var DATA = JSON.parse(document.getElementById("df-rp-init-data").textContent || "{}");
    var cbs = (cfg && cfg.callbacks) || {
      simulate: "SIMULATE_ROUTE",
      searchEmp: "SEARCH_EMPLOYEES"
    };

    var state = {
      mode: "SCENARIO",
      creatorId: (DATA.default_creator && DATA.default_creator.id) || "",
      lastResult: null
    };

    var el = {
      tabScen: document.getElementById("rp-tab-scenario"),
      tabDraft: document.getElementById("rp-tab-draft"),
      panelScen: document.getElementById("rp-panel-scenario"),
      panelDraft: document.getElementById("rp-panel-draft"),
      typeId: document.getElementById("rp-type-id"),
      creatorSearch: document.getElementById("rp-creator-search"),
      creatorDd: document.getElementById("rp-creator-dd"),
      companyId: document.getElementById("rp-company-id"),
      locationId: document.getElementById("rp-location-id"),
      unitId: document.getElementById("rp-unit-id"),
      deptId: document.getElementById("rp-dept-id"),
      purchaseFields: document.getElementById("rp-purchase-fields"),
      itemId: document.getElementById("rp-item-id"),
      amount: document.getElementById("rp-amount"),
      draftId: document.getElementById("rp-draft-id"),
      btnRun: document.getElementById("rp-btn-run"),
      showSkipped: document.getElementById("rp-show-skipped"),
      resultBody: document.getElementById("rp-result-body")
    };

    if (DATA.page109_url) document.getElementById("rp-link-p109").href = DATA.page109_url;
    if (DATA.page111_url) document.getElementById("rp-link-p111").href = DATA.page111_url;
    if (DATA.page106_url) document.getElementById("rp-link-p106").href = DATA.page106_url;

    function fillSelect(sel, list, emptyLabel, selectedVal, labelFn, valFn) {
      var h = emptyLabel !== null ? "<option value=\"\">" + esc(emptyLabel) + "</option>" : "";
      (list || []).forEach(function (item) {
        var v = valFn ? valFn(item) : item.id;
        var l = labelFn ? labelFn(item) : item.label;
        var codeAttr = item.code ? " data-code=\"" + esc(item.code) + "\"" : "";
        h += "<option value=\"" + esc(v) + "\"" + codeAttr + (String(v) === String(selectedVal) ? " selected" : "") + ">" + esc(l) + "</option>";
      });
      sel.innerHTML = h;
    }

    function getSelectedDocType() {
      var id = el.typeId.value;
      for (var i = 0; i < (DATA.doc_types || []).length; i++) {
        if (String(DATA.doc_types[i].id) === String(id)) return DATA.doc_types[i];
      }
      return null;
    }

    function syncPurchaseVisibility() {
      var dt = getSelectedDocType();
      el.purchaseFields.style.display = (dt && dt.is_purchase_yn === "Y") ? "flex" : "none";
    }

    function setMode(mode) {
      state.mode = mode;
      el.tabScen.classList.toggle("active", mode === "SCENARIO");
      el.tabDraft.classList.toggle("active", mode === "DRAFT");
      el.panelScen.style.display = mode === "SCENARIO" ? "flex" : "none";
      el.panelDraft.style.display = mode === "DRAFT" ? "flex" : "none";
    }

    function renderResult(res) {
      state.lastResult = res;
      if (!res || !res.ok) {
        el.resultBody.innerHTML = "<div class=\"rp-status-banner rp-status-err\"><span><span class=\"fa fa-times-circle\"></span> " +
          esc((res && res.error_msg) || "Simulation failed.") + "</span></div>";
        return;
      }

      var h = "";
      if (res.ready_to_submit) {
        h += "<div class=\"rp-status-banner rp-status-ok\">" +
          "<span><span class=\"fa fa-check-circle\"></span> Ready to submit: " + esc(res.included_count) + " active approval step(s) resolved with zero configuration errors.</span>" +
          "<span class=\"rp-badge rp-badge-emerald\">VALID ROUTE</span>" +
          "</div>";
      } else {
        var msg = res.workflow_error
          ? "No active workflow matched: " + res.workflow_error
          : res.error_count > 0
            ? res.error_count + " step(s) failed actor resolution. Fix missing Role Assignments (Page 105/107) or Item Experts (Page 103)."
            : "Workflow resolved to an empty route (0 active steps).";
        h += "<div class=\"rp-status-banner rp-status-err\">" +
          "<span><span class=\"fa fa-exclamation-triangle\"></span> " + esc(msg) + "</span>" +
          "<span class=\"rp-badge rp-badge-rose\">CONFIG ISSUE</span>" +
          "</div>";
      }

      // Summary 3-box strip
      h += "<div class=\"rp-summary-grid\">";
      h += "<div class=\"rp-stat-box\">" +
        "<div class=\"rp-stat-label\">Matched Workflow</div>" +
        "<div class=\"rp-stat-val\">" + (res.matched_workflow ? esc(res.matched_workflow.workflow_name) : "None") + "</div>" +
        "<div class=\"rp-stat-sub\">" + (res.matched_workflow
          ? esc(res.matched_workflow.workflow_code) + " v" + esc(res.matched_workflow.version_no) + " &middot; Scope " + esc(res.matched_workflow.scope_specificity) + "/4 (" + esc(res.matched_workflow.scope_summary) + ")"
          : "Check Page 109") + "</div>" +
        "</div>";

      h += "<div class=\"rp-stat-box\">" +
        "<div class=\"rp-stat-label\">Matched Approval Policy</div>" +
        "<div class=\"rp-stat-val\">" + (res.matched_rule ? esc(res.matched_rule.rule_name) : (res.is_purchase_yn === "Y" ? "None" : "N/A (Non-Purchase)")) + "</div>" +
        "<div class=\"rp-stat-sub\">" + (res.matched_rule
          ? esc(res.matched_rule.scope_summary) + " &middot; " + esc(res.matched_rule.active_step_count) + " tiers"
          : (res.is_purchase_yn === "Y" ? "Configure on Page 106/108" : "Fixed workflow steps only")) + "</div>" +
        "</div>";

      h += "<div class=\"rp-stat-box\">" +
        "<div class=\"rp-stat-label\">Preview Document No.</div>" +
        "<div class=\"rp-stat-val\">" + esc(res.preview_doc_no || "-") + "</div>" +
        "<div class=\"rp-stat-sub\">Applicant: " + esc(res.creator_emp_code || res.creator_emp_id || "-") +
        (res.is_purchase_yn === "Y" ? " &middot; Approx. " + Number(res.total_amount || 0).toLocaleString() + " BDT" : "") + "</div>" +
        "</div>";
      h += "</div>";

      // Visual Timeline
      var steps = res.steps || [];
      var showSkip = el.showSkipped.checked;
      var visible = steps.filter(function (s) { return showSkip || s.eval_status !== "SKIPPED"; });

      if (visible.length === 0) {
        h += "<div class=\"rp-empty\">No route steps to display.</div>";
      } else {
        h += "<div class=\"rp-timeline\">";
        visible.forEach(function (s) {
          var cls = "rp-node" +
            (s.eval_status === "ERROR" ? " is-error" :
             s.eval_status === "SKIPPED" ? " is-skipped" :
             s.is_final_yn === "Y" ? " is-final" : "");

          var statusBadge = s.eval_status === "ERROR"
            ? "<span class=\"rp-badge rp-badge-rose\">CONFIG ERROR</span>"
            : s.eval_status === "SKIPPED"
              ? "<span class=\"rp-badge rp-badge-slate\">SKIPPED</span>"
              : s.is_final_yn === "Y"
                ? "<span class=\"rp-badge rp-badge-emerald\">FINAL APPROVER</span>"
                : "<span class=\"rp-badge rp-badge-cyan\">INCLUDED</span>";

          var srcBadge = s.source_type === "APPROVAL_RULE"
            ? "<span class=\"rp-badge rp-badge-indigo\">Amount Ladder</span>"
            : "<span class=\"rp-badge rp-badge-slate\">Fixed Step</span>";

          h += "<div class=\"" + cls + "\">" +
            "<div class=\"rp-node-top\">" +
            "  <div class=\"rp-node-title\">" +
            "    <span class=\"rp-badge rp-badge-slate\">Step " + esc(s.step_no) + "</span>" +
            "    <span>" + esc(s.step_name) + "</span>" +
            "  </div>" +
            "  <div style=\"display:flex;gap:6px;flex-wrap:wrap;\">" + srcBadge + statusBadge + "</div>" +
            "</div>" +
            "<div class=\"rp-node-actor\">" +
            (s.resolved_emp_id
              ? "<strong>" + esc(s.resolved_emp_name || s.resolved_emp_code || s.resolved_emp_id) + "</strong> <span style=\"color:#64748b;\">(" + esc(s.resolved_emp_code || s.resolved_emp_id) + ")</span>" +
                (s.resolved_role ? " &middot; <span class=\"rp-badge rp-badge-slate\">" + esc(s.resolved_role) + "</span>" : "") +
                (s.delegated_from ? " <span class=\"rp-badge rp-badge-amber\">Delegated from " + esc(s.delegated_name || s.delegated_from_code || s.delegated_from) + "</span>" : "")
              : "<span style=\"color:#64748b;\">Configured Actor: " + esc(s.actor_label) + "</span>") +
            "</div>" +
            "<div class=\"rp-node-meta\">" +
            "  <span class=\"rp-badge rp-badge-slate\">Action: " + esc(s.action_required) + "</span>" +
            (s.condition_summary ? "<span class=\"rp-badge rp-badge-amber\">" + esc(s.condition_summary) + "</span>" : "") +
            "</div>" +
            "<div class=\"rp-node-reason\">" + esc(s.eval_reason) + "</div>";

          if (s.eval_status === "ERROR") {
            var fixLink = s.actor_type === "ITEM_EXPERT" && DATA.page103_url
              ? "<a href=\"" + esc(DATA.page103_url) + "\" class=\"rp-btn rp-btn-sm\" style=\"margin-top:8px;\">Fix on Page 103 (Item Experts)</a>"
              : DATA.page105_url
                ? "<a href=\"" + esc(DATA.page105_url) + "\" class=\"rp-btn rp-btn-sm\" style=\"margin-top:8px;\">Fix on Page 105 (Role Assignments)</a>"
                : "";
            h += fixLink;
          }

          h += "</div>";
        });
        h += "</div>";
      }

      el.resultBody.innerHTML = h;
    }

    function runSimulation() {
      var payloadObj;
      if (state.mode === "DRAFT") {
        payloadObj = { mode: "DRAFT", document_id: el.draftId.value || null };
      } else {
        var selCompOpt = el.companyId.options[el.companyId.selectedIndex];
        var selLocOpt  = el.locationId.options[el.locationId.selectedIndex];
        payloadObj = {
          mode: "SCENARIO",
          type_id: el.typeId.value || null,
          creator_emp_id: state.creatorId || el.creatorSearch.value.trim(),
          company_id: el.companyId.value || null,
          company_code: selCompOpt ? (selCompOpt.getAttribute("data-code") || null) : null,
          location_id: el.locationId.value || null,
          location_code: selLocOpt ? (selLocOpt.getAttribute("data-code") || null) : null,
          unit_id: el.unitId.value || null,
          department_id: el.deptId.value || null,
          item_id: el.itemId.value || null,
          total_amount: el.amount.value || 0
        };
      }

      el.btnRun.disabled = true;
      el.btnRun.innerHTML = "<span class=\"fa fa-spinner fa-spin\"></span> Simulating...";
      apex.server.process(cbs.simulate, {
        f01: apex.server.chunk(JSON.stringify(payloadObj))
      }, {
        dataType: "json",
        success: function (res) {
          el.btnRun.disabled = false;
          el.btnRun.innerHTML = "<span class=\"fa fa-play\"></span> Simulate Approval Route";
          renderResult(res);
        },
        error: function (jqXHR, textStatus) {
          el.btnRun.disabled = false;
          el.btnRun.innerHTML = "<span class=\"fa fa-play\"></span> Simulate Approval Route";
          renderResult({ ok: false, error_msg: "Simulation request failed: " + textStatus });
        }
      });
    }

    var empTimer = null;
    function searchCreator(term) {
      clearTimeout(empTimer);
      empTimer = setTimeout(function () {
        apex.server.process(cbs.searchEmp, { x01: term || "" }, {
          dataType: "json",
          success: function (res) {
            if (!res || !res.ok || !res.items || res.items.length === 0) {
              el.creatorDd.innerHTML = "<div class=\"rp-emp-opt\">No active employee found</div>";
              el.creatorDd.classList.add("open");
              return;
            }
            var h = "";
            res.items.forEach(function (it) {
              h += "<div class=\"rp-emp-opt\" data-id=\"" + esc(it.id) + "\" data-code=\"" + esc(it.code) + "\" data-label=\"" + esc(it.label) + "\"" +
                " data-com=\"" + esc(it.company_id || "") + "\" data-loc=\"" + esc(it.location_id || "") + "\"" +
                " data-unit=\"" + esc(it.unit_id || "") + "\" data-dept=\"" + esc(it.department_id || "") + "\">" +
                "<strong>" + esc(it.name) + "</strong> <span style=\"color:#64748b;\">(" + esc(it.code) + ")</span>" +
                "</div>";
            });
            el.creatorDd.innerHTML = h;
            el.creatorDd.classList.add("open");
          }
        });
      }, 200);
    }

    // Populate dropdowns
    fillSelect(el.typeId, DATA.doc_types, null,
      DATA.doc_types && DATA.doc_types.length ? DATA.doc_types[0].id : null,
      function (d) { return d.name + " (" + d.code + ")"; }, function (d) { return d.id; });
    fillSelect(el.companyId, DATA.companies, "Creator Default", DATA.default_creator ? DATA.default_creator.company_id : null);
    fillSelect(el.locationId, DATA.locations, "Creator Default", DATA.default_creator ? DATA.default_creator.location_id : null);
    fillSelect(el.unitId, DATA.units, "Creator Default", DATA.default_creator ? DATA.default_creator.unit_id : null);
    fillSelect(el.deptId, DATA.departments, "Creator Default", DATA.default_creator ? DATA.default_creator.department_id : null);
    fillSelect(el.itemId, DATA.items, "Select Primary Item...", DATA.items && DATA.items.length ? DATA.items[0].id : null);
    fillSelect(el.draftId, DATA.drafts, "Select Saved Draft...", null, function (d) { return d.label; }, function (d) { return d.document_id; });

    if (DATA.default_creator && DATA.default_creator.label) {
      el.creatorSearch.value = DATA.default_creator.label;
    }

    syncPurchaseVisibility();

    // Event Listeners
    el.tabScen.addEventListener("click", function () { setMode("SCENARIO"); });
    el.tabDraft.addEventListener("click", function () { setMode("DRAFT"); });
    el.typeId.addEventListener("change", syncPurchaseVisibility);
    el.btnRun.addEventListener("click", runSimulation);
    el.showSkipped.addEventListener("change", function () {
      if (state.lastResult) renderResult(state.lastResult);
    });

    document.getElementById("rp-amount-presets").addEventListener("click", function (ev) {
      var btn = ev.target.closest(".rp-preset-btn");
      if (!btn) return;
      var all = root.querySelectorAll(".rp-preset-btn");
      for (var i = 0; i < all.length; i++) all[i].classList.remove("active");
      btn.classList.add("active");
      el.amount.value = btn.getAttribute("data-amt");
      runSimulation();
    });

    el.creatorSearch.addEventListener("input", function () {
      state.creatorId = "";
      searchCreator(el.creatorSearch.value);
    });
    el.creatorSearch.addEventListener("focus", function () {
      searchCreator(el.creatorSearch.value);
    });
    el.creatorDd.addEventListener("click", function (ev) {
      var opt = ev.target.closest(".rp-emp-opt");
      if (!opt || (!opt.getAttribute("data-id") && !opt.getAttribute("data-code"))) return;
      state.creatorId = opt.getAttribute("data-id") || opt.getAttribute("data-code");
      el.creatorSearch.value = opt.getAttribute("data-label");
      if (opt.getAttribute("data-com"))  el.companyId.value  = opt.getAttribute("data-com");
      if (opt.getAttribute("data-loc"))  el.locationId.value = opt.getAttribute("data-loc");
      if (opt.getAttribute("data-unit")) el.unitId.value     = opt.getAttribute("data-unit");
      if (opt.getAttribute("data-dept")) el.deptId.value     = opt.getAttribute("data-dept");
      el.creatorDd.classList.remove("open");
    });

    document.addEventListener("click", function (ev) {
      if (!ev.target.closest(".rp-emp-wrap")) {
        el.creatorDd.classList.remove("open");
      }
    });
  }

  return { init: init };
})();
