/* ============================================================================
   Page 111 - Workflow Steps and Conditions Studio (Global JS Module)
   Upload to: Shared Components -> Static Application Files (#APP_FILES#p111_workflow_steps_global.js)
   Or paste into: Page 111 -> JavaScript -> Function and Global Variable Declaration
   ============================================================================ */

var DFWorkflowStepsPage = (function () {
  "use strict";

  var COND_FIELDS = [
    { v: "COMPANY_ID",      l: "Company ID (Numeric)" },
    { v: "LOCATION_ID",     l: "Location ID (Numeric)" },
    { v: "UNIT_ID",         l: "Unit / Branch ID (Numeric)" },
    { v: "DEPARTMENT_ID",   l: "Department ID (Numeric)" },
    { v: "TOTAL_AMOUNT",    l: "Approx. Amount (Numeric)" },
    { v: "ITEM_ID",         l: "Primary Item ID (Numeric)" },
    { v: "TYPE_ID",         l: "Document Type ID (Numeric)" },
    { v: "COMPANY_CODE",    l: "Company Code (Text)" },
    { v: "LOCATION_CODE",   l: "Location Code (Text)" },
    { v: "UNIT_CODE",       l: "Unit Code (Text)" },
    { v: "DEPARTMENT_CODE", l: "Department Code (Text)" }
  ];

  var COND_OPS = [
    { v: "=",       l: "= (Equals)" },
    { v: "<>",      l: "<> (Not Equals)" },
    { v: ">",       l: "> (Greater Than)" },
    { v: ">=",      l: ">= (At Least)" },
    { v: "<",       l: "< (Less Than)" },
    { v: "<=",      l: "<= (At Most)" },
    { v: "BETWEEN", l: "BETWEEN" },
    { v: "IN",      l: "IN (Comma List)" }
  ];

  function esc(v) {
    if (v === null || v === undefined) return "";
    return String(v)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function init(cfg) {
    var root = document.getElementById("df-wfs-root");
    if (!root) return;

    var initEl = document.getElementById("df-wfs-init-data");
    var DATA = JSON.parse(initEl.textContent || "{}");
    var cbs = (cfg && cfg.callbacks) || {
      get: "GET_WORKFLOW_STEPS",
      save: "SAVE_WORKFLOW_STEPS",
      searchEmp: "SEARCH_EMPLOYEES"
    };

    var state = {
      workflow: DATA.workflow || null,
      steps: [],
      linkedRules: DATA.linked_rules || [],
      reservedSteps: DATA.reserved_rule_steps || [],
      dirty: false
    };

    var el = {
      alert: document.getElementById("wfs-page-alert"),
      wfSel: document.getElementById("wfs-workflow-select"),
      wfMeta: document.getElementById("wfs-wf-meta"),
      stepList: document.getElementById("wfs-step-list"),
      stepBadge: document.getElementById("wfs-step-count-badge"),
      healthBox: document.getElementById("wfs-health-box"),
      linkedRules: document.getElementById("wfs-linked-rules"),
      btnSave: document.getElementById("wfs-btn-save")
    };

    if (DATA.page109_url) document.getElementById("wfs-link-p109").href = DATA.page109_url;
    if (DATA.page113_url) document.getElementById("wfs-link-p113").href = DATA.page113_url;
    if (DATA.page106_url) document.getElementById("wfs-link-p106").href = DATA.page106_url;

    function showAlert(kind, msg) {
      el.alert.className = "wfs-alert show " + (kind === "ok" ? "wfs-alert-ok" : kind === "warn" ? "wfs-alert-warn" : "wfs-alert-err");
      el.alert.innerHTML = "<span>" + esc(msg) + "</span><button type=\"button\" class=\"wfs-btn wfs-btn-xs\" id=\"wfs-alert-close\">Dismiss</button>";
      var closeBtn = document.getElementById("wfs-alert-close");
      if (closeBtn) closeBtn.addEventListener("click", function () { el.alert.className = "wfs-alert"; });
    }

    function normalizeSteps(raw) {
      var out = [];
      (raw || []).forEach(function (s, idx) {
        var conds = [];
        (s.conditions || []).forEach(function (c, cIdx) {
          conds.push({
            uid: "c_" + idx + "_" + cIdx + "_" + Date.now(),
            condition_id: c.condition_id || null,
            field_name: c.field_name || "LOCATION_ID",
            operator_code: c.operator_code || "=",
            value1: c.value1 === null || c.value1 === undefined ? "" : String(c.value1),
            value2: c.value2 === null || c.value2 === undefined ? "" : String(c.value2),
            active_yn: c.active_yn || "Y"
          });
        });
        out.push({
          uid: "s_" + idx + "_" + Date.now(),
          step_id: s.step_id || null,
          step_no: s.step_no !== null && s.step_no !== undefined ? Number(s.step_no) : (idx + 1) * 10,
          step_name: s.step_name || "",
          step_type: s.step_type || "RECOMMEND",
          actor_type: s.actor_type || "DEPT_HEAD",
          actor_id: s.actor_id || "",
          actor_label: s.actor_label || "",
          action_required: s.action_required || "RECOMMEND",
          mandatory_yn: s.mandatory_yn || "Y",
          can_review_yn: s.can_review_yn || "Y",
          can_return_yn: s.can_return_yn || "Y",
          can_reject_yn: s.can_reject_yn || "Y",
          active_yn: s.active_yn || "Y",
          conditions: conds
        });
      });
      return out;
    }

    function populateWorkflowDropdown(selectedId) {
      var html = "";
      (DATA.workflows || []).forEach(function (w) {
        var lbl = "[" + w.type_code + "] " + w.name + " (v" + w.version_no + ") — " + w.scope_summary + " [" + w.effective_status + "]";
        html += "<option value=\"" + w.id + "\"" + (String(w.id) === String(selectedId) ? " selected" : "") + ">" + esc(lbl) + "</option>";
      });
      if (!html) html = "<option value=\"\">No workflows configured yet (create one on Page 109)</option>";
      el.wfSel.innerHTML = html;
    }

    function isReservedStepNo(stepNo) {
      var n = Number(stepNo);
      for (var i = 0; i < state.reservedSteps.length; i++) {
        if (Number(state.reservedSteps[i].step_no) === n) return state.reservedSteps[i];
      }
      return null;
    }

    function renderMetaAndRules() {
      var wf = state.workflow;
      if (!wf) {
        el.wfMeta.innerHTML = "<span>No workflow selected.</span>";
        el.linkedRules.innerHTML = "<div class=\"wfs-cond-empty\">Select a workflow to view linked approval policies.</div>";
        return;
      }

      var statusCls = wf.effective_status === "CURRENT" ? "wfs-badge-emerald" : wf.effective_status === "FUTURE" ? "wfs-badge-amber" : "wfs-badge-slate";
      el.wfMeta.innerHTML =
        "<span class=\"wfs-badge " + statusCls + "\">" + esc(wf.effective_status) + "</span>" +
        "<span class=\"wfs-badge wfs-badge-cyan\">Code: " + esc(wf.workflow_code) + " v" + esc(wf.version_no) + "</span>" +
        "<span class=\"wfs-badge wfs-badge-indigo\">Scope (" + esc(wf.scope_specificity) + "/4): " + esc(wf.scope_summary) + "</span>" +
        "<span class=\"wfs-badge wfs-badge-slate\">Priority: " + esc(wf.priority_no) + "</span>" +
        (wf.is_purchase_yn === "Y" ? "<span class=\"wfs-badge wfs-badge-amber\">Procurement (Financial Delegation Applies)</span>" : "") +
        "<span class=\"wfs-badge wfs-badge-slate\">Documents: " + esc(wf.document_count) + "</span>";

      // Linked rules sidebar
      var rHtml = "";
      if (!state.linkedRules || state.linkedRules.length === 0) {
        rHtml = "<div class=\"wfs-cond-empty\">No approval policies attached to this workflow." +
          (wf.is_purchase_yn === "Y" ? " Configure a Financial Delegation ladder on Page 106/108." : " Non-procurement workflows rely solely on fixed steps.") +
          "</div>";
      } else {
        state.linkedRules.forEach(function (r) {
          var cls = r.effective_status === "CURRENT" ? "wfs-badge-emerald" : "wfs-badge-slate";
          rHtml += "<div class=\"wfs-rule-item\">" +
            "<div style=\"display:flex;justify-content:space-between;gap:6px;align-items:center;\">" +
            "<strong>" + esc(r.rule_name) + "</strong>" +
            "<span class=\"wfs-badge " + cls + "\">" + esc(r.effective_status) + "</span>" +
            "</div>" +
            "<div style=\"color:#64748b;margin:4px 0;\">" + esc(r.scope_summary) + " &middot; " + esc(r.active_step_count) + " tiers</div>" +
            "<a href=\"" + esc(r.edit_url) + "\" class=\"wfs-btn wfs-btn-xs\">Edit Ladder</a>" +
            "</div>";
        });
      }

      if (state.reservedSteps.length > 0) {
        rHtml += "<div style=\"margin-top:10px;font-size:11px;font-weight:700;color:#64748b;text-transform:uppercase;\">Reserved Approval Ladder Step Numbers</div>";
        rHtml += "<div class=\"wfs-reserved-pills\">";
        state.reservedSteps.forEach(function (rs) {
          rHtml += "<span class=\"wfs-badge wfs-badge-amber\" title=\"" + esc(rs.rule_name) + "\">Step " + esc(rs.step_no) + ": " + esc(rs.step_name) + "</span>";
        });
        rHtml += "</div>";
      }
      el.linkedRules.innerHTML = rHtml;
    }

    function renderHealth() {
      var issues = [];
      var warns = [];
      var seenNos = {};
      var activeCount = 0;
      var hasDeptHeadFirst = false;

      var sorted = state.steps.slice().sort(function (a, b) { return Number(a.step_no) - Number(b.step_no); });
      sorted.forEach(function (st) {
        var n = Number(st.step_no);
        if (!n || n <= 0 || Math.floor(n) !== n) {
          issues.push("Every step needs a positive whole Step Number.");
        } else if (seenNos[n]) {
          issues.push("Duplicate Step Number " + n + ".");
        } else {
          seenNos[n] = true;
        }
        if (!st.step_name.trim()) issues.push("Step " + (st.step_no || "?") + " is missing a Step Name.");
        if ((st.actor_type === "ROLE" || st.actor_type === "EMPLOYEE") && !st.actor_id) {
          issues.push("Step " + (st.step_no || "?") + " requires selecting a " + st.actor_type + ".");
        }
        if (st.active_yn === "Y") {
          activeCount++;
          if (activeCount === 1 && st.actor_type === "DEPT_HEAD") hasDeptHeadFirst = true;
          var col = isReservedStepNo(n);
          if (col) {
            issues.push("Step " + n + " collides with Approval Policy tier \"" + col.step_name + "\". Use a lower number (e.g. 10, 20, 30).");
          }
        }
        (st.conditions || []).forEach(function (cd, ci) {
          if (!cd.value1.trim()) issues.push("Step " + n + " Condition #" + (ci + 1) + " needs Value 1.");
          if (cd.operator_code === "BETWEEN" && !cd.value2.trim()) issues.push("Step " + n + " Condition #" + (ci + 1) + " BETWEEN needs Value 2.");
        });
      });

      if (activeCount === 0) warns.push("No active fixed steps configured.");
      if (activeCount > 0 && !hasDeptHeadFirst) {
        warns.push("First active step is not Applicant Department Head (DEPT_HEAD).");
      }

      var html = "";
      if (issues.length === 0) {
        html += "<div class=\"wfs-health-item wfs-health-ok\"><span class=\"fa fa-check-circle\"></span><span>All step numbers, actors, and conditions are valid and ready to save.</span></div>";
      } else {
        issues.forEach(function (m) {
          html += "<div class=\"wfs-health-item wfs-health-err\"><span class=\"fa fa-times-circle\"></span><span>" + esc(m) + "</span></div>";
        });
      }
      warns.forEach(function (w) {
        html += "<div class=\"wfs-health-item wfs-health-warn\"><span class=\"fa fa-exclamation-triangle\"></span><span>" + esc(w) + "</span></div>";
      });
      el.healthBox.innerHTML = html;
    }

    function roleOptionsHtml(selectedCode) {
      var h = "<option value=\"\">Select Role...</option>";
      (DATA.roles || []).forEach(function (r) {
        h += "<option value=\"" + esc(r.code) + "\"" + (r.code === selectedCode ? " selected" : "") + ">" + esc(r.label) + "</option>";
      });
      return h;
    }

    function renderActorInput(st) {
      if (st.actor_type === "ROLE") {
        return "<select class=\"wfs-select wfs-s-aid\">" + roleOptionsHtml(st.actor_id) + "</select>";
      }
      if (st.actor_type === "EMPLOYEE") {
        return "<div class=\"wfs-emp-wrap\">" +
          "<input type=\"text\" class=\"wfs-input wfs-s-emp-search\" placeholder=\"Type employee name or code...\" value=\"" + esc(st.actor_label || st.actor_id) + "\" autocomplete=\"off\">" +
          "<div class=\"wfs-emp-dd\"></div>" +
          "</div>";
      }
      var hint = st.actor_type === "DEPT_HEAD" ? "Resolved from applicant's dept"
        : st.actor_type === "ITEM_EXPERT" ? "Resolved from primary item"
        : st.actor_type === "CONCERNED_ED" ? "Resolved from document dept"
        : "Resolved from creator";
      return "<input type=\"text\" class=\"wfs-input\" value=\"" + esc(hint) + "\" disabled>";
    }

    function renderConditionsHtml(st) {
      var conds = st.conditions || [];
      var h = "<div class=\"wfs-cond-box\">" +
        "<div class=\"wfs-cond-hd\">" +
        "<span><span class=\"fa fa-filter\"></span> Step Conditions (all active conditions must match — AND logic)</span>" +
        "<button type=\"button\" class=\"wfs-btn wfs-btn-xs wfs-c-add\"><span class=\"fa fa-plus\"></span> Add Condition</button>" +
        "</div>";
      if (conds.length === 0) {
        h += "<div class=\"wfs-cond-empty\">No conditions — this step always applies when active.</div>";
      } else {
        conds.forEach(function (cd, ci) {
          var fOpts = "";
          COND_FIELDS.forEach(function (f) {
            fOpts += "<option value=\"" + f.v + "\"" + (cd.field_name === f.v ? " selected" : "") + ">" + esc(f.l) + "</option>";
          });
          var oOpts = "";
          COND_OPS.forEach(function (o) {
            oOpts += "<option value=\"" + o.v + "\"" + (cd.operator_code === o.v ? " selected" : "") + ">" + esc(o.l) + "</option>";
          });
          var showV2 = cd.operator_code === "BETWEEN";
          h += "<div class=\"wfs-cond-row\" data-cidx=\"" + ci + "\">" +
            "<select class=\"wfs-select wfs-c-field\">" + fOpts + "</select>" +
            "<select class=\"wfs-select wfs-c-op\">" + oOpts + "</select>" +
            "<input type=\"text\" class=\"wfs-input wfs-c-v1\" placeholder=\"" + (cd.operator_code === "IN" ? "e.g. 10,20,30" : "Value 1") + "\" value=\"" + esc(cd.value1) + "\">" +
            "<input type=\"text\" class=\"wfs-input wfs-c-v2\" placeholder=\"Value 2 (BETWEEN)\" value=\"" + esc(cd.value2) + "\"" + (showV2 ? "" : " disabled") + ">" +
            "<label class=\"wfs-check\"><input type=\"checkbox\" class=\"wfs-c-active\"" + (cd.active_yn === "Y" ? " checked" : "") + "> On</label>" +
            "<button type=\"button\" class=\"wfs-btn wfs-btn-xs wfs-btn-danger-soft wfs-c-del\" title=\"Remove condition\"><span class=\"fa fa-trash\"></span></button>" +
            "</div>";
        });
      }
      h += "</div>";
      return h;
    }

    function renderSteps() {
      el.stepBadge.textContent = state.steps.length + (state.steps.length === 1 ? " step" : " steps");
      if (state.steps.length === 0) {
        el.stepList.innerHTML = "<div class=\"wfs-empty\">No workflow steps configured yet. Click <strong>Add Step</strong> or choose a template above.</div>";
        renderHealth();
        return;
      }

      var html = "";
      state.steps.forEach(function (st, idx) {
        var collision = st.active_yn === "Y" && isReservedStepNo(st.step_no);
        var cls = "wfs-step-row" + (st.active_yn !== "Y" ? " is-inactive" : "") + (collision ? " has-collision" : "");
        html += "<div class=\"" + cls + "\" data-idx=\"" + idx + "\">" +
          "<div class=\"wfs-step-top\">" +
          "  <div class=\"wfs-step-idx\">" +
          "    <span class=\"wfs-step-num-pill\">Step " + esc(st.step_no) + "</span>" +
          "    <span>" + esc(st.step_name || "Untitled Step") + "</span>" +
          (st.conditions.length > 0 ? "<span class=\"wfs-badge wfs-badge-indigo\">" + st.conditions.length + " cond</span>" : "") +
          (collision ? "<span class=\"wfs-badge wfs-badge-rose\">Collides with Rule Step</span>" : "") +
          "  </div>" +
          "  <div class=\"wfs-actions\">" +
          "    <button type=\"button\" class=\"wfs-btn wfs-btn-xs wfs-s-up\" title=\"Move Up\"" + (idx === 0 ? " disabled" : "") + "><span class=\"fa fa-arrow-up\"></span></button>" +
          "    <button type=\"button\" class=\"wfs-btn wfs-btn-xs wfs-s-dn\" title=\"Move Down\"" + (idx === state.steps.length - 1 ? " disabled" : "") + "><span class=\"fa fa-arrow-down\"></span></button>" +
          "    <button type=\"button\" class=\"wfs-btn wfs-btn-xs wfs-btn-danger-soft wfs-s-del\" title=\"Remove Step\"><span class=\"fa fa-trash\"></span></button>" +
          "  </div>" +
          "</div>" +
          "<div class=\"wfs-step-body\">" +
          "  <div class=\"wfs-step-grid\">" +
          "    <div class=\"wfs-field\"><label class=\"wfs-label\">Step #</label><input type=\"number\" class=\"wfs-input wfs-s-no\" min=\"1\" value=\"" + esc(st.step_no) + "\"></div>" +
          "    <div class=\"wfs-field\"><label class=\"wfs-label\">Step Name</label><input type=\"text\" class=\"wfs-input wfs-s-name\" placeholder=\"e.g. Department Review\" value=\"" + esc(st.step_name) + "\"></div>" +
          "    <div class=\"wfs-field\"><label class=\"wfs-label\">Step Type</label>" +
          "      <select class=\"wfs-select wfs-s-type\">" +
          "        <option value=\"RECOMMEND\"" + (st.step_type === "RECOMMEND" ? " selected" : "") + ">RECOMMEND</option>" +
          "        <option value=\"REVIEW\"" + (st.step_type === "REVIEW" ? " selected" : "") + ">REVIEW</option>" +
          "        <option value=\"CHECK\"" + (st.step_type === "CHECK" ? " selected" : "") + ">CHECK</option>" +
          "        <option value=\"APPROVAL\"" + (st.step_type === "APPROVAL" ? " selected" : "") + ">APPROVAL</option>" +
          "        <option value=\"FINAL_APPROVAL\"" + (st.step_type === "FINAL_APPROVAL" ? " selected" : "") + ">FINAL_APPROVAL</option>" +
          "      </select>" +
          "    </div>" +
          "    <div class=\"wfs-field\"><label class=\"wfs-label\">Actor Type</label>" +
          "      <select class=\"wfs-select wfs-s-atype\">" +
          "        <option value=\"DEPT_HEAD\"" + (st.actor_type === "DEPT_HEAD" ? " selected" : "") + ">Department Head</option>" +
          "        <option value=\"ITEM_EXPERT\"" + (st.actor_type === "ITEM_EXPERT" ? " selected" : "") + ">Item Expert</option>" +
          "        <option value=\"CONCERNED_ED\"" + (st.actor_type === "CONCERNED_ED" ? " selected" : "") + ">Concerned ED</option>" +
          "        <option value=\"ROLE\"" + (st.actor_type === "ROLE" ? " selected" : "") + ">Role</option>" +
          "        <option value=\"EMPLOYEE\"" + (st.actor_type === "EMPLOYEE" ? " selected" : "") + ">Specific Employee</option>" +
          "        <option value=\"DOCUMENT_CREATOR\"" + (st.actor_type === "DOCUMENT_CREATOR" ? " selected" : "") + ">Document Creator</option>" +
          "      </select>" +
          "    </div>" +
          "    <div class=\"wfs-field\"><label class=\"wfs-label\">Actor</label>" + renderActorInput(st) + "</div>" +
          "    <div class=\"wfs-field\"><label class=\"wfs-label\">Action</label>" +
          "      <select class=\"wfs-select wfs-s-act\">" +
          "        <option value=\"RECOMMEND\"" + (st.action_required === "RECOMMEND" ? " selected" : "") + ">RECOMMEND</option>" +
          "        <option value=\"FORWARD\"" + (st.action_required === "FORWARD" ? " selected" : "") + ">FORWARD</option>" +
          "        <option value=\"APPROVE\"" + (st.action_required === "APPROVE" ? " selected" : "") + ">APPROVE</option>" +
          "      </select>" +
          "    </div>" +
          "  </div>" +
          "  <div class=\"wfs-flags-bar\">" +
          "    <div class=\"wfs-checks\">" +
          "      <label class=\"wfs-check\"><input type=\"checkbox\" class=\"wfs-s-rev\"" + (st.can_review_yn === "Y" ? " checked" : "") + "> Can Request Review</label>" +
          "      <label class=\"wfs-check\"><input type=\"checkbox\" class=\"wfs-s-ret\"" + (st.can_return_yn === "Y" ? " checked" : "") + "> Can Return</label>" +
          "      <label class=\"wfs-check\"><input type=\"checkbox\" class=\"wfs-s-rej\"" + (st.can_reject_yn === "Y" ? " checked" : "") + "> Can Reject</label>" +
          "      <label class=\"wfs-check\"><input type=\"checkbox\" class=\"wfs-s-active\"" + (st.active_yn === "Y" ? " checked" : "") + "> Active</label>" +
          "    </div>" +
          "  </div>" +
          renderConditionsHtml(st) +
          "</div>" +
          "</div>";
      });

      el.stepList.innerHTML = html;
      renderHealth();
    }

    function nextStepNo() {
      var m = 0;
      state.steps.forEach(function (s) {
        if (Number(s.step_no) > m) m = Number(s.step_no);
      });
      return m === 0 ? 10 : Math.ceil((m + 1) / 10) * 10;
    }

    var empTimer = null;
    function searchEmployee(inputEl, term) {
      var dd = inputEl.parentNode.querySelector(".wfs-emp-dd");
      if (!dd) return;
      clearTimeout(empTimer);
      empTimer = setTimeout(function () {
        apex.server.process(cbs.searchEmp, { x01: term || "" }, {
          dataType: "json",
          success: function (res) {
            if (!res || !res.ok || !res.items || res.items.length === 0) {
              dd.innerHTML = "<div class=\"wfs-emp-opt\">No active employee found</div>";
              dd.classList.add("open");
              return;
            }
            var h = "";
            res.items.forEach(function (it) {
              h += "<div class=\"wfs-emp-opt\" data-code=\"" + esc(it.code) + "\" data-label=\"" + esc(it.label) + "\">" +
                "<strong>" + esc(it.name) + "</strong> <span style=\"color:#64748b;\">(" + esc(it.code) + ")</span>" +
                "</div>";
            });
            dd.innerHTML = h;
            dd.classList.add("open");
          }
        });
      }, 200);
    }

    function loadWorkflow(wfId) {
      if (!wfId) return;
      apex.server.process(cbs.get, { x01: String(wfId) }, {
        dataType: "json",
        success: function (res) {
          if (!res || !res.ok) {
            showAlert("err", (res && res.error_msg) || "Failed to load workflow steps.");
            return;
          }
          state.workflow = res.workflow;
          state.steps = normalizeSteps(res.steps);
          state.linkedRules = res.linked_rules || [];
          state.reservedSteps = res.reserved_rule_steps || [];
          state.dirty = false;
          renderMetaAndRules();
          renderSteps();
        },
        error: function (jqXHR, textStatus) {
          showAlert("err", "Load error: " + textStatus);
        }
      });
    }

    function saveAll() {
      if (!state.workflow) {
        showAlert("err", "Select a workflow first.");
        return;
      }
      el.btnSave.disabled = true;
      var payload = JSON.stringify({
        workflow_id: state.workflow.workflow_id,
        steps: state.steps
      });

      apex.server.process(cbs.save, {
        f01: apex.server.chunk(payload)
      }, {
        dataType: "json",
        success: function (res) {
          el.btnSave.disabled = false;
          if (!res || !res.ok) {
            showAlert("err", (res && res.error_msg) || "Could not save workflow steps.");
            return;
          }
          state.workflow = res.workflow;
          state.steps = normalizeSteps(res.steps);
          state.linkedRules = res.linked_rules || [];
          state.reservedSteps = res.reserved_rule_steps || [];
          state.dirty = false;
          renderMetaAndRules();
          renderSteps();
          showAlert("ok", res.message || "Workflow steps and conditions saved.");
        },
        error: function (jqXHR, textStatus) {
          el.btnSave.disabled = false;
          showAlert("err", "Save failed: " + textStatus);
        }
      });
    }

    // Event bindings
    el.wfSel.addEventListener("change", function () {
      loadWorkflow(el.wfSel.value);
    });

    el.btnSave.addEventListener("click", saveAll);

    document.getElementById("wfs-btn-add-step").addEventListener("click", function () {
      state.steps.push({
        uid: "new_" + Date.now(),
        step_id: null,
        step_no: nextStepNo(),
        step_name: "",
        step_type: "RECOMMEND",
        actor_type: "ROLE",
        actor_id: "",
        actor_label: "",
        action_required: "RECOMMEND",
        mandatory_yn: "Y",
        can_review_yn: "Y",
        can_return_yn: "Y",
        can_reject_yn: "Y",
        active_yn: "Y",
        conditions: []
      });
      renderSteps();
    });

    document.getElementById("wfs-btn-renumber").addEventListener("click", function () {
      state.steps.forEach(function (s, idx) { s.step_no = (idx + 1) * 10; });
      renderSteps();
    });

    document.getElementById("wfs-btn-tpl-std").addEventListener("click", function () {
      function apply() {
        state.steps = normalizeSteps([
          { step_no: 10, step_name: "Department Review", step_type: "RECOMMEND", actor_type: "DEPT_HEAD", action_required: "RECOMMEND" },
          { step_no: 20, step_name: "Executive Review", step_type: "RECOMMEND", actor_type: "CONCERNED_ED", action_required: "RECOMMEND" },
          { step_no: 30, step_name: "Final Approval", step_type: "FINAL_APPROVAL", actor_type: "ROLE", actor_id: "MANAGING_DIRECTOR", action_required: "APPROVE" }
        ]);
        renderSteps();
      }
      if (state.steps.length > 0) {
        apex.message.confirm("Replace current steps with Standard template (Dept Head -> Concerned ED -> MD)?", function (ok) { if (ok) apply(); });
      } else {
        apply();
      }
    });

    document.getElementById("wfs-btn-tpl-pur").addEventListener("click", function () {
      function apply() {
        state.steps = normalizeSteps([
          { step_no: 10, step_name: "Department Review", step_type: "RECOMMEND", actor_type: "DEPT_HEAD", action_required: "RECOMMEND" },
          { step_no: 20, step_name: "Item Expert Review", step_type: "REVIEW", actor_type: "ITEM_EXPERT", action_required: "RECOMMEND" }
        ]);
        renderSteps();
      }
      if (state.steps.length > 0) {
        apex.message.confirm("Replace current steps with Procurement fixed template (Dept Head -> Item Expert; amount tiers come from Approval Policy)?", function (ok) { if (ok) apply(); });
      } else {
        apply();
      }
    });

    // Delegated Step and Condition Input Listeners
    el.stepList.addEventListener("input", function (ev) {
      var row = ev.target.closest(".wfs-step-row");
      if (!row) return;
      var st = state.steps[Number(row.getAttribute("data-idx"))];
      if (!st) return;

      if (ev.target.classList.contains("wfs-s-no")) {
        st.step_no = ev.target.value;
        renderHealth();
      } else if (ev.target.classList.contains("wfs-s-name")) {
        st.step_name = ev.target.value;
        renderHealth();
      } else if (ev.target.classList.contains("wfs-s-emp-search")) {
        st.actor_id = "";
        st.actor_label = ev.target.value;
        searchEmployee(ev.target, ev.target.value);
      } else if (ev.target.classList.contains("wfs-c-v1")) {
        var crow = ev.target.closest(".wfs-cond-row");
        st.conditions[Number(crow.getAttribute("data-cidx"))].value1 = ev.target.value;
        renderHealth();
      } else if (ev.target.classList.contains("wfs-c-v2")) {
        var crow2 = ev.target.closest(".wfs-cond-row");
        st.conditions[Number(crow2.getAttribute("data-cidx"))].value2 = ev.target.value;
        renderHealth();
      }
    });

    el.stepList.addEventListener("focusin", function (ev) {
      if (ev.target.classList.contains("wfs-s-emp-search")) {
        searchEmployee(ev.target, ev.target.value);
      }
    });

    el.stepList.addEventListener("change", function (ev) {
      var row = ev.target.closest(".wfs-step-row");
      if (!row) return;
      var st = state.steps[Number(row.getAttribute("data-idx"))];
      if (!st) return;

      if (ev.target.classList.contains("wfs-s-type")) {
        st.step_type = ev.target.value;
      } else if (ev.target.classList.contains("wfs-s-atype")) {
        st.actor_type = ev.target.value;
        st.actor_id = "";
        st.actor_label = "";
        renderSteps();
      } else if (ev.target.classList.contains("wfs-s-aid")) {
        st.actor_id = ev.target.value;
        renderHealth();
      } else if (ev.target.classList.contains("wfs-s-act")) {
        st.action_required = ev.target.value;
      } else if (ev.target.classList.contains("wfs-s-rev")) {
        st.can_review_yn = ev.target.checked ? "Y" : "N";
      } else if (ev.target.classList.contains("wfs-s-ret")) {
        st.can_return_yn = ev.target.checked ? "Y" : "N";
      } else if (ev.target.classList.contains("wfs-s-rej")) {
        st.can_reject_yn = ev.target.checked ? "Y" : "N";
      } else if (ev.target.classList.contains("wfs-s-active")) {
        st.active_yn = ev.target.checked ? "Y" : "N";
        renderSteps();
      } else if (ev.target.classList.contains("wfs-c-field")) {
        var crow = ev.target.closest(".wfs-cond-row");
        st.conditions[Number(crow.getAttribute("data-cidx"))].field_name = ev.target.value;
      } else if (ev.target.classList.contains("wfs-c-op")) {
        var crow2 = ev.target.closest(".wfs-cond-row");
        st.conditions[Number(crow2.getAttribute("data-cidx"))].operator_code = ev.target.value;
        renderSteps();
      } else if (ev.target.classList.contains("wfs-c-active")) {
        var crow3 = ev.target.closest(".wfs-cond-row");
        st.conditions[Number(crow3.getAttribute("data-cidx"))].active_yn = ev.target.checked ? "Y" : "N";
      }
    });

    el.stepList.addEventListener("click", function (ev) {
      var empOpt = ev.target.closest(".wfs-emp-opt");
      if (empOpt && empOpt.getAttribute("data-code")) {
        var rE = empOpt.closest(".wfs-step-row");
        var stE = state.steps[Number(rE.getAttribute("data-idx"))];
        stE.actor_id = empOpt.getAttribute("data-code");
        stE.actor_label = empOpt.getAttribute("data-label");
        renderSteps();
        return;
      }

      var row = ev.target.closest(".wfs-step-row");
      if (!row) return;
      var idx = Number(row.getAttribute("data-idx"));
      var st = state.steps[idx];

      if (ev.target.closest(".wfs-s-up") && idx > 0) {
        var tmpN = st.step_no;
        st.step_no = state.steps[idx - 1].step_no;
        state.steps[idx - 1].step_no = tmpN;
        state.steps[idx] = state.steps[idx - 1];
        state.steps[idx - 1] = st;
        renderSteps();
      } else if (ev.target.closest(".wfs-s-dn") && idx < state.steps.length - 1) {
        var tmpN2 = st.step_no;
        st.step_no = state.steps[idx + 1].step_no;
        state.steps[idx + 1].step_no = tmpN2;
        state.steps[idx] = state.steps[idx + 1];
        state.steps[idx + 1] = st;
        renderSteps();
      } else if (ev.target.closest(".wfs-s-del")) {
        state.steps.splice(idx, 1);
        renderSteps();
      } else if (ev.target.closest(".wfs-c-add")) {
        st.conditions.push({
          uid: "cnew_" + Date.now(),
          condition_id: null,
          field_name: "LOCATION_ID",
          operator_code: "=",
          value1: "",
          value2: "",
          active_yn: "Y"
        });
        renderSteps();
      } else if (ev.target.closest(".wfs-c-del")) {
        var crow = ev.target.closest(".wfs-cond-row");
        st.conditions.splice(Number(crow.getAttribute("data-cidx")), 1);
        renderSteps();
      }
    });

    document.addEventListener("click", function (ev) {
      if (!ev.target.closest(".wfs-emp-wrap")) {
        var dds = root.querySelectorAll(".wfs-emp-dd.open");
        for (var i = 0; i < dds.length; i++) dds[i].classList.remove("open");
      }
    });

    // Initial render
    state.steps = normalizeSteps(DATA.steps);
    populateWorkflowDropdown(state.workflow ? state.workflow.workflow_id : null);
    renderMetaAndRules();
    renderSteps();
  }

  return { init: init };
})();
