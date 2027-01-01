/* Page 108 - Approval Policy Studio (Oracle APEX 21.2 - Compact, safe inline or Static File) */
window.DFApprovalPolicyEditor = (function () {
  "use strict";
  var done = false;
  var ATYPES = [["ROLE","Role"],["CONCERNED_ED","Concerned ED"],["EMPLOYEE","Specific Employee"],["DEPT_HEAD","Department Head"],["ITEM_EXPERT","Item Expert"],["DOCUMENT_CREATOR","Document Creator"]];
  var ACTS = ["APPROVE","RECOMMEND","FORWARD"];
  var E = function (v) { return apex.util.escapeHTML(v == null ? "" : String(v)); };
  var N = function (v) { return (v == null || String(v).trim() === "") ? null : (isNaN(Number(v)) ? null : Number(v)); };
  var fmt = function (n) { if (n == null || n === "") return "Unlimited"; var x = Number(n); return isNaN(x) ? String(n) : x.toLocaleString(undefined, { maximumFractionDigits: 2 }); };

  function ajaxErr(x, ts, e) {
    var m = (e && String(e) !== "APEX") ? String(e) : ts;
    if (x && x.responseText) { try { var j = JSON.parse(x.responseText); m = j.error_msg || j.error || m; } catch (ig) {} }
    return m || "Unexpected server error.";
  }

  function init() {
    if (done) return;
    var root = document.getElementById("df-ap-root");
    var initNode = document.getElementById("df-ap-init-data");
    if (!root || root.getAttribute("data-page") !== "108" || !initNode) return;
    done = true;

    var DATA = JSON.parse(initNode.textContent || "{}");
    var g = function (id) { return document.getElementById(id); };
    var el = {
      hd: g("ap-editor-heading"), alert: g("ap-editor-alert"), health: g("ap-ladder-health"), spec: g("ap-spec-pill"),
      fixed: g("ap-fixed-steps-box"), list: g("ap-step-list"), simSt: g("ap-sim-status"), simLn: g("ap-sim-timeline"),
      name: g("f-rule-name"), type: g("f-type-id"), wf: g("f-workflow-id"), min: g("f-min-amount"), max: g("f-max-amount"),
      prio: g("f-priority-no"), from: g("f-effective-from"), to: g("f-effective-to"), co: g("f-company-id"),
      loc: g("f-location-id"), unit: g("f-unit-id"), cat: g("f-category-id"), item: g("f-item-id"),
      act: g("f-active-yn"), actL: g("f-active-label"), test: g("f-test-amount"), save: g("ap-btn-save"), del: g("ap-btn-delete")
    };

    var st = {
      isSuperAdmin: !!DATA.is_super_admin,
      ruleId: (DATA.rule && DATA.rule.rule_id) || null,
      steps: (DATA.steps || []).map(function (s) {
        return { rule_step_id: s.rule_step_id || null, step_no: s.step_no, step_name: s.step_name || "", actor_type: s.actor_type || "ROLE", actor_id: s.actor_id || "", actor_label: s.actor_label || "", action_required: s.action_required || "APPROVE", approval_limit: s.approval_limit == null ? "" : String(s.approval_limit), can_review_yn: s.can_review_yn || "Y", can_return_yn: s.can_return_yn || "Y", can_reject_yn: s.can_reject_yn || "Y", active_yn: s.active_yn || "Y", tx_usage_count: s.tx_usage_count || 0, can_delete_yn: s.can_delete_yn || "Y" };
      })
    };

    function msg(kind, txt) {
      if (!txt) { el.alert.className = "ap-alert"; el.alert.innerHTML = ""; return; }
      el.alert.className = "ap-alert show " + (kind === "ok" ? "ap-alert-ok" : "ap-alert-err");
      el.alert.innerHTML = '<span class="fa ' + (kind === "ok" ? "fa-check-circle" : "fa-exclamation-triangle") + '"></span><span>' + E(txt) + "</span>";
      el.alert.scrollIntoView({ behavior: "smooth", block: "nearest" });
    }
    function fill(selEl, items, ph, cur, lFn, vFn) {
      selEl.innerHTML = '<option value="">' + E(ph) + "</option>" + (items || []).map(function (it) {
        var v = String(vFn(it));
        return '<option value="' + E(v) + '"' + (cur != null && String(cur) === v ? " selected" : "") + ">" + E(lFn(it)) + "</option>";
      }).join("");
    }
    function curWf() { var id = Number(el.wf.value); for (var i = 0; i < (DATA.workflows || []).length; i++) if (DATA.workflows[i].id === id) return DATA.workflows[i]; return null; }

    function popWfs(selWfId) {
      var tid = Number(el.type.value);
      var arr = (DATA.workflows || []).filter(function (w) { return w.type_id === tid; });
      fill(el.wf, arr, arr.length ? "Select Workflow..." : "No active workflows for this type", selWfId, function (w) { return w.name + " (" + w.code + ", v" + w.version_no + ")"; }, function (w) { return w.id; });
      renderFixed(); evalAll();
    }
    function popItems(selItemId) {
      var cid = el.cat.value ? Number(el.cat.value) : null;
      var arr = (DATA.items || []).filter(function (it) { return !cid || it.category_id === cid || (selItemId && it.id === Number(selItemId)); });
      fill(el.item, arr, "All Items (No item restriction)", selItemId, function (it) { return it.name + " (" + it.code + ")"; }, function (it) { return it.id; });
      updSpec();
    }
    function renderFixed() {
      var w = curWf();
      if (!w || !w.fixed_steps || !w.fixed_steps.length) { el.fixed.style.display = "none"; el.fixed.innerHTML = ""; return; }
      el.fixed.innerHTML = '<div class="ap-fixed-title"><span class="fa fa-sitemap"></span> Fixed Workflow Steps Running Before Approval Ladder</div><div style="display:flex;flex-wrap:wrap;align-items:center;gap:6px;">' +
        w.fixed_steps.map(function (fs) { return '<span class="ap-ladder-chip"><strong>#' + E(fs.step_no) + "</strong> " + E(fs.step_name) + ' <span style="color:#0369a1;font-size:11px;">(' + E(fs.actor_label) + ")</span></span>"; }).join('<span class="ap-ladder-arrow fa fa-arrow-right"></span>') + "</div>";
      el.fixed.style.display = "block";
    }
    function updSpec() {
      var f = { item: !!el.item.value, cat: !!el.cat.value, co: !!el.co.value, loc: !!el.loc.value, unit: !!el.unit.value };
      var sc = (f.item ? 16 : 0) + (f.cat ? 8 : 0) + (f.co ? 4 : 0) + (f.loc ? 2 : 0) + (f.unit ? 1 : 0);
      el.spec.textContent = "Specificity " + sc + " / 31";
      [].forEach.call(root.querySelectorAll("#ap-spec-chips .ap-spec-chip"), function (c) { c.classList.toggle("on", !!f[c.getAttribute("data-w")]); });
    }
    function actorLbl(s) {
      if (s.actor_type === "ROLE") { for (var i = 0; i < (DATA.roles || []).length; i++) if (DATA.roles[i].code === s.actor_id) return DATA.roles[i].name + " (" + DATA.roles[i].code + ")"; return s.actor_id || "Select Role"; }
      if (s.actor_type === "EMPLOYEE") return s.actor_label || s.actor_id || "Select Employee";
      return { DEPT_HEAD: "Department Head", ITEM_EXPERT: "Item Expert", CONCERNED_ED: "Concerned ED", DOCUMENT_CREATOR: "Document Creator" }[s.actor_type] || s.actor_type;
    }
    function nextStepNo() {
      var m = 30, w = curWf();
      if (w && w.fixed_steps) w.fixed_steps.forEach(function (fs) { if (Number(fs.step_no) > m) m = Number(fs.step_no); });
      st.steps.forEach(function (s) { if (Number(s.step_no) > m) m = Number(s.step_no); });
      return Math.ceil((m + 1) / 10) * 10;
    }

    function renderSteps() {
      if (!st.steps.length) {
        el.list.innerHTML = '<div class="ap-empty" style="padding:26px 16px;"><span class="fa fa-list-ol" style="font-size:24px;color:#94a3b8;"></span><h3>No approval steps yet</h3><p>Click <strong>Standard Ladder</strong> or <strong>Add Step</strong> to build cumulative approval tiers.</p></div>';
        evalAll(); return;
      }
      el.list.innerHTML = st.steps.map(function (s, i) {
        var unlim = s.approval_limit === "" || s.approval_limit == null;
        var aHtml = s.actor_type === "ROLE"
          ? '<select class="ap-select ap-select-sm ap-s-aid"><option value="">Select Role...</option>' + (DATA.roles || []).map(function (r) { return '<option value="' + E(r.code) + '"' + (s.actor_id === r.code ? " selected" : "") + ">" + E(r.name + " (" + r.code + ")") + "</option>"; }).join("") + "</select>"
          : (s.actor_type === "EMPLOYEE"
            ? '<div class="ap-emp-picker"><input type="text" class="ap-input ap-input-sm ap-s-emp-search" placeholder="Search employee..." value="' + E(s.actor_label || s.actor_id) + '" autocomplete="off"><div class="ap-emp-results"></div></div>'
            : '<div class="ap-auto-actor"><span class="fa fa-magic"></span> Auto-resolved</div>');
        var isSaved = s.rule_step_id != null;
        var canDelRow = !isSaved || (st.isSuperAdmin && s.can_delete_yn !== "N");
        var delBtn = (!isSaved || st.isSuperAdmin)
          ? '<button type="button" class="ap-btn ap-btn-icon ap-btn-danger-soft ap-s-del"' + (canDelRow ? "" : ' disabled title="Cannot delete: used in ' + E(s.tx_usage_count || 1) + ' route transaction(s)"') + '><span class="fa fa-trash-o"></span></button>'
          : "";
        return '<div class="ap-step-row' + (s.active_yn === "N" ? " inactive" : "") + '" data-idx="' + i + '"><div class="ap-step-top">' +
          '<div class="ap-field"><label class="ap-label">Step #</label><input type="number" class="ap-input ap-input-sm ap-s-no" min="1" value="' + E(s.step_no) + '"></div>' +
          '<div class="ap-field"><label class="ap-label">Authority Step Name</label><input type="text" class="ap-input ap-input-sm ap-s-name" maxlength="150" value="' + E(s.step_name) + '"></div>' +
          '<div class="ap-field"><label class="ap-label">Actor Type</label><select class="ap-select ap-select-sm ap-s-atype">' + ATYPES.map(function (a) { return '<option value="' + a[0] + '"' + (s.actor_type === a[0] ? " selected" : "") + ">" + a[1] + "</option>"; }).join("") + "</select></div>" +
          '<div class="ap-field"><label class="ap-label">Actor</label>' + aHtml + "</div>" +
          '<div class="ap-field"><label class="ap-label">Action</label><select class="ap-select ap-select-sm ap-s-act">' + ACTS.map(function (a) { return '<option value="' + a + '"' + (s.action_required === a ? " selected" : "") + ">" + a + "</option>"; }).join("") + "</select></div>" +
          '<div class="ap-field"><label class="ap-label">Ceiling (BDT)</label><input type="number" class="ap-input ap-input-sm ap-s-limit" min="0" step="any" placeholder="Unlimited" value="' + E(unlim ? "" : s.approval_limit) + '"' + (unlim ? " disabled" : "") + "></div>" +
          '<div style="display:flex;gap:4px;"><button type="button" class="ap-btn ap-btn-icon ap-s-up"' + (i === 0 ? " disabled" : "") + '><span class="fa fa-arrow-up"></span></button><button type="button" class="ap-btn ap-btn-icon ap-s-dn"' + (i === st.steps.length - 1 ? " disabled" : "") + '><span class="fa fa-arrow-down"></span></button>' + delBtn + '</div>' +
        '</div><div class="ap-step-bottom"><div class="ap-step-flags">' +
          '<label class="ap-flag-chk"><input type="checkbox" class="ap-s-unlim"' + (unlim ? " checked" : "") + "> Unlimited Final</label>" +
          '<label class="ap-flag-chk"><input type="checkbox" class="ap-s-rev"' + (s.can_review_yn === "Y" ? " checked" : "") + "> Review</label>" +
          '<label class="ap-flag-chk"><input type="checkbox" class="ap-s-ret"' + (s.can_return_yn === "Y" ? " checked" : "") + "> Return</label>" +
          '<label class="ap-flag-chk"><input type="checkbox" class="ap-s-rej"' + (s.can_reject_yn === "Y" ? " checked" : "") + "> Reject</label>" +
          '<label class="ap-flag-chk"><input type="checkbox" class="ap-s-active"' + (s.active_yn === "Y" ? " checked" : "") + "> Active</label>" +
        '</div><span style="font-size:11.5px;color:#64748b;">' + (unlim ? '<strong style="color:#059669;">Covers all higher amounts</strong>' : "Stops at <= " + fmt(s.approval_limit)) + "</span></div></div>";
      }).join("");
      evalAll();
    }

    function evalAll() {
      var iss = [], w = curWf(), fixedNos = {}, seen = {};
      if (w && w.fixed_steps) w.fixed_steps.forEach(function (fs) { fixedNos[Number(fs.step_no)] = true; });
      var actSteps = st.steps.filter(function (s) { return s.active_yn === "Y"; }).slice().sort(function (a, b) { return Number(a.step_no) - Number(b.step_no); });
      st.steps.forEach(function (s) {
        var sn = Number(s.step_no);
        if (!sn || sn < 1) iss.push("Every step requires a positive Step #.");
        else if (seen[sn]) iss.push("Duplicate Step #" + sn + ".");
        else seen[sn] = true;
        if (s.active_yn === "Y" && fixedNos[sn]) iss.push("Step #" + sn + " collides with a fixed workflow step.");
        if ((s.actor_type === "ROLE" || s.actor_type === "EMPLOYEE") && !s.actor_id) iss.push("Step #" + (s.step_no || "?") + " requires selecting a " + s.actor_type.toLowerCase() + ".");
      });
      actSteps.forEach(function (cur, j) {
        var lim = cur.approval_limit === "" || cur.approval_limit == null ? null : Number(cur.approval_limit);
        if (lim === null && j < actSteps.length - 1) iss.push("Only the final active step may be Unlimited (Step #" + cur.step_no + ").");
        if (j > 0) {
          var prev = actSteps[j - 1].approval_limit === "" || actSteps[j - 1].approval_limit == null ? null : Number(actSteps[j - 1].approval_limit);
          if (prev !== null && lim !== null && lim <= prev) iss.push("Step #" + cur.step_no + " ceiling (" + fmt(lim) + ") must exceed previous (" + fmt(prev) + ").");
        }
      });
      var maxRule = el.max.value !== "" ? Number(el.max.value) : null, minRule = el.min.value !== "" ? Number(el.min.value) : 0;
      if (el.act.checked && !actSteps.length) iss.push("Active policy requires at least one active step.");
      if (actSteps.length) {
        var lastLim = actSteps[actSteps.length - 1].approval_limit === "" ? null : Number(actSteps[actSteps.length - 1].approval_limit);
        if (maxRule === null && lastLim !== null) iss.push("Open-ended policy (blank Max Amount) requires an Unlimited final step.");
        if (maxRule !== null && lastLim !== null && lastLim < maxRule) iss.push("Final ceiling (" + fmt(lastLim) + ") must cover Max Amount (" + fmt(maxRule) + ").");
      }
      if (!iss.length) { el.health.className = "ap-alert show ap-alert-ok"; el.health.innerHTML = '<span class="fa fa-check-circle"></span><span>Cumulative ladder is valid and ready to save.</span>'; }
      else { el.health.className = "ap-alert show ap-alert-warn"; el.health.innerHTML = '<span class="fa fa-exclamation-triangle"></span><span>' + E(iss[0]) + (iss.length > 1 ? " (+" + (iss.length - 1) + " more)" : "") + "</span>"; }

      // Live Route Simulator
      var amt = Number(el.test.value) || 0;
      if (amt < minRule || (maxRule !== null && amt > maxRule)) {
        el.simSt.innerHTML = '<span class="ap-badge ap-badge-future">Outside Policy Range (' + fmt(minRule) + " - " + fmt(maxRule) + ")</span>";
        el.simLn.innerHTML = ""; return;
      }
      var cutIdx = -1;
      for (var k = 0; k < actSteps.length; k++) {
        var cl = actSteps[k].approval_limit === "" ? null : Number(actSteps[k].approval_limit);
        if (cl === null || amt <= cl) { cutIdx = k; break; }
      }
      var inc = cutIdx === -1 ? actSteps : actSteps.slice(0, cutIdx + 1);
      var tl = "";
      if (w && w.fixed_steps) w.fixed_steps.forEach(function (fs) {
        tl += '<div class="ap-tl-item ap-tl-fixed"><span class="ap-tl-dot"></span><div class="ap-tl-body"><strong>#' + E(fs.step_no) + " " + E(fs.step_name) + '</strong><div class="ap-help">' + E(fs.actor_label) + " &middot; Fixed (" + E(fs.action_required) + ")</div></div></div>";
      });
      inc.forEach(function (s, idx) {
        var fin = idx === inc.length - 1;
        tl += '<div class="ap-tl-item' + (fin ? " ap-tl-final" : "") + '"><span class="ap-tl-dot"></span><div class="ap-tl-body"><strong>#' + E(s.step_no) + " " + E(s.step_name || "Authority") + (fin ? ' <span class="ap-badge ap-badge-current">Final</span>' : "") + '</strong><div class="ap-help">' + E(actorLbl(s)) + " &middot; " + (s.approval_limit === "" ? "Unlimited" : "Up to " + fmt(s.approval_limit)) + "</div></div></div>";
      });
      el.simSt.innerHTML = inc.length ? '<span class="ap-badge ap-badge-current">' + inc.length + " authority tier(s) for " + fmt(amt) + " BDT</span>" : '<span class="ap-badge ap-badge-slate">Add steps to preview route</span>';
      el.simLn.innerHTML = tl;
    }

    var empT = null;
    function showEmpDd(inp, q) {
      var box = inp.parentNode.querySelector(".ap-emp-results"); if (!box) return;
      var draw = function (list) {
        box.innerHTML = !list.length ? '<div style="padding:8px;font-size:12px;color:#64748b;">No active employees</div>' : list.map(function (e) {
          return '<div class="ap-emp-opt" data-id="' + E(e.id) + '" data-code="' + E(e.code) + '" data-label="' + E(e.name + " (" + e.code + ")") + '"><span>' + E(e.name) + "</span><strong>" + E(e.code) + "</strong></div>";
        }).join("");
        box.classList.add("open");
      };
      q = (q || "").trim();
      if (q.length < 2) { draw((DATA.employees || []).filter(function (e) { return !q || (e.name + " " + e.code).toLowerCase().indexOf(q.toLowerCase()) !== -1; }).slice(0, 20)); return; }
      clearTimeout(empT);
      empT = setTimeout(function () { apex.server.process("SEARCH_EMPLOYEES", { x01: q }, { dataType: "json", success: function (r) { if (r && r.ok && r.items) draw(r.items); } }); }, 200);
    }

    // Init LOVs (+ #wf=<id> pre-selection when opened from Page 109/111)
    var initType = DATA.rule.type_id, initWf = DATA.rule.workflow_id;
    var hm = /wf=(\d+)/.exec(window.location.hash || "");
    if (!st.ruleId && hm) {
      var wMatch = (DATA.workflows || []).filter(function (w) { return String(w.id) === hm[1]; })[0];
      if (wMatch) { initType = wMatch.type_id; initWf = wMatch.id; }
    }
    fill(el.type, DATA.doc_types, "Select Document Type...", initType, function (d) { return d.name + " (" + d.code + ")"; }, function (d) { return d.id; });
    fill(el.co, DATA.companies, "All Companies", DATA.rule.company_id, function (x) { return x.label; }, function (x) { return x.id; });
    fill(el.loc, DATA.locations, "All Locations", DATA.rule.location_id, function (x) { return x.label; }, function (x) { return x.id; });
    fill(el.unit, DATA.units, "All Units / Branches", DATA.rule.unit_id, function (x) { return x.label; }, function (x) { return x.id; });
    fill(el.cat, DATA.categories, "All Item Categories", DATA.rule.item_category_id, function (x) { return x.label; }, function (x) { return x.id; });
    popWfs(initWf); popItems(DATA.rule.item_id); updSpec(); renderSteps();

    el.name.oninput = function () { el.hd.textContent = el.name.value.trim() || (st.ruleId ? "Edit Approval Policy" : "Create Approval Policy"); };
    el.type.onchange = function () { popWfs(null); };
    el.wf.onchange = function () { renderFixed(); evalAll(); };
    el.cat.onchange = function () { popItems(null); };
    [el.item, el.co, el.loc, el.unit].forEach(function (x) { x.onchange = updSpec; });
    [el.min, el.max, el.test].forEach(function (x) { x.oninput = evalAll; });
    el.act.onchange = function () { el.actL.textContent = el.act.checked ? "Active" : "Inactive (Draft)"; evalAll(); };
    g("ap-toggle-scope").onclick = function () { var b = g("ap-scope-body"), h = b.style.display === "none"; b.style.display = h ? "block" : "none"; this.textContent = h ? "Collapse" : "Expand"; };
    g("ap-sim-presets").onclick = function (ev) { var b = ev.target.closest(".ap-preset-btn"); if (!b) return; [].forEach.call(root.querySelectorAll(".ap-preset-btn"), function (x) { x.classList.toggle("active", x === b); }); el.test.value = b.getAttribute("data-amt"); evalAll(); };

    g("ap-btn-add-step").onclick = function () {
      var uIdx = -1;
      for (var i = st.steps.length - 1; i >= 0; i--) if (st.steps[i].active_yn === "Y" && (st.steps[i].approval_limit === "" || st.steps[i].approval_limit == null)) { uIdx = i; break; }
      var row = { rule_step_id: null, step_no: nextStepNo(), step_name: "", actor_type: "ROLE", actor_id: "", actor_label: "", action_required: "APPROVE", approval_limit: "", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" };
      if (uIdx !== -1) {
        var prev = uIdx > 0 ? Number(st.steps[uIdx - 1].approval_limit || 0) : 0;
        row.approval_limit = String(prev > 0 ? prev * 2 : 50000);
        st.steps.splice(uIdx, 0, row);
        var base = 40, w = curWf(); if (w && w.fixed_steps) w.fixed_steps.forEach(function (fs) { if (Number(fs.step_no) >= base) base = Math.ceil((Number(fs.step_no) + 1) / 10) * 10; });
        st.steps.forEach(function (s, k) { s.step_no = base + k * 10; });
      } else st.steps.push(row);
      renderSteps();
    };
    g("ap-btn-renumber").onclick = function () {
      var base = 40, w = curWf(); if (w && w.fixed_steps) w.fixed_steps.forEach(function (fs) { if (Number(fs.step_no) >= base) base = Math.ceil((Number(fs.step_no) + 1) / 10) * 10; });
      st.steps.forEach(function (s, k) { s.step_no = base + k * 10; }); renderSteps();
    };
    g("ap-btn-template").onclick = function () {
      var go = function () {
        st.steps = [
          { rule_step_id: null, step_no: 40, step_name: "Head of Purchase Dept. (HPD)", actor_type: "ROLE", actor_id: "PURCHASE_HEAD", actor_label: "", action_required: "APPROVE", approval_limit: "10000", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" },
          { rule_step_id: null, step_no: 50, step_name: "Concerned ED", actor_type: "CONCERNED_ED", actor_id: "", actor_label: "", action_required: "APPROVE", approval_limit: "50000", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" },
          { rule_step_id: null, step_no: 60, step_name: "Finance Director (FD)", actor_type: "ROLE", actor_id: "CFO", actor_label: "", action_required: "APPROVE", approval_limit: "200000", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" },
          { rule_step_id: null, step_no: 70, step_name: "Managing Director (MD)", actor_type: "ROLE", actor_id: "MANAGING_DIRECTOR", actor_label: "", action_required: "APPROVE", approval_limit: "", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" }
        ];
        renderSteps();
      };
      if (st.steps.length) apex.message.confirm("Replace ladder with Standard 4-Tier Pre-Procurement Ladder (10k / 50k / 200k / Unlimited)?", function (ok) { if (ok) go(); }); else go();
    };

    el.list.addEventListener("input", function (ev) {
      var row = ev.target.closest(".ap-step-row"); if (!row) return;
      var s = st.steps[Number(row.getAttribute("data-idx"))]; if (!s) return;
      if (ev.target.classList.contains("ap-s-no")) { s.step_no = ev.target.value; evalAll(); }
      else if (ev.target.classList.contains("ap-s-name")) { s.step_name = ev.target.value; evalAll(); }
      else if (ev.target.classList.contains("ap-s-limit")) { s.approval_limit = ev.target.value; evalAll(); }
      else if (ev.target.classList.contains("ap-s-emp-search")) { s.actor_id = ""; s.actor_label = ev.target.value; showEmpDd(ev.target, ev.target.value); }
    });
    el.list.addEventListener("focusin", function (ev) { if (ev.target.classList.contains("ap-s-emp-search")) showEmpDd(ev.target, ev.target.value); });
    el.list.addEventListener("change", function (ev) {
      var row = ev.target.closest(".ap-step-row"); if (!row) return;
      var i = Number(row.getAttribute("data-idx")), s = st.steps[i], cl = ev.target.classList;
      if (cl.contains("ap-s-atype")) { s.actor_type = ev.target.value; s.actor_id = ""; s.actor_label = ""; renderSteps(); }
      else if (cl.contains("ap-s-aid")) { s.actor_id = ev.target.value; evalAll(); }
      else if (cl.contains("ap-s-act")) { s.action_required = ev.target.value; evalAll(); }
      else if (cl.contains("ap-s-unlim")) { s.approval_limit = ev.target.checked ? "" : String(i > 0 && Number(st.steps[i - 1].approval_limit) > 0 ? Number(st.steps[i - 1].approval_limit) * 2 : 10000); renderSteps(); }
      else if (cl.contains("ap-s-rev")) s.can_review_yn = ev.target.checked ? "Y" : "N";
      else if (cl.contains("ap-s-ret")) s.can_return_yn = ev.target.checked ? "Y" : "N";
      else if (cl.contains("ap-s-rej")) s.can_reject_yn = ev.target.checked ? "Y" : "N";
      else if (cl.contains("ap-s-active")) { s.active_yn = ev.target.checked ? "Y" : "N"; renderSteps(); }
    });
    el.list.addEventListener("click", function (ev) {
      var opt = ev.target.closest(".ap-emp-opt");
      if (opt) { var sE = st.steps[Number(opt.closest(".ap-step-row").getAttribute("data-idx"))]; sE.actor_id = opt.getAttribute("data-id") || opt.getAttribute("data-code"); sE.actor_label = opt.getAttribute("data-label"); renderSteps(); return; }
      var row = ev.target.closest(".ap-step-row"); if (!row) return;
      var i = Number(row.getAttribute("data-idx"));
      if (ev.target.closest(".ap-s-up") && i > 0) { var t = st.steps[i].step_no; st.steps[i].step_no = st.steps[i - 1].step_no; st.steps[i - 1].step_no = t; var sw = st.steps[i]; st.steps[i] = st.steps[i - 1]; st.steps[i - 1] = sw; renderSteps(); }
      else if (ev.target.closest(".ap-s-dn") && i < st.steps.length - 1) { var t2 = st.steps[i].step_no; st.steps[i].step_no = st.steps[i + 1].step_no; st.steps[i + 1].step_no = t2; var sw2 = st.steps[i]; st.steps[i] = st.steps[i + 1]; st.steps[i + 1] = sw2; renderSteps(); }
      else if (ev.target.closest(".ap-s-del")) { st.steps.splice(i, 1); renderSteps(); }
    });
    document.addEventListener("click", function (ev) { if (!ev.target.closest(".ap-emp-picker")) [].forEach.call(root.querySelectorAll(".ap-emp-results.open"), function (b) { b.classList.remove("open"); }); });

    if (el.del) {
      el.del.onclick = function () {
        if (!st.ruleId) return;
        apex.message.confirm('Permanently delete this approval policy? Allowed only when no document route transactions reference it.', function (ok) {
          if (!ok) return;
          el.del.disabled = true;
          apex.server.process("DELETE_RULE", { x01: String(st.ruleId) }, {
            dataType: "json",
            success: function (r) {
              if (r && r.ok) { window.location.href = r.list_url || DATA.list_url || "#"; }
              else { el.del.disabled = false; msg("err", (r && (r.error_msg || r.error)) || "Delete failed."); }
            },
            error: function (x, ts, e) { el.del.disabled = false; msg("err", "Delete failed: " + ajaxErr(x, ts, e)); }
          });
        });
      };
    }

    el.save.onclick = function () {
      msg("", "");
      if (!el.name.value.trim()) { msg("err", "Policy Name is required."); el.name.focus(); return; }
      if (!el.wf.value) { msg("err", "Please select both Document Type and Workflow."); el.wf.focus(); return; }
      var p = {
        rule_id: N(st.ruleId), workflow_id: N(el.wf.value), rule_name: el.name.value.trim(),
        company_id: N(el.co.value), unit_id: N(el.unit.value), location_id: N(el.loc.value),
        item_category_id: N(el.cat.value), item_id: N(el.item.value),
        min_amount: N(el.min.value), max_amount: N(el.max.value), priority_no: N(el.prio.value),
        effective_from: el.from.value, effective_to: el.to.value || null, active_yn: el.act.checked ? "Y" : "N",
        steps: st.steps.map(function (s) {
          return { rule_step_id: N(s.rule_step_id), step_no: N(s.step_no), step_name: (s.step_name || "").trim(), actor_type: s.actor_type, actor_id: (s.actor_type === "ROLE" || s.actor_type === "EMPLOYEE") ? (s.actor_id || null) : null, actor_emp_id: s.actor_type === "EMPLOYEE" ? N(s.actor_id) : null, action_required: s.action_required, approval_limit: N(s.approval_limit), can_review_yn: s.can_review_yn, can_return_yn: s.can_return_yn, can_reject_yn: s.can_reject_yn, active_yn: s.active_yn };
        })
      };
      var chunks = apex.server.chunk(JSON.stringify(p));
      el.save.disabled = true; el.save.innerHTML = '<span class="fa fa-refresh fa-spin"></span> Saving...';
      apex.server.process("SAVE_POLICY", { f01: Array.isArray(chunks) ? chunks : [chunks] }, {
        dataType: "json",
        success: function (r) {
          el.save.disabled = false; el.save.innerHTML = '<span class="fa fa-save"></span> Save Policy';
          if (r && r.ok) {
            msg("ok", r.message || "Approval policy saved.");
            if (!st.ruleId && r.edit_url) setTimeout(function () { window.location.href = r.edit_url; }, 600);
            else if (r.steps) { st.ruleId = r.rule_id; st.steps = r.steps.map(function (s) { return Object.assign({}, s, { actor_id: s.actor_id || "", actor_label: s.actor_label || "", approval_limit: s.approval_limit == null ? "" : String(s.approval_limit) }); }); renderSteps(); }
          } else msg("err", (r && (r.error_msg || r.error)) || "Unable to save policy.");
        },
        error: function (x, ts, e) { el.save.disabled = false; el.save.innerHTML = '<span class="fa fa-save"></span> Save Policy'; msg("err", "Save failed: " + ajaxErr(x, ts, e)); }
      });
    };
  }
  return { init: init };
})();
