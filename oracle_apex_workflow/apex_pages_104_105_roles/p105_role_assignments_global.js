/* Page 105 - Role Assignments Studio (Oracle APEX 21.2 - Compact, safe inline or Static File) */
window.DFRoleAssignmentsPage = (function () {
  "use strict";
  var cfg, root, $ = {}, done = false, empTimer = null;
  var st = {
    today: "", p104Url: "", p113Url: "", isSuperAdmin: false, kpis: {}, roles: [], asgs: [],
    companies: [], units: [], locations: [], depts: [],
    q: "", fRole: "", fComp: "", fDept: "", fSpec: "ALL", fStatus: "ALL",
    edId: null, pickedEmp: null, saving: false, empCache: []
  };

  var E = function (v) { return apex.util.escapeHTML(v == null ? "" : String(v)); };
  var N = function (v) { return (v == null || String(v).trim() === "") ? null : (isNaN(Number(v)) ? null : Number(v)); };
  var byId = function (a, k, id) { var n = N(id); if (n === null) return null; for (var i = 0; i < a.length; i++) if (Number(a[i][k]) === n) return a[i]; return null; };
  var codeOf = function (a, id) { var r = byId(a, "id", id); return r ? (r.code || "") : ""; };
  var ini = function (nm, cd) { var p = ((nm || cd || "?").trim()).split(/\s+/); return p.length >= 2 ? (p[0][0] + p[p.length - 1][0]).toUpperCase() : p[0].slice(0, 2).toUpperCase(); };
  var rLbl = function (r) { return r.role_name + " (" + r.role_code + ")"; };
  var rId = function (r) { return r.role_id; };
  var oLbl = function (o) { return o.label; };
  var oId = function (o) { return o.id; };

  function fillSel(el, items, ph, sel, lFn, vFn) {
    el.innerHTML = '<option value="">' + E(ph) + "</option>" + items.map(function (it) {
      var v = String(vFn(it));
      return '<option value="' + E(v) + '"' + (sel != null && String(sel) === v ? " selected" : "") + ">" + E(lFn(it)) + "</option>";
    }).join("");
  }

  function msgBox(el, kind, msg) {
    if (!msg) { el.className = "rl-alert"; el.innerHTML = ""; return; }
    el.className = "rl-alert show " + ({ ok: "rl-alert-ok", warn: "rl-alert-warn", info: "rl-alert-info" }[kind] || "rl-alert-err");
    el.innerHTML = "<span>" + E(msg) + "</span>";
  }

  function ajax(proc, data, ok, err) {
    apex.server.process(proc, data || {}, {
      dataType: "json",
      success: function (r) { if (r && r.ok) ok(r); else err((r && (r.error_msg || r.error)) || "Operation failed."); },
      error: function (x, ts, e) {
        var m = (e && String(e) !== "APEX") ? String(e) : ts;
        if (x && x.responseText) { try { var j = JSON.parse(x.responseText); m = j.error_msg || j.error || m; } catch (ig) {} }
        err(m || "Server error.");
      }
    });
  }

  function hydrate(d) {
    if (!d) return;
    if (d.is_super_admin !== undefined) st.isSuperAdmin = !!d.is_super_admin;
    if (d.kpis) st.kpis = d.kpis;
    if (Array.isArray(d.roles)) st.roles = d.roles;
    if (Array.isArray(d.assignments)) st.asgs = d.assignments;
  }

  function specDots(n) {
    var h = '<span class="rl-spec-dots" title="Specificity ' + n + '/4">';
    for (var i = 0; i < 4; i++) h += '<span class="rl-dot' + (i < n ? " on" : "") + '"></span>';
    return h + "</span>";
  }

  function statusBadge(s) {
    var map = { CURRENT: ["rl-b-ok", "Current"], FUTURE: ["rl-b-wn", "Future"], EXPIRED: ["rl-b-er", "Expired"] };
    var p = map[s] || ["rl-b-mu", "Inactive"];
    return '<span class="rl-b ' + p[0] + '">' + p[1] + "</span>";
  }

  function renderAll() {
    var k = st.kpis;
    $["ra-kv-curr"].textContent = k.current_assignments || 0;
    $["ra-ks-total"].textContent = (k.total_assignments || 0) + " total rows";
    $["ra-kv-un"].textContent = k.unassigned_roles || 0;
    $["ra-kv-hr"].textContent = k.hr_alerts || 0;
    $["ra-kv-non"].textContent = k.non_curr_assignments || 0;

    fillSel($["ra-f-role"], st.roles, "All Roles", st.fRole, rLbl, rId);
    fillSel($["ra-f-comp"], st.companies, "All Companies", st.fComp, oLbl, oId);
    fillSel($["ra-f-dept"], st.depts, "All Departments", st.fDept, oLbl, oId);
    fillSel($["sim-role"], st.roles, "-- Select Role --", $["sim-role"].value || st.fRole, rLbl, rId);
    fillSel($["sim-comp"], st.companies, "Any Company", $["sim-comp"].value, oLbl, oId);
    fillSel($["sim-unit"], st.units, "Any Unit", $["sim-unit"].value, oLbl, oId);
    fillSel($["sim-loc"], st.locations, "Any Location", $["sim-loc"].value, oLbl, oId);
    fillSel($["sim-dept"], st.depts, "Any Department", $["sim-dept"].value, oLbl, oId);
    if (!$["sim-date"].value && st.today) $["sim-date"].value = st.today;

    renderUnassignedBar();
    renderTable();
    renderSim();
  }

  function renderUnassignedBar() {
    var gaps = st.roles.filter(function (r) { return r.coverage_status === "UNASSIGNED"; });
    if (!gaps.length) { $["ra-un-bar"].classList.remove("show"); $["ra-un-bar"].innerHTML = ""; return; }
    $["ra-un-bar"].innerHTML = '<div class="rl-sb"><div class="rl-row"><strong>Unassigned Active Roles (' + gaps.length + '):</strong>' +
      gaps.map(function (r) {
        return '<button type="button" class="rl-btn rl-btn-xs" data-a="assign-r" data-id="' + E(r.role_id) + '">+ ' + E(r.role_name) + " (" + E(r.role_code) + ")</button>";
      }).join("") + '</div><button type="button" class="rl-btn rl-btn-xs rl-btn-gh" data-a="hide-un"><span class="fa fa-times"></span></button></div>';
  }

  function renderTable() {
    var q = st.q.trim().toLowerCase();
    var rows = st.asgs.filter(function (a) {
      if (st.fRole && String(a.role_id) !== String(st.fRole)) return false;
      if (st.fComp && String(a.company_id || "") !== String(st.fComp)) return false;
      if (st.fDept && String(a.department_id || "") !== String(st.fDept)) return false;
      if (st.fSpec !== "ALL" && String(a.scope_specificity) !== String(st.fSpec)) return false;
      if (st.fStatus === "HR_ALERT") { if (!(a.effective_status === "CURRENT" && a.emp_active_yn !== "Y")) return false; }
      else if (st.fStatus === "NON_CURR") { if (a.effective_status === "CURRENT") return false; }
      else if (st.fStatus !== "ALL" && a.effective_status !== st.fStatus) return false;
      return !q || [a.emp_id, a.emp_code, a.employee_name, a.designation_name, a.role_code, a.role_name, a.scope_summary].join(" ").toLowerCase().indexOf(q) !== -1;
    });
    $["ra-cnt"].textContent = rows.length + " of " + st.asgs.length + " assignments";
    if (!rows.length) { $["ra-tbl"].innerHTML = '<div class="rl-empty">No matching role assignments found.</div>'; return; }

    $["ra-tbl"].innerHTML = '<table class="rl-tbl"><thead><tr><th>Role</th><th>Employee</th><th>Scope &amp; Specificity</th><th>Priority</th><th>Effective Dates</th><th>Status</th><th style="text-align:right;">Actions</th></tr></thead><tbody>' +
      rows.map(function (a) {
        var tog = a.active_yn === "Y" ? "N" : "Y";
        var empCode = a.emp_code || a.emp_id;
        return "<tr>" +
          '<td><div><b>' + E(a.role_name) + '</b></div><span class="rl-code">' + E(a.role_code) + "</span></td>" +
          '<td><div class="rl-row" style="flex-wrap:nowrap;"><span class="rl-av">' + E(ini(a.employee_name, empCode)) + "</span><div><div><b>" + E(a.employee_name) + '</b> <span class="rl-code">' + E(empCode) + "</span>" +
            (a.emp_active_yn !== "Y" ? ' <span class="rl-b rl-b-er">HR Inactive</span>' : "") + '</div><div class="rl-help">' + E(a.designation_name || a.email || "") + "</div></div></div></td>" +
          '<td><div class="rl-row">' + specDots(Number(a.scope_specificity || 0)) + '<span class="rl-help">' + E(a.scope_specificity) + '/4</span></div><div style="margin-top:2px;">' + E(a.scope_summary) + "</div></td>" +
          '<td><b class="rl-mono">' + E(a.priority_no) + "</b></td>" +
          '<td class="rl-help">' + E(a.effective_from_disp) + "<br>to " + E(a.effective_to_disp) + "</td>" +
          "<td>" + statusBadge(a.effective_status) + "</td>" +
          '<td style="text-align:right;white-space:nowrap;"><div class="rl-row" style="justify-content:flex-end;">' +
            '<button type="button" class="rl-btn rl-btn-xs" data-a="ed" data-id="' + E(a.assignment_id) + '">Edit</button>' +
            '<button type="button" class="rl-btn rl-btn-xs" data-a="cl" data-id="' + E(a.assignment_id) + '">Clone</button>' +
            '<button type="button" class="rl-btn rl-btn-xs ' + (a.active_yn === "Y" ? "rl-btn-rss" : "rl-btn-ems") + '" data-a="tog" data-id="' + E(a.assignment_id) + '" data-yn="' + tog + '">' + (a.active_yn === "Y" ? "Disable" : "Enable") + "</button>" +
            (st.isSuperAdmin ? '<button type="button" class="rl-btn rl-btn-xs rl-btn-rss" data-a="del" data-id="' + E(a.assignment_id) + '"' + (a.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: used in ' + E(a.tx_usage_count || 1) + ' route transaction(s)"') + '>Delete</button>' : "") +
          "</div></td></tr>";
      }).join("") + "</tbody></table>";
  }

  function renderSim() {
    var rid = N($["sim-role"].value), cid = N($["sim-comp"].value), uid = N($["sim-unit"].value), lid = N($["sim-loc"].value), did = N($["sim-dept"].value), dt = $["sim-date"].value || st.today;
    if (rid === null) { $["ra-sim-out"].innerHTML = "Select a Role and optional Company / Unit / Location / Department to preview who resolves at runtime."; return; }
    var cands = st.asgs.filter(function (a) {
      if (Number(a.role_id) !== rid || a.active_yn !== "Y" || a.emp_active_yn !== "Y") return false;
      if (a.effective_from && dt < a.effective_from) return false;
      if (a.effective_to && dt > a.effective_to) return false;
      if (a.company_id != null && a.company_id !== cid) return false;
      if (a.unit_id != null && a.unit_id !== uid) return false;
      if (a.location_id != null && a.location_id !== lid) return false;
      if (a.department_id != null && a.department_id !== did) return false;
      return true;
    }).sort(function (x, y) {
      if (y.scope_specificity !== x.scope_specificity) return y.scope_specificity - x.scope_specificity;
      if (x.priority_no !== y.priority_no) return x.priority_no - y.priority_no;
      if (x.effective_from !== y.effective_from) return y.effective_from.localeCompare(x.effective_from);
      return x.assignment_id - y.assignment_id;
    });

    if (!cands.length) {
      $["ra-sim-out"].innerHTML = '<div class="rl-sb"><span><span class="rl-b rl-b-er">No Match (ORA-20002)</span> No active HR employee resolves for this role and scope.</span><button type="button" class="rl-btn rl-btn-xs rl-btn-in" data-a="sim-asg">+ Assign for This Scope</button></div>';
      return;
    }
    var w = cands[0];
    $["ra-sim-out"].innerHTML = '<div class="rl-sb"><div><span class="rl-b rl-b-ok">Winner</span> <b>' + E(w.employee_name) + '</b> <span class="rl-code">' + E(w.emp_code || w.emp_id) + '</span> <span class="rl-help">' + E(w.designation_name || "") + " | Scope " + E(w.scope_specificity) + "/4 (" + E(w.scope_summary) + ") | Priority " + E(w.priority_no) + (cands.length > 1 ? (" | +" + (cands.length - 1) + " fallback") : "") + '</span></div>' +
      '<button type="button" class="rl-btn rl-btn-xs" data-a="ed" data-id="' + E(w.assignment_id) + '">Edit Winner</button></div>';
  }

  function updSpec() {
    var n = (N($["fa-comp"].value) != null ? 1 : 0) + (N($["fa-unit"].value) != null ? 1 : 0) + (N($["fa-loc"].value) != null ? 1 : 0) + (N($["fa-dept"].value) != null ? 1 : 0);
    $["fa-spec-b"].textContent = n + "/4 " + (n === 0 ? "Global" : "Scoped");
  }

  function setPickedEmp(emp) {
    st.pickedEmp = emp;
    $["fa-emp-dd"].classList.remove("open");
    if (!emp) {
      $["fa-emp-picked"].classList.remove("show");
      $["fa-emp-info"].innerHTML = "";
      return;
    }
    $["fa-emp-q"].value = "";
    $["fa-emp-info"].innerHTML = "<b>" + E(emp.name) + '</b> <span class="rl-code">' + E(emp.code) + '</span><div class="rl-help">' + E([emp.designation_name, emp.department_name, emp.email].filter(Boolean).join(" | ")) + "</div>";
    $["fa-emp-picked"].classList.add("show");
    $["fa-use-scope"].style.display = (emp.company_id != null || emp.unit_id != null || emp.location_id != null || emp.department_id != null) ? "inline-flex" : "none";
  }

  function closeDrw() {
    $["ra-bdp"].classList.remove("open");
    $["ra-drw"].classList.remove("open");
    $["ra-drw"].setAttribute("aria-hidden", "true");
    $["fa-emp-dd"].classList.remove("open");
  }

  function openDrw(o) {
    o = o || {}; msgBox($["ra-d-err"], "", "");
    fillSel($["fa-role"], st.roles, "-- Select Workflow Role --", null, rLbl, rId);
    fillSel($["fa-comp"], st.companies, "All Companies", null, oLbl, oId);
    fillSel($["fa-unit"], st.units, "All Units / Branches", null, oLbl, oId);
    fillSel($["fa-loc"], st.locations, "All Locations", null, oLbl, oId);
    fillSel($["fa-dept"], st.depts, "All Departments", null, oLbl, oId);

    var ex = o.asgId ? byId(st.asgs, "assignment_id", o.asgId) : null, clone = !!(o.clone && ex);
    st.edId = (ex && !clone) ? ex.assignment_id : null;
    $["ra-d-title"].textContent = st.edId ? "Edit Role Assignment" : (clone ? "Clone Role Assignment" : "Assign Workflow Role");
    $["fa-role"].value = ex ? String(ex.role_id) : (o.roleId != null ? String(o.roleId) : (st.fRole || ""));
    $["fa-comp"].value = ex ? (ex.company_id != null ? String(ex.company_id) : "") : (o.compId != null ? String(o.compId) : "");
    $["fa-unit"].value = ex ? (ex.unit_id != null ? String(ex.unit_id) : "") : (o.unitId != null ? String(o.unitId) : "");
    $["fa-loc"].value = ex ? (ex.location_id != null ? String(ex.location_id) : "") : (o.locId != null ? String(o.locId) : "");
    $["fa-dept"].value = ex ? (ex.department_id != null ? String(ex.department_id) : "") : (o.deptId != null ? String(o.deptId) : "");
    $["fa-prio"].value = String(ex ? (clone ? Number(ex.priority_no || 100) + 10 : ex.priority_no) : 100);
    $["fa-from"].value = (ex && !clone) ? (ex.effective_from || st.today) : st.today;
    $["fa-to"].value = (ex && !clone) ? (ex.effective_to || "") : "";
    $["fa-active"].checked = (!ex || clone) ? true : ex.active_yn === "Y";

    if (ex && !clone) setPickedEmp({ id: ex.emp_id, code: ex.emp_code || ex.emp_id, name: ex.employee_name, designation_name: ex.designation_name, email: ex.email });
    else setPickedEmp(null);

    updSpec();
    $["ra-bdp"].classList.add("open");
    $["ra-drw"].classList.add("open");
    $["ra-drw"].setAttribute("aria-hidden", "false");
  }

  function setStatus(s) {
    st.fStatus = s;
    [].forEach.call($["ra-pills"].querySelectorAll(".rl-pill"), function (b) { b.classList.toggle("active", b.getAttribute("data-s") === s); });
    renderTable();
  }

  function searchEmp(q) {
    var dd = $["fa-emp-dd"];
    if (!q || q.length < 1) { dd.classList.remove("open"); dd.innerHTML = ""; return; }
    dd.innerHTML = '<div class="rl-emp-opt rl-help">Searching active HR employees...</div>';
    dd.classList.add("open");
    ajax(cfg.callbacks.searchEmployees, { x01: q }, function (r) {
      st.empCache = r.employees || [];
      if (!st.empCache.length) { dd.innerHTML = '<div class="rl-emp-opt rl-help">No active HR employees matched.</div>'; return; }
      dd.innerHTML = st.empCache.map(function (e, idx) {
        return '<div class="rl-emp-opt" data-emp-idx="' + idx + '"><b>' + E(e.name) + '</b> <span class="rl-code">' + E(e.code) + '</span><div class="rl-help">' + E([e.designation_name, e.department_name].filter(Boolean).join(" | ")) + "</div></div>";
      }).join("");
    }, function (err) { dd.innerHTML = '<div class="rl-emp-opt rl-help">' + E(err) + "</div>"; });
  }

  function init(options) {
    if (done) return;
    cfg = Object.assign({ rootId: "df-rl-root", initDataId: "df-rl-init-data", callbacks: {} }, options || {});
    root = document.getElementById(cfg.rootId);
    if (!root) return;
    [].forEach.call(root.querySelectorAll("[id]"), function (el) { $[el.id] = el; });

    var bootEl = document.getElementById(cfg.initDataId);
    if (bootEl && bootEl.textContent) {
      try {
        var b = JSON.parse(bootEl.textContent);
        st.today = b.today || ""; st.p104Url = b.page104_url || ""; st.p113Url = b.page113_url || "";
        st.companies = b.companies || []; st.units = b.units || []; st.locations = b.locations || []; st.depts = b.departments || [];
        if (b.filter_role_id) st.fRole = String(b.filter_role_id);
        hydrate(b);
      } catch (e) { console.error(e); }
    }
    var hm = /role=(\d+)/.exec(window.location.hash || "");
    if (hm) st.fRole = hm[1];
    if (st.p104Url && $["ra-link-p104"]) $["ra-link-p104"].href = st.p104Url;
    if (st.p113Url && $["ra-link-p113"]) $["ra-link-p113"].href = st.p113Url;

    $["ra-btn-sim"].onclick = function () { $["ra-sim"].classList.toggle("open"); renderSim(); };
    $["ra-btn-new"].onclick = function () { openDrw({ roleId: st.fRole || null }); };
    $["ra-btn-refresh"].onclick = function () {
      $["ra-btn-refresh"].disabled = true; msgBox($["ra-page-alert"], "", "");
      ajax(cfg.callbacks.list, {}, function (r) { $["ra-btn-refresh"].disabled = false; hydrate(r); renderAll(); msgBox($["ra-page-alert"], "ok", "Refreshed."); },
        function (e) { $["ra-btn-refresh"].disabled = false; msgBox($["ra-page-alert"], "err", e); });
    };
    $["ra-kpi-curr"].onclick = function () { setStatus("CURRENT"); };
    $["ra-kpi-un"].onclick = function () { $["ra-un-bar"].classList.toggle("show"); };
    $["ra-kpi-hr"].onclick = function () { setStatus("HR_ALERT"); };
    $["ra-kpi-non"].onclick = function () { setStatus("NON_CURR"); };
    $["ra-sim-reset"].onclick = function () { ["sim-comp", "sim-unit", "sim-loc", "sim-dept"].forEach(function (id) { $[id].value = ""; }); $["sim-date"].value = st.today; renderSim(); };
    ["sim-role", "sim-comp", "sim-unit", "sim-loc", "sim-dept", "sim-date"].forEach(function (id) { $[id].onchange = renderSim; });

    $["ra-q"].oninput = function () { st.q = $["ra-q"].value; renderTable(); };
    $["ra-f-role"].onchange = function () { st.fRole = $["ra-f-role"].value; renderTable(); };
    $["ra-f-comp"].onchange = function () { st.fComp = $["ra-f-comp"].value; renderTable(); };
    $["ra-f-dept"].onchange = function () { st.fDept = $["ra-f-dept"].value; renderTable(); };
    $["ra-f-spec"].onchange = function () { st.fSpec = $["ra-f-spec"].value; renderTable(); };
    $["ra-f-clear"].onclick = function () { st.q = ""; st.fRole = ""; st.fComp = ""; st.fDept = ""; st.fSpec = "ALL"; $["ra-q"].value = ""; $["ra-f-spec"].value = "ALL"; setStatus("ALL"); renderAll(); };
    ["ra-bdp", "ra-d-close", "ra-d-cancel"].forEach(function (id) { $[id].onclick = closeDrw; });
    ["fa-comp", "fa-unit", "fa-loc", "fa-dept"].forEach(function (id) { $[id].onchange = updSpec; });

    $["fa-emp-q"].oninput = function () { clearTimeout(empTimer); var v = $["fa-emp-q"].value.trim(); empTimer = setTimeout(function () { searchEmp(v); }, 220); };
    $["fa-emp-clr"].onclick = function () { setPickedEmp(null); $["fa-emp-q"].focus(); };
    $["fa-use-scope"].onclick = function () {
      if (!st.pickedEmp) return;
      $["fa-comp"].value = st.pickedEmp.company_id != null ? String(st.pickedEmp.company_id) : "";
      $["fa-unit"].value = st.pickedEmp.unit_id != null ? String(st.pickedEmp.unit_id) : "";
      $["fa-loc"].value = st.pickedEmp.location_id != null ? String(st.pickedEmp.location_id) : "";
      $["fa-dept"].value = st.pickedEmp.department_id != null ? String(st.pickedEmp.department_id) : "";
      updSpec();
    };

    $["ra-d-save"].onclick = function () {
      if (st.saving) return; msgBox($["ra-d-err"], "", "");
      var rid = N($["fa-role"].value), empVal = st.pickedEmp ? st.pickedEmp.id : $["fa-emp-q"].value.trim().toUpperCase();
      if (rid === null) { msgBox($["ra-d-err"], "err", "Workflow Role is required."); return; }
      if (empVal === null || empVal === "") { msgBox($["ra-d-err"], "err", "Select an active HR Employee."); return; }
      var cid = N($["fa-comp"].value), uid = N($["fa-unit"].value), lid = N($["fa-loc"].value), did = N($["fa-dept"].value);
      var p = {
        assignment_id: st.edId, role_id: rid, emp_id: empVal,
        company_id: cid, company_code: codeOf(st.companies, cid) || null,
        unit_id: uid, unit_code: codeOf(st.units, uid) || null,
        location_id: lid, location_code: codeOf(st.locations, lid) || null,
        department_id: did, department_code: codeOf(st.depts, did) || null,
        priority_no: parseInt($["fa-prio"].value, 10) || 100,
        effective_from: $["fa-from"].value || st.today,
        effective_to: $["fa-to"].value || null,
        active_yn: $["fa-active"].checked ? "Y" : "N"
      };
      st.saving = true; $["ra-d-save"].disabled = true;
      ajax(cfg.callbacks.save, { f01: apex.server.chunk(JSON.stringify(p)) }, function (r) {
        st.saving = false; $["ra-d-save"].disabled = false; hydrate(r); closeDrw(); renderAll(); msgBox($["ra-page-alert"], "ok", r.message || "Saved.");
      }, function (e) { st.saving = false; $["ra-d-save"].disabled = false; msgBox($["ra-d-err"], "err", e); });
    };

    root.addEventListener("click", function (e) {
      var opt = e.target.closest("[data-emp-idx]");
      if (opt) { setPickedEmp(st.empCache[Number(opt.getAttribute("data-emp-idx"))]); return; }
      var b;
      if ((b = e.target.closest(".rl-pill"))) { setStatus(b.getAttribute("data-s")); return; }
      b = e.target.closest("[data-a]"); if (!b) return;
      var a = b.getAttribute("data-a"), id = b.getAttribute("data-id");
      if (a === "ed") openDrw({ asgId: Number(id) });
      else if (a === "cl") openDrw({ asgId: Number(id), clone: true });
      else if (a === "assign-r") openDrw({ roleId: Number(id) });
      else if (a === "hide-un") $["ra-un-bar"].classList.remove("show");
      else if (a === "sim-asg") openDrw({ roleId: N($["sim-role"].value), compId: N($["sim-comp"].value), unitId: N($["sim-unit"].value), locId: N($["sim-loc"].value), deptId: N($["sim-dept"].value) });
      else if (a === "tog") {
        b.disabled = true; msgBox($["ra-page-alert"], "", "");
        ajax(cfg.callbacks.toggle, { x01: id, x02: b.getAttribute("data-yn") },
          function (r) { hydrate(r); renderAll(); msgBox($["ra-page-alert"], "ok", r.message); },
          function (err) { b.disabled = false; msgBox($["ra-page-alert"], "err", err); });
      } else if (a === "del") {
        var asg = byId(st.asgs, "assignment_id", id);
        apex.message.confirm('Permanently delete role assignment for "' + (asg ? (asg.employee_name + " - " + asg.role_name) : id) + '"? Allowed only when no document route transactions used it.', function (ok) {
          if (!ok) return;
          b.disabled = true; msgBox($["ra-page-alert"], "", "");
          ajax(cfg.callbacks.deleteAssignment || "DELETE_ROLE_ASSIGNMENT", { x01: id },
            function (r) { hydrate(r); renderAll(); msgBox($["ra-page-alert"], "ok", r.message || "Assignment deleted."); },
            function (err) { b.disabled = false; msgBox($["ra-page-alert"], "err", err); });
        });
      }
    });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeDrw(); });
    renderAll(); done = true;
  }
  return { init: init };
})();
