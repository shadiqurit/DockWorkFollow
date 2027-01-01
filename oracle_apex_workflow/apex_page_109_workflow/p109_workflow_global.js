/* Page 109 - Workflow Master Studio (Oracle APEX 21.2 - Compact, safe inline or Static File) */
window.DFWorkflowPage = (function () {
  "use strict";
  var cfg, root, $ = {}, done = false;
  var st = {
    today: "", p111Url: "", p106Url: "", p113Url: "", isSuperAdmin: false, kpis: {}, wfs: [],
    lovs: { doc_types: [], companies: [], units: [], locations: [], departments: [] },
    f: { q: "", typeId: "", scope: "ALL", status: "ALL", view: "cards" },
    simWin: null, edId: null, edDocs: 0, saving: false
  };

  var E = function (v) { return apex.util.escapeHTML(v == null ? "" : String(v)); };
  var N = function (v) { return (v == null || String(v).trim() === "") ? null : (isNaN(Number(v)) ? null : Number(v)); };
  var byId = function (a, k, id) { var n = N(id); if (n === null) return null; for (var i = 0; i < a.length; i++) if (Number(a[i][k]) === n) return a[i]; return null; };
  var sCls = function (s) { return s === "CURRENT" ? "wf-badge-current" : s === "FUTURE" ? "wf-badge-future" : s === "EXPIRED" ? "wf-badge-expired" : "wf-badge-inactive"; };

  function fillSel(el, items, ph, sel, lFn, vFn) {
    el.innerHTML = '<option value="">' + E(ph) + "</option>" + items.map(function (it) {
      var v = String(vFn(it));
      return '<option value="' + E(v) + '"' + (sel != null && String(sel) === v ? " selected" : "") + ">" + E(lFn(it)) + "</option>";
    }).join("");
  }

  function alertBox(el, kind, msg) {
    if (!msg) { el.className = "wf-alert"; el.innerHTML = ""; return; }
    var c = kind === "ok" ? "wf-alert-ok" : kind === "info" ? "wf-alert-info" : "wf-alert-err";
    el.className = "wf-alert show " + c;
    el.innerHTML = '<span class="fa ' + (kind === "ok" ? "fa-check-circle" : kind === "info" ? "fa-info-circle" : "fa-exclamation-triangle") + '"></span><span>' + E(msg) + "</span>";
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
    if (Array.isArray(d.workflows)) st.wfs = d.workflows;
  }

  function filtered() {
    var q = st.f.q.trim().toLowerCase();
    return st.wfs.filter(function (w) {
      if (st.f.typeId && String(w.type_id) !== String(st.f.typeId)) return false;
      if (st.f.scope === "GLOBAL" && Number(w.scope_specificity) !== 0) return false;
      if (st.f.scope === "SCOPED" && Number(w.scope_specificity) === 0) return false;
      if (st.f.status !== "ALL" && w.effective_status !== st.f.status) return false;
      if (!q) return true;
      var hay = [w.workflow_code, w.workflow_name, w.type_name, w.type_code, w.scope_summary,
        (w.steps || []).map(function (s) { return s.step_name + " " + s.actor_label; }).join(" ")].join(" ").toLowerCase();
      return hay.indexOf(q) !== -1;
    });
  }

  function stepChips(w) {
    var arr = (w.steps || []).filter(function (s) { return s.active_yn === "Y"; });
    if (!arr.length) return '<span class="wf-badge wf-badge-future"><span class="fa fa-exclamation-triangle"></span> 0 steps — Configure on Page 111</span>';
    return arr.map(function (s) {
      return '<span class="wf-step-chip"><strong>#' + E(s.step_no) + "</strong> " + E(s.step_name) + " (" + E(s.actor_label) + ")</span>";
    }).join('<span class="fa fa-arrow-right wf-step-arrow"></span>');
  }

  function renderAll() {
    var k = st.kpis;
    $["wf-kpi-total"].textContent = k.total || 0;
    $["wf-kpi-current"].textContent = k.current || 0;
    $["wf-kpi-inactive"].textContent = k.inactive || 0;
    $["wf-kpi-types"].textContent = k.types_covered || 0;

    var rows = filtered();
    $["wf-result-count"].textContent = rows.length + (rows.length === 1 ? " workflow" : " workflows");
    if (!rows.length) {
      $["wf-cards-view"].style.display = "none";
      $["wf-table-view"].style.display = "none";
      $["wf-empty-state"].style.display = "block";
      $["wf-empty-state"].innerHTML = '<span class="fa fa-sitemap" style="font-size:30px;color:#94a3b8;"></span><h3>No matching workflows</h3><p>Adjust filters or click <strong>New Workflow</strong>.</p>';
      return;
    }
    $["wf-empty-state"].style.display = "none";
    $["wf-cards-view"].style.display = st.f.view === "cards" ? "grid" : "none";
    $["wf-table-view"].style.display = st.f.view === "table" ? "block" : "none";

    $["wf-cards-view"].innerHTML = rows.map(function (w) {
      var win = st.simWin && Number(st.simWin) === Number(w.workflow_id), tog = w.active_yn === "Y" ? "N" : "Y";
      return '<div class="wf-card' + (win ? " wf-card-winner" : "") + '">' +
        '<div class="wf-card-top"><div><div class="wf-card-badges"><span class="wf-badge ' + sCls(w.effective_status) + '">' + E(w.effective_status) + '</span>' +
          '<span class="wf-badge wf-badge-cyan">' + E(w.type_name) + '</span><span class="wf-badge wf-badge-slate">v' + E(w.version_no) + "</span>" +
          (w.is_purchase_yn === "Y" ? '<span class="wf-badge wf-badge-indigo">Procurement</span>' : "") +
          (win ? '<span class="wf-badge wf-badge-current">Matched Winner</span>' : "") +
        '</div><h3 class="wf-card-title">' + E(w.workflow_name) + '</h3><div class="wf-card-code">' + E(w.workflow_code) + " &middot; Priority " + E(w.priority_no) + "</div></div></div>" +
        '<div class="wf-card-meta"><span><span class="fa fa-building-o"></span> <strong>' + E(w.scope_summary) + "</strong> (" + E(w.scope_specificity) + '/4)</span>' +
          '<span><span class="fa fa-calendar-o"></span> ' + E(w.effective_from_disp) + " &rarr; " + E(w.effective_to_disp) + "</span>" +
          '<span><span class="fa fa-shield"></span> ' + E(w.active_rule_count) + " policy &middot; " + E(w.document_count) + " docs</span></div>" +
        '<div class="wf-steps-preview">' + stepChips(w) + "</div>" +
        '<div class="wf-card-ft"><div class="wf-btn-group">' +
          '<a href="' + E(w.steps_url || st.p111Url) + '" class="wf-btn wf-btn-sm wf-btn-indigo-soft"><span class="fa fa-list-ol"></span> Steps (' + E(w.active_step_count) + ")</a>" +
          (w.is_purchase_yn === "Y" ? '<a href="' + E(w.new_policy_url || st.p106Url) + '" class="wf-btn wf-btn-sm"><span class="fa fa-shield"></span> + Policy</a>' : "") +
        '</div><div class="wf-btn-group">' +
          '<button type="button" class="wf-btn wf-btn-sm" data-a="ed" data-id="' + E(w.workflow_id) + '">Edit</button>' +
          '<button type="button" class="wf-btn wf-btn-sm" data-a="ver" data-id="' + E(w.workflow_id) + '">New v' + (Number(w.version_no) + 1) + "</button>" +
          '<button type="button" class="wf-btn wf-btn-sm ' + (w.active_yn === "Y" ? "wf-btn-danger-soft" : "wf-btn-emerald-soft") + '" data-a="tog" data-id="' + E(w.workflow_id) + '" data-yn="' + tog + '">' + (w.active_yn === "Y" ? "Disable" : "Activate") + "</button>" +
          (st.isSuperAdmin ? '<button type="button" class="wf-btn wf-btn-sm wf-btn-danger-soft" data-a="del" data-id="' + E(w.workflow_id) + '"' + (w.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: documents, routes, or approval rules exist"') + '>Delete</button>' : "") +
        "</div></div></div>";
    }).join("");

    $["wf-table-view"].innerHTML = '<table class="wf-table"><thead><tr><th>Workflow</th><th>Document Type</th><th>Scope</th><th>Steps / Policy</th><th>Effective</th><th>Status</th><th>Actions</th></tr></thead><tbody>' +
      rows.map(function (w) {
        var tog = w.active_yn === "Y" ? "N" : "Y";
        return "<tr><td><strong>" + E(w.workflow_name) + '</strong><div class="wf-help">' + E(w.workflow_code) + " v" + E(w.version_no) + " &middot; Prio " + E(w.priority_no) + "</div></td>" +
          "<td>" + E(w.type_name) + ' <span class="wf-help">(' + E(w.type_code) + ")</span></td>" +
          "<td>" + E(w.scope_summary) + " (" + E(w.scope_specificity) + "/4)</td>" +
          '<td><strong>' + E(w.active_step_count) + '</strong> steps &middot; <strong>' + E(w.active_rule_count) + "</strong> rules</td>" +
          '<td class="wf-help">' + E(w.effective_from_disp) + "<br>" + E(w.effective_to_disp) + "</td>" +
          '<td><span class="wf-badge ' + sCls(w.effective_status) + '">' + E(w.effective_status) + "</span></td>" +
          '<td><div class="wf-btn-group">' +
            '<a href="' + E(w.steps_url || st.p111Url) + '" class="wf-btn wf-btn-xs wf-btn-indigo-soft">Steps</a>' +
            '<button type="button" class="wf-btn wf-btn-xs" data-a="ed" data-id="' + E(w.workflow_id) + '">Edit</button>' +
            '<button type="button" class="wf-btn wf-btn-xs" data-a="ver" data-id="' + E(w.workflow_id) + '">+Ver</button>' +
            '<button type="button" class="wf-btn wf-btn-xs ' + (w.active_yn === "Y" ? "wf-btn-danger-soft" : "wf-btn-emerald-soft") + '" data-a="tog" data-id="' + E(w.workflow_id) + '" data-yn="' + tog + '">' + (w.active_yn === "Y" ? "Off" : "On") + "</button>" +
            (st.isSuperAdmin ? '<button type="button" class="wf-btn wf-btn-xs wf-btn-danger-soft" data-a="del" data-id="' + E(w.workflow_id) + '"' + (w.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: documents, routes, or approval rules exist"') + '>Del</button>' : "") +
          "</div></td></tr>";
      }).join("") + "</tbody></table>";
  }

  function renderSim() {
    var tid = N($["sim-type-id"].value), cid = N($["sim-company-id"].value), uid = N($["sim-unit-id"].value), lid = N($["sim-location-id"].value), did = N($["sim-department-id"].value), dt = $["sim-date"].value || st.today;
    st.simWin = null;
    if (tid === null) { $["wf-sim-result"].innerHTML = "Select a Document Type to see which active workflow will be selected at submission time."; renderAll(); return; }
    var cands = st.wfs.filter(function (w) {
      if (Number(w.type_id) !== tid || w.active_yn !== "Y") return false;
      if (w.effective_from && dt < w.effective_from) return false;
      if (w.effective_to && dt > w.effective_to) return false;
      if (w.company_id != null && w.company_id !== cid) return false;
      if (w.unit_id != null && w.unit_id !== uid) return false;
      if (w.location_id != null && w.location_id !== lid) return false;
      if (w.department_id != null && w.department_id !== did) return false;
      return true;
    }).sort(function (a, b) {
      if (b.scope_specificity !== a.scope_specificity) return b.scope_specificity - a.scope_specificity;
      if (a.priority_no !== b.priority_no) return a.priority_no - b.priority_no;
      if (b.version_no !== a.version_no) return b.version_no - a.version_no;
      return a.workflow_id - b.workflow_id;
    });
    if (!cands.length) {
      $["wf-sim-result"].innerHTML = '<span class="wf-badge wf-badge-expired">No Match (ORA-20020)</span> No active workflow matches this Document Type and scope on ' + E(dt) + ".";
    } else {
      var w = cands[0]; st.simWin = w.workflow_id;
      $["wf-sim-result"].innerHTML = '<span class="wf-badge wf-badge-current">Matched Winner</span> <strong>' + E(w.workflow_name) + "</strong> (" + E(w.workflow_code) + " v" + E(w.version_no) + ") &middot; Scope " + E(w.scope_specificity) + "/4 &middot; Priority " + E(w.priority_no) + ' &nbsp; <a href="' + E(w.steps_url || st.p111Url) + '" class="wf-btn wf-btn-xs wf-btn-indigo-soft">Open Steps</a>';
    }
    renderAll();
  }

  function updSpec() {
    var f = { co: !!$["f-wf-company-id"].value, unit: !!$["f-wf-unit-id"].value, loc: !!$["f-wf-location-id"].value, dept: !!$["f-wf-dept-id"].value };
    var n = (f.co ? 1 : 0) + (f.unit ? 1 : 0) + (f.loc ? 1 : 0) + (f.dept ? 1 : 0);
    $["f-wf-spec-badge"].textContent = (n === 0 ? "Global " : "Scoped ") + n + " / 4";
    [].forEach.call($["f-wf-spec-chips"].querySelectorAll(".wf-spec-chip"), function (c) { c.classList.toggle("on", !!f[c.getAttribute("data-dim")]); });
  }

  function syncCode(selEl, inpEl, list) {
    var r = byId(list, "id", selEl.value);
    inpEl.value = r ? (r.code || "") : "";
    updSpec();
  }

  function closeDrw() {
    $["wf-backdrop"].classList.remove("open");
    $["wf-drawer"].classList.remove("open");
    $["wf-drawer"].setAttribute("aria-hidden", "true");
  }

  function openDrw(wfId) {
    alertBox($["wf-drawer-alert"], "", ""); alertBox($["wf-lock-notice"], "", "");
    var w = wfId != null ? byId(st.wfs, "workflow_id", wfId) : null;
    st.edId = w ? w.workflow_id : null; st.edDocs = w ? Number(w.document_count || 0) : 0;
    $["wf-drawer-title"].textContent = w ? ("Edit Workflow: " + w.workflow_code + " v" + w.version_no) : "Create Workflow";
    $["f-wf-code"].value = w ? w.workflow_code : "";
    $["f-wf-type"].value = w ? String(w.type_id) : "";
    $["f-wf-name"].value = w ? w.workflow_name : "";
    $["f-wf-version"].value = w ? String(w.version_no) : "1";
    $["f-wf-priority"].value = w ? String(w.priority_no) : "100";
    $["f-wf-eff-from"].value = w ? (w.effective_from || st.today) : st.today;
    $["f-wf-eff-to"].value = w ? (w.effective_to || "") : "";
    $["f-wf-active"].checked = w ? w.active_yn === "Y" : !!cfg.defaultActiveOnCreate;
    $["f-wf-active-lbl"].textContent = $["f-wf-active"].checked ? "Active" : "Inactive (Draft)";

    $["f-wf-company-id"].value = w && w.company_id != null ? String(w.company_id) : "";
    $["f-wf-company-code"].value = w ? (w.company_code || "") : "";
    $["f-wf-unit-id"].value = w && w.unit_id != null ? String(w.unit_id) : "";
    $["f-wf-unit-code"].value = w ? (w.unit_code || "") : "";
    $["f-wf-location-id"].value = w && w.location_id != null ? String(w.location_id) : "";
    $["f-wf-location-code"].value = w ? (w.location_code || "") : "";
    $["f-wf-dept-id"].value = w && w.department_id != null ? String(w.department_id) : "";
    $["f-wf-dept-code"].value = w ? (w.department_code || "") : "";

    var locked = st.edDocs > 0;
    $["f-wf-code"].disabled = locked; $["f-wf-type"].disabled = locked; $["f-wf-version"].disabled = locked;
    if (locked) alertBox($["wf-lock-notice"], "info", "Code, Document Type, and Version are locked (" + st.edDocs + " document(s) exist). Use New Version for structural changes.");

    if (w) {
      $["wf-linked-section"].style.display = "block";
      $["wf-linked-counts"].textContent = w.active_step_count + " steps / " + w.active_rule_count + " policies";
      $["wf-linked-body"].innerHTML = '<div style="margin-bottom:8px;">' + stepChips(w) + '</div><div class="wf-btn-group">' +
        '<a href="' + E(w.steps_url || st.p111Url) + '" class="wf-btn wf-btn-sm wf-btn-indigo-soft"><span class="fa fa-list-ol"></span> Configure Steps (Page 111)</a>' +
        '<a href="' + E(w.new_policy_url || st.p106Url) + '" class="wf-btn wf-btn-sm"><span class="fa fa-shield"></span> Add Approval Policy (Page 108)</a></div>';
      $["wf-drawer-meta"].textContent = "ID #" + w.workflow_id + " | Created " + (w.created_at || "");
    } else {
      $["wf-linked-section"].style.display = "none";
      $["wf-drawer-meta"].textContent = "After saving, configure fixed steps on Page 111";
    }
    updSpec();
    $["wf-backdrop"].classList.add("open"); $["wf-drawer"].classList.add("open"); $["wf-drawer"].setAttribute("aria-hidden", "false");
  }

  function init(options) {
    if (done) return;
    cfg = Object.assign({ rootId: "df-wf-root", initDataId: "df-wf-init-data", defaultView: "cards", defaultActiveOnCreate: false, callbacks: {} }, options || {});
    root = document.getElementById(cfg.rootId);
    if (!root) return;
    [].forEach.call(root.querySelectorAll("[id]"), function (el) { $[el.id] = el; });

    var boot = document.getElementById(cfg.initDataId);
    if (boot && boot.textContent) {
      try {
        var b = JSON.parse(boot.textContent);
        st.today = b.today || ""; st.p111Url = b.steps_page_url || ""; st.p106Url = b.policy_page_url || ""; st.p113Url = b.preview_page_url || "";
        st.lovs = { doc_types: b.doc_types || [], companies: b.companies || [], units: b.units || [], locations: b.locations || [], departments: b.departments || [] };
        hydrate(b);
      } catch (e) { console.error(e); }
    }
    if (st.p111Url && $["wf-link-p111"]) $["wf-link-p111"].href = st.p111Url;
    if (st.p106Url && $["wf-link-p106"]) $["wf-link-p106"].href = st.p106Url;
    if (st.p113Url && $["wf-link-p113"]) $["wf-link-p113"].href = st.p113Url;

    var dtLbl = function (d) { return d.name + " (" + d.code + ")"; }, idFn = function (x) { return x.id; }, lbFn = function (x) { return x.label; };
    fillSel($["wf-filter-type"], st.lovs.doc_types, "All Document Types", "", dtLbl, idFn);
    fillSel($["f-wf-type"], st.lovs.doc_types, "-- Select Document Type --", "", dtLbl, idFn);
    fillSel($["sim-type-id"], st.lovs.doc_types, "-- Select Document Type --", "", dtLbl, idFn);
    [["f-wf-company-id", "sim-company-id", st.lovs.companies, "All Companies"], ["f-wf-unit-id", "sim-unit-id", st.lovs.units, "All Units / Branches"],
     ["f-wf-location-id", "sim-location-id", st.lovs.locations, "All Locations"], ["f-wf-dept-id", "sim-department-id", st.lovs.departments, "All Departments"]].forEach(function (g) {
      fillSel($[g[0]], g[2], g[3], "", lbFn, idFn); fillSel($[g[1]], g[2], g[3], "", lbFn, idFn);
    });
    if ($["sim-date"] && st.today) $["sim-date"].value = st.today;

    $["wf-btn-toggle-sim"].onclick = function () { $["wf-sim-panel"].classList.toggle("open"); };
    $["wf-sim-clear"].onclick = function () { ["sim-type-id", "sim-company-id", "sim-unit-id", "sim-location-id", "sim-department-id"].forEach(function (id) { $[id].value = ""; }); $["sim-date"].value = st.today; renderSim(); };
    ["sim-type-id", "sim-company-id", "sim-unit-id", "sim-location-id", "sim-department-id", "sim-date"].forEach(function (id) { $[id].onchange = renderSim; });
    $["wf-btn-create"].onclick = function () { openDrw(null); };
    $["wf-btn-refresh"].onclick = function () {
      $["wf-btn-refresh"].disabled = true; alertBox($["wf-page-alert"], "", "");
      ajax(cfg.callbacks.list, {}, function (r) { $["wf-btn-refresh"].disabled = false; hydrate(r); renderAll(); alertBox($["wf-page-alert"], "ok", "Workflows refreshed."); },
        function (e) { $["wf-btn-refresh"].disabled = false; alertBox($["wf-page-alert"], "err", e); });
    };
    $["wf-filter-q"].oninput = function () { st.f.q = $["wf-filter-q"].value; renderAll(); };
    $["wf-filter-type"].onchange = function () { st.f.typeId = $["wf-filter-type"].value; renderAll(); };
    $["wf-filter-scope"].onchange = function () { st.f.scope = $["wf-filter-scope"].value; renderAll(); };
    ["wf-backdrop", "wf-drawer-close", "wf-btn-cancel"].forEach(function (id) { $[id].onclick = closeDrw; });
    $["f-wf-code"].oninput = function () { $["f-wf-code"].value = $["f-wf-code"].value.toUpperCase().replace(/[^A-Z0-9_-]/g, ""); };
    $["f-wf-active"].onchange = function () { $["f-wf-active-lbl"].textContent = $["f-wf-active"].checked ? "Active" : "Inactive (Draft)"; };
    $["f-wf-company-id"].onchange = function () { syncCode($["f-wf-company-id"], $["f-wf-company-code"], st.lovs.companies); };
    $["f-wf-unit-id"].onchange = function () { syncCode($["f-wf-unit-id"], $["f-wf-unit-code"], st.lovs.units); };
    $["f-wf-location-id"].onchange = function () { syncCode($["f-wf-location-id"], $["f-wf-location-code"], st.lovs.locations); };
    $["f-wf-dept-id"].onchange = function () { syncCode($["f-wf-dept-id"], $["f-wf-dept-code"], st.lovs.departments); };
    $["f-wf-clear-scope"].onclick = function () { ["f-wf-company-id", "f-wf-company-code", "f-wf-unit-id", "f-wf-unit-code", "f-wf-location-id", "f-wf-location-code", "f-wf-dept-id", "f-wf-dept-code"].forEach(function (id) { $[id].value = ""; }); updSpec(); };

    $["wf-btn-save"].onclick = function () {
      if (st.saving) return; alertBox($["wf-drawer-alert"], "", "");
      var p = {
        workflow_id: st.edId, workflow_code: $["f-wf-code"].value.trim().toUpperCase(), workflow_name: $["f-wf-name"].value.trim(),
        type_id: N($["f-wf-type"].value), version_no: parseInt($["f-wf-version"].value, 10) || 1, priority_no: parseInt($["f-wf-priority"].value, 10) || 100,
        effective_from: $["f-wf-eff-from"].value || st.today, effective_to: $["f-wf-eff-to"].value || null, active_yn: $["f-wf-active"].checked ? "Y" : "N",
        company_id: N($["f-wf-company-id"].value), company_code: $["f-wf-company-code"].value.trim() || null,
        unit_id: N($["f-wf-unit-id"].value), unit_code: $["f-wf-unit-code"].value.trim() || null,
        location_id: N($["f-wf-location-id"].value), location_code: $["f-wf-location-code"].value.trim() || null,
        department_id: N($["f-wf-dept-id"].value), department_code: $["f-wf-dept-code"].value.trim() || null
      };
      st.saving = true; $["wf-btn-save"].disabled = true;
      ajax(cfg.callbacks.save, { f01: apex.server.chunk(JSON.stringify(p)) }, function (r) {
        st.saving = false; $["wf-btn-save"].disabled = false; hydrate(r); closeDrw(); renderAll(); alertBox($["wf-page-alert"], "ok", r.message || "Workflow saved.");
      }, function (e) { st.saving = false; $["wf-btn-save"].disabled = false; alertBox($["wf-drawer-alert"], "err", e); });
    };

    root.addEventListener("click", function (e) {
      var b;
      if ((b = e.target.closest("#wf-status-pills .wf-pill-btn"))) {
        st.f.status = b.getAttribute("data-status");
        [].forEach.call($["wf-status-pills"].querySelectorAll(".wf-pill-btn"), function (x) { x.classList.toggle("active", x === b); });
        renderAll(); return;
      }
      if ((b = e.target.closest("#wf-view-pills .wf-pill-btn"))) {
        st.f.view = b.getAttribute("data-view");
        [].forEach.call($["wf-view-pills"].querySelectorAll(".wf-pill-btn"), function (x) { x.classList.toggle("active", x === b); });
        renderAll(); return;
      }
      b = e.target.closest("[data-a]"); if (!b) return;
      var a = b.getAttribute("data-a"), id = b.getAttribute("data-id");
      if (a === "ed") openDrw(Number(id));
      else if (a === "tog") {
        b.disabled = true; alertBox($["wf-page-alert"], "", "");
        ajax(cfg.callbacks.toggle, { x01: id, x02: b.getAttribute("data-yn") },
          function (r) { hydrate(r); renderAll(); alertBox($["wf-page-alert"], "ok", r.message); },
          function (err) { b.disabled = false; alertBox($["wf-page-alert"], "err", err); });
      } else if (a === "ver") {
        apex.message.confirm("Create a new draft version of this workflow with copied steps and conditions?", function (ok) {
          if (!ok) return;
          b.disabled = true; alertBox($["wf-page-alert"], "", "");
          ajax(cfg.callbacks.newVersion, { x01: id, x02: "Y" },
            function (r) { hydrate(r); renderAll(); alertBox($["wf-page-alert"], "ok", r.message); },
            function (err) { b.disabled = false; alertBox($["wf-page-alert"], "err", err); });
        });
      } else if (a === "del") {
        var wfObj = byId(st.wfs, "workflow_id", id);
        apex.message.confirm('Permanently delete workflow "' + (wfObj ? (wfObj.workflow_name + " v" + wfObj.version_no) : id) + '"? Allowed only when no documents, routes, or approval policies exist.', function (ok) {
          if (!ok) return;
          b.disabled = true; alertBox($["wf-page-alert"], "", "");
          ajax(cfg.callbacks.deleteWorkflow || "DELETE_WORKFLOW", { x01: id },
            function (r) { hydrate(r); renderAll(); alertBox($["wf-page-alert"], "ok", r.message || "Workflow deleted."); },
            function (err) { b.disabled = false; alertBox($["wf-page-alert"], "err", err); });
        });
      }
    });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeDrw(); });
    st.f.view = cfg.defaultView || "cards"; renderAll(); done = true;
  }
  return { init: init };
})();
