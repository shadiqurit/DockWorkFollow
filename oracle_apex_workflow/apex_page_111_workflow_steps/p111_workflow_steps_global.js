/* Page 111 - Workflow Steps & Conditions Studio (Oracle APEX 21.2 - Compact, safe inline or Static File) */
var DFWorkflowStepsPage = (function () {
  "use strict";
  var FIELDS = [["COMPANY_ID","Company ID"],["LOCATION_ID","Location ID"],["UNIT_ID","Unit / Branch ID"],["DEPARTMENT_ID","Department ID"],["TOTAL_AMOUNT","Approx. Amount"],["ITEM_ID","Primary Item ID"],["TYPE_ID","Doc Type ID"],["COMPANY_CODE","Company Code"],["LOCATION_CODE","Location Code"],["UNIT_CODE","Unit Code"],["DEPARTMENT_CODE","Dept Code"]];
  var OPS = [["=","="],["<>","<>"],[">",">"],[">=",">="],["<","<"],["<=","<="],["BETWEEN","BETWEEN"],["IN","IN (List)"]];
  var STYPES = ["RECOMMEND","REVIEW","CHECK","APPROVAL","FINAL_APPROVAL"];
  var ATYPES = [["DEPT_HEAD","Department Head"],["ITEM_EXPERT","Item Expert"],["CONCERNED_ED","Concerned ED"],["ROLE","Role"],["EMPLOYEE","Specific Employee"],["DOCUMENT_CREATOR","Document Creator"]];
  var ACTS = ["RECOMMEND","FORWARD","APPROVE"];

  var E = function (v) { return v == null ? "" : apex.util.escapeHTML(String(v)); };
  var opts = function (arr, cur) { return arr.map(function (x) { var v = Array.isArray(x) ? x[0] : x, l = Array.isArray(x) ? x[1] : x; return '<option value="' + E(v) + '"' + (cur === v ? " selected" : "") + ">" + E(l) + "</option>"; }).join(""); };

  function init(cfg) {
    var root = document.getElementById("df-wfs-root");
    if (!root) return;
    var DATA = JSON.parse((document.getElementById("df-wfs-init-data") || {}).textContent || "{}");
    var cbs = Object.assign({ get: "GET_WORKFLOW_STEPS", save: "SAVE_WORKFLOW_STEPS", deleteStep: "DELETE_WORKFLOW_STEP", searchEmp: "SEARCH_EMPLOYEES" }, (cfg && cfg.callbacks) || {});
    var st = { isSuperAdmin: !!DATA.is_super_admin, wf: DATA.workflow || null, steps: [], rules: DATA.linked_rules || [], resv: DATA.reserved_rule_steps || [] };
    var g = function (id) { return document.getElementById(id); };
    var el = { alert: g("wfs-page-alert"), sel: g("wfs-workflow-select"), meta: g("wfs-wf-meta"), list: g("wfs-step-list"), badge: g("wfs-step-count-badge"), health: g("wfs-health-box"), rules: g("wfs-linked-rules"), save: g("wfs-btn-save") };

    if (DATA.page109_url) g("wfs-link-p109").href = DATA.page109_url;
    if (DATA.page113_url) g("wfs-link-p113").href = DATA.page113_url;
    if (DATA.page106_url) g("wfs-link-p106").href = DATA.page106_url;

    function msg(kind, txt) {
      el.alert.className = "wfs-alert show " + (kind === "ok" ? "wfs-alert-ok" : kind === "warn" ? "wfs-alert-warn" : "wfs-alert-err");
      el.alert.innerHTML = "<span>" + E(txt) + '</span><button type="button" class="wfs-btn wfs-btn-xs" id="wfs-alert-x">Dismiss</button>';
      var x = g("wfs-alert-x"); if (x) x.onclick = function () { el.alert.className = "wfs-alert"; };
    }

    function norm(raw) {
      return (raw || []).map(function (s, i) {
        return {
          step_id: s.step_id || null, step_no: s.step_no != null ? Number(s.step_no) : (i + 1) * 10,
          step_name: s.step_name || "", step_type: s.step_type || "RECOMMEND", actor_type: s.actor_type || "DEPT_HEAD",
          actor_id: s.actor_id || "", actor_emp_id: s.actor_emp_id || null, actor_label: s.actor_label || "", action_required: s.action_required || "RECOMMEND",
          mandatory_yn: s.mandatory_yn || "Y", can_review_yn: s.can_review_yn || "Y", can_return_yn: s.can_return_yn || "Y",
          can_reject_yn: s.can_reject_yn || "Y", active_yn: s.active_yn || "Y",
          tx_usage_count: s.tx_usage_count || 0, can_delete_yn: s.can_delete_yn || "Y",
          conditions: (s.conditions || []).map(function (c) {
            return { condition_id: c.condition_id || null, field_name: c.field_name || "LOCATION_ID", operator_code: c.operator_code || "=", value1: c.value1 == null ? "" : String(c.value1), value2: c.value2 == null ? "" : String(c.value2), active_yn: c.active_yn || "Y" };
          })
        };
      });
    }

    function resvOf(n) { for (var i = 0; i < st.resv.length; i++) if (Number(st.resv[i].step_no) === Number(n)) return st.resv[i]; return null; }

    function renderMeta() {
      var w = st.wf;
      if (!w) { el.meta.innerHTML = "<span>No workflow selected.</span>"; el.rules.innerHTML = '<div class="wfs-cond-empty">Select a workflow.</div>'; return; }
      var sc = w.effective_status === "CURRENT" ? "wfs-badge-emerald" : w.effective_status === "FUTURE" ? "wfs-badge-amber" : "wfs-badge-slate";
      el.meta.innerHTML = '<span class="wfs-badge ' + sc + '">' + E(w.effective_status) + '</span><span class="wfs-badge wfs-badge-cyan">' + E(w.workflow_code) + " v" + E(w.version_no) + '</span><span class="wfs-badge wfs-badge-indigo">Scope (' + E(w.scope_specificity) + "/4): " + E(w.scope_summary) + '</span><span class="wfs-badge wfs-badge-slate">Priority ' + E(w.priority_no) + "</span>" + (w.is_purchase_yn === "Y" ? '<span class="wfs-badge wfs-badge-amber">Procurement (Approval Policy Applies)</span>' : "") + '<span class="wfs-badge wfs-badge-slate">Docs: ' + E(w.document_count) + "</span>";

      var rh = !st.rules.length
        ? '<div class="wfs-cond-empty">No approval policies attached.' + (w.is_purchase_yn === "Y" ? " Configure a Financial Delegation ladder on Page 106/108." : " Standard workflows use fixed steps only.") + "</div>"
        : st.rules.map(function (r) {
            return '<div class="wfs-rule-item"><div style="display:flex;justify-content:space-between;gap:6px;align-items:center;"><strong>' + E(r.rule_name) + '</strong><span class="wfs-badge ' + (r.effective_status === "CURRENT" ? "wfs-badge-emerald" : "wfs-badge-slate") + '">' + E(r.effective_status) + '</span></div><div style="color:#64748b;margin:4px 0;">' + E(r.scope_summary) + " &middot; " + E(r.active_step_count) + ' tiers</div><a href="' + E(r.edit_url) + '" class="wfs-btn wfs-btn-xs">Edit Ladder</a></div>';
          }).join("");
      if (st.resv.length) {
        rh += '<div style="margin-top:10px;font-size:11px;font-weight:700;color:#64748b;text-transform:uppercase;">Reserved Approval Ladder Steps</div><div class="wfs-reserved-pills">' +
          st.resv.map(function (rs) { return '<span class="wfs-badge wfs-badge-amber" title="' + E(rs.rule_name) + '">Step ' + E(rs.step_no) + ": " + E(rs.step_name) + "</span>"; }).join("") + "</div>";
      }
      el.rules.innerHTML = rh;
    }

    function renderHealth() {
      var iss = [], warn = [], seen = {}, act = 0, dhFirst = false;
      st.steps.slice().sort(function (a, b) { return Number(a.step_no) - Number(b.step_no); }).forEach(function (s) {
        var n = Number(s.step_no);
        if (!n || n <= 0 || Math.floor(n) !== n) iss.push("Positive whole Step # required.");
        else if (seen[n]) iss.push("Duplicate Step #" + n + ".");
        else seen[n] = true;
        if (!s.step_name.trim()) iss.push("Step " + (s.step_no || "?") + " needs a Step Name.");
        if ((s.actor_type === "ROLE" || s.actor_type === "EMPLOYEE") && !s.actor_id) iss.push("Step " + (s.step_no || "?") + " needs a " + s.actor_type + ".");
        if (s.active_yn === "Y") {
          act++; if (act === 1 && s.actor_type === "DEPT_HEAD") dhFirst = true;
          var col = resvOf(n); if (col) iss.push("Step " + n + ' collides with Approval Policy tier "' + col.step_name + '".');
        }
        (s.conditions || []).forEach(function (c, ci) {
          if (!c.value1.trim()) iss.push("Step " + n + " Cond #" + (ci + 1) + " needs Value 1.");
          if (c.operator_code === "BETWEEN" && !c.value2.trim()) iss.push("Step " + n + " Cond #" + (ci + 1) + " needs Value 2.");
        });
      });
      if (!act) warn.push("No active fixed steps configured.");
      else if (!dhFirst) warn.push("First active step is not Applicant Department Head (DEPT_HEAD).");
      el.health.innerHTML = (!iss.length ? '<div class="wfs-health-item wfs-health-ok"><span class="fa fa-check-circle"></span><span>All steps and conditions are valid.</span></div>'
        : iss.map(function (m) { return '<div class="wfs-health-item wfs-health-err"><span class="fa fa-times-circle"></span><span>' + E(m) + "</span></div>"; }).join("")) +
        warn.map(function (w) { return '<div class="wfs-health-item wfs-health-warn"><span class="fa fa-exclamation-triangle"></span><span>' + E(w) + "</span></div>"; }).join("");
    }

    function actorBox(s) {
      if (s.actor_type === "ROLE") return '<select class="wfs-select wfs-s-aid"><option value="">Select Role...</option>' + (DATA.roles || []).map(function (r) { return '<option value="' + E(r.code) + '"' + (r.code === s.actor_id ? " selected" : "") + ">" + E(r.label) + "</option>"; }).join("") + "</select>";
      if (s.actor_type === "EMPLOYEE") return '<div class="wfs-emp-wrap"><input type="text" class="wfs-input wfs-s-emp-search" placeholder="Search employee..." value="' + E(s.actor_label || s.actor_id) + '" autocomplete="off"><div class="wfs-emp-dd"></div></div>';
      var hint = { DEPT_HEAD: "Applicant Dept Head", ITEM_EXPERT: "Primary Item Expert", CONCERNED_ED: "Concerned ED", DOCUMENT_CREATOR: "Document Creator" }[s.actor_type] || "Auto-resolved";
      return '<input type="text" class="wfs-input" value="' + E(hint) + '" disabled>';
    }

    function renderSteps() {
      el.badge.textContent = st.steps.length + (st.steps.length === 1 ? " step" : " steps");
      if (!st.steps.length) { el.list.innerHTML = '<div class="wfs-empty">No steps yet. Click <strong>Add Step</strong> or choose a template above.</div>'; renderHealth(); return; }
      el.list.innerHTML = st.steps.map(function (s, idx) {
        var col = s.active_yn === "Y" && resvOf(s.step_no);
        var isSavedStep = s.step_id != null;
        var canDelStep = !isSavedStep || (st.isSuperAdmin && s.can_delete_yn !== "N");
        var stepDelBtn = (!isSavedStep || st.isSuperAdmin)
          ? '<button type="button" class="wfs-btn wfs-btn-xs wfs-btn-danger-soft wfs-s-del"' + (canDelStep ? "" : ' disabled title="Cannot delete: used in ' + E(s.tx_usage_count || 1) + ' route transaction(s)"') + '><span class="fa fa-trash"></span></button>'
          : "";
        var conds = !s.conditions.length ? '<div class="wfs-cond-empty">No conditions — always applies when active.</div>' : s.conditions.map(function (c, ci) {
          var isSavedCond = c.condition_id != null;
          var canDelCond = !isSavedCond || (st.isSuperAdmin && s.can_delete_yn !== "N");
          var condDelBtn = (!isSavedCond || st.isSuperAdmin)
            ? '<button type="button" class="wfs-btn wfs-btn-xs wfs-btn-danger-soft wfs-c-del"' + (canDelCond ? "" : ' disabled title="Cannot delete: parent step used in route transactions"') + '><span class="fa fa-trash"></span></button>'
            : "";
          return '<div class="wfs-cond-row" data-cidx="' + ci + '"><select class="wfs-select wfs-c-field">' + opts(FIELDS, c.field_name) + '</select><select class="wfs-select wfs-c-op">' + opts(OPS, c.operator_code) + '</select>' +
            '<input type="text" class="wfs-input wfs-c-v1" placeholder="' + (c.operator_code === "IN" ? "10,20,30" : "Value 1") + '" value="' + E(c.value1) + '">' +
            '<input type="text" class="wfs-input wfs-c-v2" placeholder="Value 2" value="' + E(c.value2) + '"' + (c.operator_code === "BETWEEN" ? "" : " disabled") + '>' +
            '<label class="wfs-check"><input type="checkbox" class="wfs-c-active"' + (c.active_yn === "Y" ? " checked" : "") + '> On</label>' +
            condDelBtn + "</div>";
        }).join("");
        return '<div class="wfs-step-row' + (s.active_yn !== "Y" ? " is-inactive" : "") + (col ? " has-collision" : "") + '" data-idx="' + idx + '">' +
          '<div class="wfs-step-top"><div class="wfs-step-idx"><span class="wfs-step-num-pill">Step ' + E(s.step_no) + "</span><span>" + E(s.step_name || "Untitled") + "</span>" +
            (s.conditions.length ? '<span class="wfs-badge wfs-badge-indigo">' + s.conditions.length + " cond</span>" : "") + (col ? '<span class="wfs-badge wfs-badge-rose">Collision</span>' : "") +
          '</div><div class="wfs-actions">' +
            '<button type="button" class="wfs-btn wfs-btn-xs wfs-s-up"' + (idx === 0 ? " disabled" : "") + '><span class="fa fa-arrow-up"></span></button>' +
            '<button type="button" class="wfs-btn wfs-btn-xs wfs-s-dn"' + (idx === st.steps.length - 1 ? " disabled" : "") + '><span class="fa fa-arrow-down"></span></button>' +
            stepDelBtn + '</div></div>' +
          '<div class="wfs-step-body"><div class="wfs-step-grid">' +
            '<div class="wfs-field"><label class="wfs-label">Step #</label><input type="number" class="wfs-input wfs-s-no" min="1" value="' + E(s.step_no) + '"></div>' +
            '<div class="wfs-field"><label class="wfs-label">Step Name</label><input type="text" class="wfs-input wfs-s-name" value="' + E(s.step_name) + '"></div>' +
            '<div class="wfs-field"><label class="wfs-label">Step Type</label><select class="wfs-select wfs-s-type">' + opts(STYPES, s.step_type) + "</select></div>" +
            '<div class="wfs-field"><label class="wfs-label">Actor Type</label><select class="wfs-select wfs-s-atype">' + opts(ATYPES, s.actor_type) + "</select></div>" +
            '<div class="wfs-field"><label class="wfs-label">Actor</label>' + actorBox(s) + "</div>" +
            '<div class="wfs-field"><label class="wfs-label">Action</label><select class="wfs-select wfs-s-act">' + opts(ACTS, s.action_required) + "</select></div>" +
          '</div><div class="wfs-flags-bar"><div class="wfs-checks">' +
            '<label class="wfs-check"><input type="checkbox" class="wfs-s-rev"' + (s.can_review_yn === "Y" ? " checked" : "") + "> Review</label>" +
            '<label class="wfs-check"><input type="checkbox" class="wfs-s-ret"' + (s.can_return_yn === "Y" ? " checked" : "") + "> Return</label>" +
            '<label class="wfs-check"><input type="checkbox" class="wfs-s-rej"' + (s.can_reject_yn === "Y" ? " checked" : "") + "> Reject</label>" +
            '<label class="wfs-check"><input type="checkbox" class="wfs-s-active"' + (s.active_yn === "Y" ? " checked" : "") + "> Active</label>" +
          '</div></div><div class="wfs-cond-box"><div class="wfs-cond-hd"><span><span class="fa fa-filter"></span> Step Conditions (AND)</span><button type="button" class="wfs-btn wfs-btn-xs wfs-c-add">+ Condition</button></div>' + conds + "</div></div></div>";
      }).join("");
      renderHealth();
    }

    var empT = null;
    function searchEmp(inp, term) {
      var dd = inp.parentNode.querySelector(".wfs-emp-dd"); if (!dd) return;
      clearTimeout(empT);
      empT = setTimeout(function () {
        apex.server.process(cbs.searchEmp, { x01: term || "" }, {
          dataType: "json",
          success: function (r) {
            var arr = (r && r.ok && r.items) ? r.items : [];
            dd.innerHTML = !arr.length ? '<div class="wfs-emp-opt">No active employee found</div>' : arr.map(function (it) {
              return '<div class="wfs-emp-opt" data-id="' + E(it.id) + '" data-code="' + E(it.code) + '" data-label="' + E(it.label) + '"><strong>' + E(it.name) + "</strong> (" + E(it.code) + ")</div>";
            }).join("");
            dd.classList.add("open");
          }
        });
      }, 200);
    }

    function loadWf(id) {
      if (!id) return;
      apex.server.process(cbs.get, { x01: String(id) }, {
        dataType: "json",
        success: function (r) {
          if (!r || !r.ok) { msg("err", (r && r.error_msg) || "Load failed."); return; }
          if (r.is_super_admin !== undefined) st.isSuperAdmin = !!r.is_super_admin;
          st.wf = r.workflow; st.steps = norm(r.steps); st.rules = r.linked_rules || []; st.resv = r.reserved_rule_steps || [];
          renderMeta(); renderSteps();
        },
        error: function (x, ts) { msg("err", "Load error: " + ts); }
      });
    }

    el.sel.innerHTML = (DATA.workflows || []).length ? DATA.workflows.map(function (w) {
      var lbl = "[" + w.type_code + "] " + w.name + " (v" + w.version_no + ") — " + w.scope_summary + " [" + w.effective_status + "]";
      return '<option value="' + w.id + '"' + (st.wf && String(w.id) === String(st.wf.workflow_id) ? " selected" : "") + ">" + E(lbl) + "</option>";
    }).join("") : '<option value="">No workflows configured yet (Page 109)</option>';

    el.sel.onchange = function () { loadWf(el.sel.value); };
    el.save.onclick = function () {
      if (!st.wf) { msg("err", "Select a workflow first."); return; }
      el.save.disabled = true;
      apex.server.process(cbs.save, { f01: apex.server.chunk(JSON.stringify({ workflow_id: st.wf.workflow_id, steps: st.steps })) }, {
        dataType: "json",
        success: function (r) {
          el.save.disabled = false;
          if (!r || !r.ok) { msg("err", (r && r.error_msg) || "Save failed."); return; }
          st.wf = r.workflow; st.steps = norm(r.steps); st.rules = r.linked_rules || []; st.resv = r.reserved_rule_steps || [];
          renderMeta(); renderSteps(); msg("ok", r.message || "Saved.");
        },
        error: function (x, ts) { el.save.disabled = false; msg("err", "Save failed: " + ts); }
      });
    };

    g("wfs-btn-add-step").onclick = function () {
      var m = 0; st.steps.forEach(function (s) { if (Number(s.step_no) > m) m = Number(s.step_no); });
      st.steps.push({ step_id: null, step_no: m === 0 ? 10 : Math.ceil((m + 1) / 10) * 10, step_name: "", step_type: "RECOMMEND", actor_type: "ROLE", actor_id: "", actor_label: "", action_required: "RECOMMEND", mandatory_yn: "Y", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y", conditions: [] });
      renderSteps();
    };
    g("wfs-btn-renumber").onclick = function () { st.steps.forEach(function (s, i) { s.step_no = (i + 1) * 10; }); renderSteps(); };
    g("wfs-btn-tpl-std").onclick = function () {
      var go = function () { st.steps = norm([{ step_no: 10, step_name: "Department Review", step_type: "RECOMMEND", actor_type: "DEPT_HEAD", action_required: "RECOMMEND" }, { step_no: 20, step_name: "Executive Review", step_type: "RECOMMEND", actor_type: "CONCERNED_ED", action_required: "RECOMMEND" }, { step_no: 30, step_name: "Final Approval", step_type: "FINAL_APPROVAL", actor_type: "ROLE", actor_id: "MANAGING_DIRECTOR", action_required: "APPROVE" }]); renderSteps(); };
      if (st.steps.length) apex.message.confirm("Replace with Standard template (Dept Head -> Concerned ED -> MD)?", function (ok) { if (ok) go(); }); else go();
    };
    g("wfs-btn-tpl-pur").onclick = function () {
      var go = function () { st.steps = norm([{ step_no: 10, step_name: "Department Review", step_type: "RECOMMEND", actor_type: "DEPT_HEAD", action_required: "RECOMMEND" }, { step_no: 20, step_name: "Item Expert Review", step_type: "REVIEW", actor_type: "ITEM_EXPERT", action_required: "RECOMMEND" }]); renderSteps(); };
      if (st.steps.length) apex.message.confirm("Replace with Procurement fixed template (Dept Head -> Item Expert)?", function (ok) { if (ok) go(); }); else go();
    };

    el.list.addEventListener("input", function (ev) {
      var row = ev.target.closest(".wfs-step-row"); if (!row) return;
      var s = st.steps[Number(row.getAttribute("data-idx"))]; if (!s) return;
      if (ev.target.classList.contains("wfs-s-no")) { s.step_no = ev.target.value; renderHealth(); }
      else if (ev.target.classList.contains("wfs-s-name")) { s.step_name = ev.target.value; renderHealth(); }
      else if (ev.target.classList.contains("wfs-s-emp-search")) { s.actor_id = ""; s.actor_emp_id = null; s.actor_label = ev.target.value; searchEmp(ev.target, ev.target.value); }
      else if (ev.target.classList.contains("wfs-c-v1")) { s.conditions[Number(ev.target.closest(".wfs-cond-row").getAttribute("data-cidx"))].value1 = ev.target.value; renderHealth(); }
      else if (ev.target.classList.contains("wfs-c-v2")) { s.conditions[Number(ev.target.closest(".wfs-cond-row").getAttribute("data-cidx"))].value2 = ev.target.value; renderHealth(); }
    });
    el.list.addEventListener("focusin", function (ev) { if (ev.target.classList.contains("wfs-s-emp-search")) searchEmp(ev.target, ev.target.value); });
    el.list.addEventListener("change", function (ev) {
      var row = ev.target.closest(".wfs-step-row"); if (!row) return;
      var s = st.steps[Number(row.getAttribute("data-idx"))]; if (!s) return;
      var cl = ev.target.classList;
      if (cl.contains("wfs-s-type")) s.step_type = ev.target.value;
      else if (cl.contains("wfs-s-atype")) { s.actor_type = ev.target.value; s.actor_id = ""; s.actor_emp_id = null; s.actor_label = ""; renderSteps(); }
      else if (cl.contains("wfs-s-aid")) { s.actor_id = ev.target.value; renderHealth(); }
      else if (cl.contains("wfs-s-act")) s.action_required = ev.target.value;
      else if (cl.contains("wfs-s-rev")) s.can_review_yn = ev.target.checked ? "Y" : "N";
      else if (cl.contains("wfs-s-ret")) s.can_return_yn = ev.target.checked ? "Y" : "N";
      else if (cl.contains("wfs-s-rej")) s.can_reject_yn = ev.target.checked ? "Y" : "N";
      else if (cl.contains("wfs-s-active")) { s.active_yn = ev.target.checked ? "Y" : "N"; renderSteps(); }
      else if (cl.contains("wfs-c-field")) s.conditions[Number(ev.target.closest(".wfs-cond-row").getAttribute("data-cidx"))].field_name = ev.target.value;
      else if (cl.contains("wfs-c-op")) { s.conditions[Number(ev.target.closest(".wfs-cond-row").getAttribute("data-cidx"))].operator_code = ev.target.value; renderSteps(); }
      else if (cl.contains("wfs-c-active")) s.conditions[Number(ev.target.closest(".wfs-cond-row").getAttribute("data-cidx"))].active_yn = ev.target.checked ? "Y" : "N";
    });
    el.list.addEventListener("click", function (ev) {
      var opt = ev.target.closest(".wfs-emp-opt");
      if (opt && (opt.getAttribute("data-id") || opt.getAttribute("data-code"))) {
        var sE = st.steps[Number(opt.closest(".wfs-step-row").getAttribute("data-idx"))];
        sE.actor_id = opt.getAttribute("data-id") || opt.getAttribute("data-code");
        sE.actor_emp_id = opt.getAttribute("data-id") ? Number(opt.getAttribute("data-id")) : null;
        sE.actor_label = opt.getAttribute("data-label"); renderSteps(); return;
      }
      var row = ev.target.closest(".wfs-step-row"); if (!row) return;
      var i = Number(row.getAttribute("data-idx")), s = st.steps[i];
      if (ev.target.closest(".wfs-s-up") && i > 0) { var t = s.step_no; s.step_no = st.steps[i - 1].step_no; st.steps[i - 1].step_no = t; st.steps[i] = st.steps[i - 1]; st.steps[i - 1] = s; renderSteps(); }
      else if (ev.target.closest(".wfs-s-dn") && i < st.steps.length - 1) { var t2 = s.step_no; s.step_no = st.steps[i + 1].step_no; st.steps[i + 1].step_no = t2; st.steps[i] = st.steps[i + 1]; st.steps[i + 1] = s; renderSteps(); }
      else if (ev.target.closest(".wfs-s-del")) {
        if (s.step_id != null && st.wf) {
          apex.message.confirm('Permanently delete workflow step "' + (s.step_name || ("Step " + s.step_no)) + '"? Allowed only when no document route transactions reference it.', function (ok) {
            if (!ok) return;
            apex.server.process(cbs.deleteStep || "DELETE_WORKFLOW_STEP", { x01: String(s.step_id), x02: String(st.wf.workflow_id) }, {
              dataType: "json",
              success: function (r) {
                if (!r || !r.ok) { msg("err", (r && r.error_msg) || "Delete failed."); return; }
                if (r.is_super_admin !== undefined) st.isSuperAdmin = !!r.is_super_admin;
                st.wf = r.workflow || st.wf; st.steps = norm(r.steps); st.rules = r.linked_rules || st.rules; st.resv = r.reserved_rule_steps || st.resv;
                renderMeta(); renderSteps(); msg("ok", r.message || "Step deleted.");
              },
              error: function (x, ts) { msg("err", "Delete failed: " + ts); }
            });
          });
        } else {
          st.steps.splice(i, 1); renderSteps();
        }
      }
      else if (ev.target.closest(".wfs-c-add")) { s.conditions.push({ condition_id: null, field_name: "LOCATION_ID", operator_code: "=", value1: "", value2: "", active_yn: "Y" }); renderSteps(); }
      else if (ev.target.closest(".wfs-c-del")) { s.conditions.splice(Number(ev.target.closest(".wfs-cond-row").getAttribute("data-cidx")), 1); renderSteps(); }
    });
    document.addEventListener("click", function (ev) { if (!ev.target.closest(".wfs-emp-wrap")) [].forEach.call(root.querySelectorAll(".wfs-emp-dd.open"), function (d) { d.classList.remove("open"); }); });

    var hm = /wf=(\d+)/.exec(window.location.hash || "");
    if (hm && (!st.wf || String(st.wf.workflow_id) !== hm[1])) { el.sel.value = hm[1]; loadWf(hm[1]); }
    else { st.steps = norm(DATA.steps); renderMeta(); renderSteps(); }
  }
  return { init: init };
})();
