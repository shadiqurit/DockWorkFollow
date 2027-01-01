/* Page 101 - Document Types & Number Formats (Oracle APEX 21.2 - Compact < 20KB) */
window.DFDocumentTypesPage = (function () {
  "use strict";
  var cfg, root, $ = {}, done = false;
  var st = {
    today: "", page109Url: "", isSuperAdmin: false, kpis: {}, types: [], fmts: [], companies: [], locations: [],
    tab: "studio", selId: null, fStatus: "ALL", q: "", dq: "", dType: "", dComp: "", dReset: "ALL",
    edTypeId: null, edFmtId: null, prefixManual: false, saving: false
  };

  var E = function (v) { return apex.util.escapeHTML(v == null ? "" : String(v)); };
  var N = function (v) { return (v == null || String(v).trim() === "") ? null : (isNaN(Number(v)) ? null : Number(v)); };
  var byId = function (a, k, id) { var n = N(id); if (n === null) return null; for (var i = 0; i < a.length; i++) if (Number(a[i][k]) === n) return a[i]; return null; };
  var fmtsOf = function (tid) { return st.fmts.filter(function (f) { return Number(f.type_id) === Number(tid); }); };
  var codeOf = function (a, id) { var r = byId(a, "id", id); return r ? (r.code || "") : ""; };
  var B = function (cls, act, id, lbl, ex) { return '<button type="button" class="dt-btn ' + cls + '" data-a="' + act + '" data-id="' + E(id) + '"' + (ex || "") + ">" + lbl + "</button>"; };
  var S = function (cls, txt) { return '<span class="dt-b ' + cls + '">' + txt + "</span>"; };

  function fillSel(el, items, ph, sel, lFn, vFn) {
    el.innerHTML = '<option value="">' + E(ph) + "</option>" + items.map(function (it) {
      var v = String(vFn(it));
      return '<option value="' + E(v) + '"' + (sel != null && String(sel) === v ? " selected" : "") + ">" + E(lFn(it)) + "</option>";
    }).join("");
  }

  function fmtNo(o) {
    var mask = (o.mask || "").trim() || "{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}";
    var pref = ((o.prefix || "DOC").trim() || "DOC").toUpperCase();
    var w = Math.min(12, Math.max(1, parseInt(o.width, 10) || 5));
    var s = String(Math.max(1, parseInt(o.seq, 10) || 1));
    while (s.length < w) s = "0" + s;
    var m = /^(\d{4})-(\d{2})/.exec(o.dateStr || st.today || "");
    var yyyy = m ? m[1] : String(new Date().getFullYear());
    var yyyymm = m ? (m[1] + m[2]) : (yyyy + String(new Date().getMonth() + 1).padStart(2, "0"));
    var cc = o.compCode || (o.compId != null ? (codeOf(st.companies, o.compId) || ("C" + o.compId)) : "");
    var lc = o.locCode || (o.locId != null ? (codeOf(st.locations, o.locId) || ("L" + o.locId)) : "");
    return mask.replace(/\{PREFIX\}/g, pref).replace(/\{COMP\}/g, cc.toUpperCase())
      .replace(/\{LOC\}/g, lc.toUpperCase()).replace(/\{YYYYMM\}/g, yyyymm)
      .replace(/\{YYYY\}/g, yyyy).replace(/\{SEQ\}/g, s).replace(/-{2,}/g, "-").replace(/^-+|-+$/g, "");
  }

  function msgBox(el, kind, msg) {
    if (!msg) { el.className = "dt-alert"; el.innerHTML = ""; return; }
    el.className = "dt-alert show " + ({ ok: "dt-alert-ok", warn: "dt-alert-warn", info: "dt-alert-info" }[kind] || "dt-alert-err");
    el.innerHTML = "<span>" + E(msg) + "</span>";
  }

  function badge(t) {
    if (t.active_yn !== "Y") return S("dt-b-mu", "Inactive");
    if (t.readiness_status === "MISSING_FORMAT") return S("dt-b-er", "No Format");
    if (t.readiness_status === "MISSING_WORKFLOW") return S("dt-b-wn", "No Workflow");
    return S("dt-b-ok", "Ready");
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
    if (Array.isArray(d.doc_types)) st.types = d.doc_types;
    if (Array.isArray(d.number_formats)) st.fmts = d.number_formats;
    if (st.selId !== null && !byId(st.types, "type_id", st.selId)) st.selId = null;
    if (st.selId === null && st.types.length) st.selId = st.types[0].type_id;
  }

  function fmtBtns(f) {
    var tog = f.active_yn === "Y" ? "N" : "Y";
    var del = st.isSuperAdmin ? B("dt-btn-xs dt-btn-rss", "del-f", f.number_format_id, "Delete", f.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: serial numbers already issued"') : "";
    return B("dt-btn-xs", "ed-f", f.number_format_id, "Edit") +
      B("dt-btn-xs", "cl-f", f.number_format_id, "Clone") +
      B("dt-btn-xs " + (f.active_yn === "Y" ? "dt-btn-rss" : "dt-btn-ems"), "tog-f", f.number_format_id, f.active_yn === "Y" ? "Disable" : "Enable", ' data-yn="' + tog + '"') + del;
  }

  var tLbl = function (t) { return t.type_name + " (" + t.type_code + ")"; };
  var tId = function (t) { return t.type_id; };
  var oLbl = function (r) { return r.label; };
  var oId = function (r) { return r.id; };

  function renderAll() {
    var k = st.kpis;
    $["dt-kv-types"].textContent = k.total_types || 0;
    $["dt-ks-types"].textContent = (k.active_types || 0) + " active (" + (k.total_documents || 0) + " docs)";
    $["dt-kv-pur"].textContent = k.purchase_types || 0;
    $["dt-kv-fmt"].textContent = k.active_formats || 0;
    $["dt-ks-fmt"].textContent = (k.scoped_counters || 0) + " scoped counters";
    $["dt-kv-attn"].textContent = k.missing_setup || 0;
    $["dt-tc-types"].textContent = k.total_types || 0;
    $["dt-tc-fmts"].textContent = k.total_formats || 0;

    fillSel($["dt-dtype"], st.types, "All Types", st.dType, tLbl, tId);
    fillSel($["dt-dcomp"], st.companies, "All Companies", st.dComp, oLbl, oId);
    fillSel($["sim-type"], st.types, "-- Select Type --", $["sim-type"].value || st.selId, tLbl, tId);
    fillSel($["sim-comp"], st.companies, "Global / Any Company", $["sim-comp"].value, oLbl, oId);
    fillSel($["sim-loc"], st.locations, "Global / Any Location", $["sim-loc"].value, oLbl, oId);
    if (!$["sim-date"].value && st.today) $["sim-date"].value = st.today;
    renderList(); renderDetail(); renderDir(); renderSim();
  }

  function renderList() {
    var q = st.q.trim().toLowerCase();
    var rows = st.types.filter(function (t) {
      if (st.fStatus === "ACTIVE" && t.active_yn !== "Y") return false;
      if (st.fStatus === "INACTIVE" && t.active_yn !== "N") return false;
      if (st.fStatus === "PURCHASE" && t.is_purchase_yn !== "Y") return false;
      if (st.fStatus === "ATTENTION" && !(t.active_yn === "Y" && t.readiness_status !== "READY")) return false;
      return !q || [t.type_code, t.type_name, t.number_prefix, t.description].join(" ").toLowerCase().indexOf(q) !== -1;
    });
    $["dt-list-cnt"].textContent = rows.length + " of " + st.types.length;
    $["dt-list"].innerHTML = !rows.length ? '<div class="dt-empty">No matching document types.</div>' : rows.map(function (t) {
      var cls = "dt-card" + (Number(t.type_id) === Number(st.selId) ? " sel" : "") + (t.active_yn !== "Y" ? " off" : "");
      return '<div class="' + cls + '" data-a="sel" data-id="' + E(t.type_id) + '">' +
        '<div class="dt-row" style="justify-content:space-between;align-items:flex-start;"><div><b>' + E(t.type_name) + '</b><div class="dt-row" style="margin-top:4px;"><span class="dt-code">' + E(t.type_code) + '</span><span class="dt-help">Prefix: <b class="dt-mono">' + E(t.number_prefix) + "</b></span>" + (t.is_purchase_yn === "Y" ? S("dt-b-vi", "Purchase") : "") + "</div></div>" + badge(t) + "</div>" +
        '<div class="dt-row dt-help" style="margin-top:5px;"><span>' + E(t.active_format_count) + " fmt</span><span>" + E(t.active_workflow_count) + " wf</span><span>" + E(t.document_count) + " docs</span>" + (Number(t.document_count) > 0 ? '<span class="fa fa-lock"></span>' : "") + "</div></div>";
    }).join("");
  }

  function renderDetail() {
    var t = byId(st.types, "type_id", st.selId);
    if (!t) { $["dt-detail"].innerHTML = '<div class="dt-empty">Select a document type or click <b>New Type</b>.</div>'; return; }
    var fmts = fmtsOf(t.type_id), locked = Number(t.document_count) > 0, tog = t.active_yn === "Y" ? "N" : "Y";
    var delT = st.isSuperAdmin ? B("dt-btn-sm dt-btn-rss", "del-t", t.type_id, "Delete", t.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: documents, workflows, or issued serials exist"') : "";
    var h = '<div class="dt-det-hd"><div><div class="dt-row"><span class="dt-code">' + E(t.type_code) + '</span><strong style="font-size:17px;">' + E(t.type_name) + "</strong>" + badge(t) + (locked ? S("dt-b-cy", "Protected") : "") + '</div><p class="dt-sub">' + E(t.description || "No description provided.") + '</p></div><div class="dt-row">' +
      B("dt-btn-sm", "ed-t", t.type_id, "Edit") + B("dt-btn-sm dt-btn-ins", "test-t", t.type_id, "Test No") +
      B("dt-btn-sm " + (t.active_yn === "Y" ? "dt-btn-rss" : "dt-btn-ems"), "tog-t", t.type_id, t.active_yn === "Y" ? "Deactivate" : "Activate", ' data-yn="' + tog + '"') + delT +
      '</div></div><div class="dt-det-bd">';

    if (t.active_yn === "Y" && t.has_global_template_yn !== "Y") {
      h += '<div class="dt-alert show dt-alert-warn" style="margin:0;justify-content:space-between;flex-wrap:wrap;"><span><b>Missing Global Format:</b> Submissions need an active template.</span>' + B("dt-btn-xs dt-btn-in", "prov", t.type_id, "Auto-Create Default") + "</div>";
    }
    if (t.active_yn === "Y" && Number(t.active_workflow_count) === 0) {
      h += '<div class="dt-alert show dt-alert-info" style="margin:0;justify-content:space-between;flex-wrap:wrap;"><span><b>No Active Workflow:</b> Configure on Page 109 before submission.</span>' + (st.page109Url ? '<a href="' + E(st.page109Url) + '" class="dt-btn dt-btn-xs dt-btn-pr">Open Workflows</a>' : "") + "</div>";
    }
    h += '<div class="dt-caps">' +
      '<div class="dt-cap' + (t.is_purchase_yn === "Y" ? " pur" : "") + '"><b>Procurement</b><div class="dt-help">' + (t.is_purchase_yn === "Y" ? "Enabled" : "Standard") + "</div></div>" +
      '<div class="dt-cap' + (t.allow_review_yn === "Y" ? " on" : "") + '"><b>Review</b><div class="dt-help">' + (t.allow_review_yn === "Y" ? "Allowed" : "Disabled") + "</div></div>" +
      '<div class="dt-cap' + (t.allow_return_yn === "Y" ? " on" : "") + '"><b>Return</b><div class="dt-help">' + (t.allow_return_yn === "Y" ? "Allowed" : "Disabled") + "</div></div>" +
      '<div class="dt-cap' + (t.allow_distribution_yn === "Y" ? " on" : "") + '"><b>Distribution</b><div class="dt-help">' + (t.allow_distribution_yn === "Y" ? "Allowed" : "Disabled") + "</div></div></div>";

    h += '<div class="dt-row" style="justify-content:space-between;"><b>Number Formats &amp; Counters (' + fmts.length + ')</b><div class="dt-row">' +
      (t.has_global_template_yn !== "Y" ? B("dt-btn-xs dt-btn-ems", "prov", t.type_id, "Auto-Create Default") : "") +
      B("dt-btn-xs dt-btn-in", "add-f", t.type_id, "+ Add Format") + "</div></div>";

    h += !fmts.length ? '<div class="dt-empty" style="border:1px dashed var(--bds);border-radius:10px;">No number formats configured yet.</div>' : fmts.map(function (f) {
      var glb = f.scope_kind === "GLOBAL_TEMPLATE";
      return '<div class="dt-fmt-card' + (glb ? " glb" : "") + (f.active_yn !== "Y" ? " off" : "") + '"><div><div class="dt-row">' + S(glb ? "dt-b-in" : "dt-b-cy", glb ? "Global" : "Scoped") + "<b>" + E(f.scope_summary) + "</b>" + (f.active_yn !== "Y" ? S("dt-b-mu", "Inactive") : "") + '</div>' +
        '<div class="dt-row dt-help" style="margin-top:4px;"><span>Mask: <b class="dt-mono">' + E(f.format_mask) + '</b></span><span>Prefix: <b class="dt-mono">' + E(f.prefix) + "</b></span><span>" + E(f.reset_type) + "/" + E(f.sequence_width) + "d</span><span>Last: <b>" + E(f.last_number || 0) + "</b> (" + E(f.last_period || "fresh") + ")</span></div>" +
        '<div style="margin-top:4px;"><span class="dt-sample">Next: ' + E(f.sample_next_no) + '</span></div></div><div class="dt-row">' + fmtBtns(f) + "</div></div>";
    }).join("");

    h += '<div class="dt-help" style="border-top:1px solid var(--bd);padding-top:8px;">Prefix: <b class="dt-mono">' + E(t.number_prefix) + "</b> | Docs: <b>" + E(t.document_count) + "</b> | Workflows: <b>" + E(t.active_workflow_count) + "/" + E(t.workflow_count) + "</b> | Created: " + E(t.created_by || "-") + " (" + E(t.created_at || "-") + ")</div></div>";
    $["dt-detail"].innerHTML = h;
  }

  function renderDir() {
    var q = st.dq.trim().toLowerCase();
    var rows = st.fmts.filter(function (f) {
      if (st.dType && String(f.type_id) !== String(st.dType)) return false;
      if (st.dComp && String(f.company_id || "") !== String(st.dComp)) return false;
      if (st.dReset !== "ALL" && f.reset_type !== st.dReset) return false;
      return !q || [f.type_code, f.type_name, f.prefix, f.format_mask, f.scope_summary, f.sample_next_no].join(" ").toLowerCase().indexOf(q) !== -1;
    });
    $["dt-dcnt"].textContent = rows.length + " of " + st.fmts.length + " formats";
    $["dt-dtbl"].innerHTML = !rows.length ? '<div class="dt-empty">No matching number formats.</div>' :
      '<table class="dt-tbl"><thead><tr><th>Type</th><th>Scope</th><th>Mask</th><th>Reset</th><th>Counter</th><th>Next</th><th>Status</th><th></th></tr></thead><tbody>' +
      rows.map(function (f) {
        return "<tr><td><b>" + E(f.type_name) + '</b> <span class="dt-code">' + E(f.type_code) + "</span></td><td>" + E(f.scope_summary) + '</td><td class="dt-mono">' + E(f.format_mask) + "</td><td>" + E(f.reset_type) + " (" + E(f.sequence_width) + "d)</td><td><b>" + E(f.last_number || 0) + '</b> <span class="dt-help">' + E(f.last_period || "fresh") + '</span></td><td><span class="dt-sample">' + E(f.sample_next_no) + "</span></td><td>" + S(f.active_yn === "Y" ? "dt-b-ok" : "dt-b-mu", f.active_yn === "Y" ? "Active" : "Inactive") + '</td><td><div class="dt-row">' + fmtBtns(f) + "</div></td></tr>";
      }).join("") + "</tbody></table>";
  }

  function renderSim() {
    var tid = N($["sim-type"].value), cid = N($["sim-comp"].value), lid = N($["sim-loc"].value), dt = $["sim-date"].value || st.today;
    if (tid === null) { $["dt-sim-out"].innerHTML = "Select a Document Type to preview the generated number."; return; }
    var list = fmtsOf(tid), exact = null, best = null, bestSp = -1;
    list.forEach(function (f) {
      if ((f.company_id || null) === cid && (f.location_id || null) === lid) exact = f;
      if (f.active_yn === "Y" && (f.company_id == null || f.company_id === cid) && (f.location_id == null || f.location_id === lid)) {
        var sp = (f.company_id != null ? 2 : 0) + (f.location_id != null ? 1 : 0);
        if (sp > bestSp) { bestSp = sp; best = f; }
      }
    });
    if (exact && exact.active_yn !== "Y") { $["dt-sim-out"].innerHTML = S("dt-b-er", "Blocked") + " Exact scoped format is inactive."; return; }
    var src = exact || best;
    if (!src) { $["dt-sim-out"].innerHTML = S("dt-b-er", "No Active Format") + " " + B("dt-btn-xs dt-btn-in", "prov", tid, "Provision Default"); return; }
    var mask = src.format_mask;
    if (!exact && (cid !== null || lid !== null) && mask.indexOf("{COMP}") === -1 && mask.indexOf("{LOC}") === -1) mask = "{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}";
    var m = /^(\d{4})-(\d{2})/.exec(dt || ""), per = src.reset_type === "MONTHLY" ? (m ? m[1] + m[2] : "") : (src.reset_type === "YEARLY" ? (m ? m[1] : "") : "ALL");
    var seq = exact ? ((exact.last_period === per) ? (Number(exact.last_number || 0) + 1) : 1) : 1;
    var gen = fmtNo({ mask: mask, prefix: src.prefix, width: src.sequence_width, seq: seq, compId: cid, locId: lid, compCode: exact ? exact.company_code : null, locCode: exact ? exact.location_code : null, dateStr: dt });
    $["dt-sim-out"].innerHTML = '<div class="dt-row" style="justify-content:space-between;"><div>' + S(exact ? "dt-b-ok" : "dt-b-pr", exact ? "Exact Counter" : "Auto-Provisions") + ' <span class="dt-num-box">' + E(gen) + '</span> <span class="dt-help">Next #' + E(seq) + " (" + E(src.reset_type) + ")</span></div>" +
      (exact ? B("dt-btn-xs", "ed-f", exact.number_format_id, "Edit") : B("dt-btn-xs dt-btn-ins", "sim-ov", "", "Create Override")) + "</div>";
  }

  function closeDrw() {
    $["dt-bdp"].classList.remove("open");
    ["dt-type-drw", "dt-fmt-drw"].forEach(function (id) { $[id].classList.remove("open"); $[id].setAttribute("aria-hidden", "true"); });
  }
  function updTypePrev() {
    $["ft-prev"].textContent = fmtNo({ mask: $["ft-mask"].value, prefix: $["ft-prefix"].value || $["ft-code"].value || "DOC", width: $["ft-width"].value, seq: 1, compCode: "COMP", locCode: "LOC" });
  }
  function openTypeDrw(id) {
    closeDrw(); msgBox($["dt-td-err"], "", ""); msgBox($["dt-td-lock"], "", ""); st.prefixManual = false;
    var t = id != null ? byId(st.types, "type_id", id) : null;
    st.edTypeId = t ? t.type_id : null;
    $["dt-td-title"].textContent = t ? ("Edit Type: " + t.type_code) : "New Document Type";
    $["ft-code"].value = t ? t.type_code : ""; $["ft-prefix"].value = t ? t.number_prefix : "";
    $["ft-name"].value = t ? t.type_name : ""; $["ft-desc"].value = t ? (t.description || "") : "";
    $["ft-active"].checked = !t || t.active_yn === "Y"; $["ft-pur"].checked = !!(t && t.is_purchase_yn === "Y");
    $["ft-rev"].checked = !t || t.allow_review_yn === "Y"; $["ft-ret"].checked = !t || t.allow_return_yn === "Y"; $["ft-dist"].checked = !t || t.allow_distribution_yn === "Y";
    var locked = !!(t && Number(t.document_count) > 0);
    $["ft-code"].disabled = locked; $["ft-pur"].disabled = locked;
    if (locked) msgBox($["dt-td-lock"], "info", "Code & Procurement Mode locked (" + t.document_count + " document(s) exist).");
    $["dt-td-auto-sec"].style.display = t ? "none" : "grid";
    var glb = t ? fmtsOf(t.type_id).filter(function (f) { return f.company_id == null && f.location_id == null; })[0] : null;
    $["dt-td-sync-wrap"].style.display = (t && glb && Number(glb.last_number || 0) === 0) ? "flex" : "none";
    $["ft-sync"].checked = true; $["ft-auto"].checked = true; $["dt-td-auto-body"].style.display = "grid";
    $["ft-mask"].value = "{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}"; $["ft-reset"].value = "MONTHLY"; $["ft-width"].value = "5";
    updTypePrev(); $["dt-bdp"].classList.add("open"); $["dt-type-drw"].classList.add("open"); $["dt-type-drw"].setAttribute("aria-hidden", "false");
  }
  function updFmtPrev() {
    var cid = N($["ff-comp"].value), lid = N($["ff-loc"].value), cur = st.edFmtId ? byId(st.fmts, "number_format_id", st.edFmtId) : null;
    $["ff-scope-b"].textContent = (cid === null && lid === null) ? "Global Default" : (cid !== null && lid !== null ? "Co + Loc" : (cid !== null ? "Company" : "Location"));
    $["ff-prev"].textContent = fmtNo({ mask: $["ff-mask"].value, prefix: $["ff-prefix"].value || "DOC", width: $["ff-width"].value, seq: cur ? cur.next_seq_number : 1, compId: cid, locId: lid, compCode: cid === null ? "COMP" : null, locCode: lid === null ? "LOC" : null });
  }
  function openFmtDrw(o) {
    o = o || {}; closeDrw(); msgBox($["dt-fd-err"], "", ""); msgBox($["dt-fd-lock"], "", "");
    fillSel($["ff-type"], st.types, "-- Select Type --", null, tLbl, tId);
    fillSel($["ff-comp"], st.companies, "All Companies (Global)", null, oLbl, oId);
    fillSel($["ff-loc"], st.locations, "All Locations (Global)", null, oLbl, oId);
    var ex = o.fmtId ? byId(st.fmts, "number_format_id", o.fmtId) : null, clone = !!(o.clone && ex);
    st.edFmtId = (ex && !clone) ? ex.number_format_id : null;
    var tObj = byId(st.types, "type_id", ex ? ex.type_id : (o.typeId != null ? o.typeId : st.selId));
    $["dt-fd-title"].textContent = st.edFmtId ? "Edit Number Format" : (clone ? "Clone Number Format" : "New Number Format");
    $["ff-type"].value = tObj ? String(tObj.type_id) : "";
    $["ff-comp"].value = (ex && !clone) ? (ex.company_id != null ? String(ex.company_id) : "") : (o.compId != null ? String(o.compId) : "");
    $["ff-loc"].value = (ex && !clone) ? (ex.location_id != null ? String(ex.location_id) : "") : (o.locId != null ? String(o.locId) : "");
    $["ff-prefix"].value = ex ? ex.prefix : (tObj ? tObj.number_prefix : "");
    $["ff-reset"].value = ex ? ex.reset_type : "MONTHLY"; $["ff-width"].value = String(ex ? ex.sequence_width : 5);
    $["ff-mask"].value = ex ? ex.format_mask : "{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}";
    $["ff-active"].checked = (!ex || clone) ? true : ex.active_yn === "Y";
    var locked = !!(st.edFmtId && Number(ex.last_number || 0) > 0);
    $["ff-type"].disabled = locked; $["ff-comp"].disabled = locked; $["ff-loc"].disabled = locked;
    if (locked) msgBox($["dt-fd-lock"], "info", "Scope locked (Last Serial #" + ex.last_number + " in " + (ex.last_period || "-") + ").");
    updFmtPrev(); $["dt-bdp"].classList.add("open"); $["dt-fmt-drw"].classList.add("open"); $["dt-fmt-drw"].setAttribute("aria-hidden", "false");
  }
  function setTab(t) {
    st.tab = t === "formats" ? "formats" : "studio";
    $["dt-tab-studio"].style.display = st.tab === "studio" ? "grid" : "none";
    $["dt-tab-formats"].style.display = st.tab === "formats" ? "block" : "none";
    [].forEach.call($["dt-tabs"].querySelectorAll(".dt-tab"), function (b) { b.classList.toggle("active", b.getAttribute("data-tab") === st.tab); });
  }
  function setFilter(f) {
    st.fStatus = f;
    [].forEach.call($["dt-pills"].querySelectorAll(".dt-pill"), function (b) { b.classList.toggle("active", b.getAttribute("data-f") === f); });
    renderList();
  }
  function runBtn(btn, proc, params) {
    btn.disabled = true; msgBox($["dt-page-alert"], "", "");
    ajax(proc, params, function (r) { btn.disabled = false; hydrate(r); renderAll(); msgBox($["dt-page-alert"], "ok", r.message || "Updated."); },
      function (e) { btn.disabled = false; msgBox($["dt-page-alert"], "err", e); });
  }

  function init(options) {
    if (done) return;
    cfg = Object.assign({ rootId: "df-dt-root", initDataId: "df-dt-init-data", defaultTab: "studio", callbacks: {} }, options || {});
    root = document.getElementById(cfg.rootId);
    if (!root) return;
    [].forEach.call(root.querySelectorAll("[id]"), function (el) { $[el.id] = el; });
    var bootEl = document.getElementById(cfg.initDataId);
    if (bootEl && bootEl.textContent) {
      try {
        var b = JSON.parse(bootEl.textContent);
        st.today = b.today || ""; st.page109Url = b.page109_url || "";
        st.companies = b.companies || []; st.locations = b.locations || [];
        hydrate(b);
      } catch (e) { console.error(e); }
    }
    if (st.page109Url && $["dt-link-p109"]) $["dt-link-p109"].href = st.page109Url;

    $["dt-btn-sim"].onclick = function () { $["dt-sim"].classList.toggle("open"); renderSim(); };
    $["dt-btn-new-type"].onclick = function () { openTypeDrw(null); };
    $["dt-btn-new-fmt"].onclick = function () { openFmtDrw({ typeId: st.selId }); };
    $["dt-btn-refresh"].onclick = function () { runBtn($["dt-btn-refresh"], cfg.callbacks.list, {}); };
    $["dt-kpi-types"].onclick = function () { setTab("studio"); setFilter("ALL"); };
    $["dt-kpi-pur"].onclick = function () { setTab("studio"); setFilter("PURCHASE"); };
    $["dt-kpi-fmt"].onclick = function () { setTab("formats"); };
    $["dt-kpi-attn"].onclick = function () { setTab("studio"); setFilter("ATTENTION"); };
    $["dt-sim-reset"].onclick = function () { $["sim-comp"].value = ""; $["sim-loc"].value = ""; $["sim-date"].value = st.today; renderSim(); };
    ["sim-type", "sim-comp", "sim-loc", "sim-date"].forEach(function (id) { $[id].onchange = renderSim; });
    $["dt-q"].oninput = function () { st.q = $["dt-q"].value; renderList(); };
    $["dt-dq"].oninput = function () { st.dq = $["dt-dq"].value; renderDir(); };
    $["dt-dtype"].onchange = function () { st.dType = $["dt-dtype"].value; renderDir(); };
    $["dt-dcomp"].onchange = function () { st.dComp = $["dt-dcomp"].value; renderDir(); };
    $["dt-dreset"].onchange = function () { st.dReset = $["dt-dreset"].value; renderDir(); };
    ["dt-bdp", "dt-td-close", "dt-td-cancel", "dt-fd-close", "dt-fd-cancel"].forEach(function (id) { $[id].onclick = closeDrw; });

    $["ft-code"].oninput = function () { $["ft-code"].value = $["ft-code"].value.toUpperCase().replace(/[^A-Z0-9_-]/g, ""); if (st.edTypeId === null && !st.prefixManual) $["ft-prefix"].value = $["ft-code"].value; updTypePrev(); };
    $["ft-prefix"].oninput = function () { st.prefixManual = true; $["ft-prefix"].value = $["ft-prefix"].value.toUpperCase().replace(/[^A-Z0-9_-]/g, ""); updTypePrev(); };
    $["ft-auto"].onchange = function () { $["dt-td-auto-body"].style.display = $["ft-auto"].checked ? "grid" : "none"; };
    $["ft-mask"].oninput = $["ft-reset"].onchange = $["ft-width"].oninput = updTypePrev;
    $["ff-type"].onchange = function () { var t = byId(st.types, "type_id", $["ff-type"].value); if (t && st.edFmtId === null) $["ff-prefix"].value = t.number_prefix; updFmtPrev(); };
    $["ff-prefix"].oninput = function () { $["ff-prefix"].value = $["ff-prefix"].value.toUpperCase().replace(/[^A-Z0-9_-]/g, ""); updFmtPrev(); };
    $["ff-comp"].onchange = $["ff-loc"].onchange = $["ff-reset"].onchange = $["ff-width"].oninput = $["ff-mask"].oninput = updFmtPrev;

    $["dt-td-save"].onclick = function () {
      if (st.saving) return; msgBox($["dt-td-err"], "", "");
      var p = {
        type_id: st.edTypeId, type_code: $["ft-code"].value.trim().toUpperCase(), type_name: $["ft-name"].value.trim(),
        description: $["ft-desc"].value.trim() || null, number_prefix: $["ft-prefix"].value.trim().toUpperCase(),
        is_purchase_yn: $["ft-pur"].checked ? "Y" : "N", allow_review_yn: $["ft-rev"].checked ? "Y" : "N",
        allow_return_yn: $["ft-ret"].checked ? "Y" : "N", allow_distribution_yn: $["ft-dist"].checked ? "Y" : "N",
        active_yn: $["ft-active"].checked ? "Y" : "N", auto_create_format: (st.edTypeId === null && $["ft-auto"].checked) ? "Y" : "N",
        default_format_mask: $["ft-mask"].value.trim(), default_reset_type: $["ft-reset"].value, default_seq_width: parseInt($["ft-width"].value, 10) || 5,
        sync_global_prefix: (st.edTypeId !== null && $["ft-sync"].checked) ? "Y" : "N"
      };
      st.saving = true; $["dt-td-save"].disabled = true;
      ajax(cfg.callbacks.saveType, { f01: apex.server.chunk(JSON.stringify(p)) }, function (r) {
        st.saving = false; $["dt-td-save"].disabled = false; hydrate(r); if (r.type_id) st.selId = r.type_id;
        closeDrw(); renderAll(); msgBox($["dt-page-alert"], "ok", r.message || "Saved.");
      }, function (e) { st.saving = false; $["dt-td-save"].disabled = false; msgBox($["dt-td-err"], "err", e); });
    };
    $["dt-fd-save"].onclick = function () {
      if (st.saving) return; msgBox($["dt-fd-err"], "", "");
      var cid = N($["ff-comp"].value), lid = N($["ff-loc"].value), tid = N($["ff-type"].value);
      var p = {
        number_format_id: st.edFmtId, type_id: tid, company_id: cid, company_code: codeOf(st.companies, cid) || null,
        location_id: lid, location_code: codeOf(st.locations, lid) || null, prefix: $["ff-prefix"].value.trim().toUpperCase(),
        reset_type: $["ff-reset"].value, format_mask: $["ff-mask"].value.trim(), sequence_width: parseInt($["ff-width"].value, 10) || 5,
        active_yn: $["ff-active"].checked ? "Y" : "N"
      };
      st.saving = true; $["dt-fd-save"].disabled = true;
      ajax(cfg.callbacks.saveFormat, { f01: apex.server.chunk(JSON.stringify(p)) }, function (r) {
        st.saving = false; $["dt-fd-save"].disabled = false; hydrate(r); if (tid) st.selId = tid;
        closeDrw(); renderAll(); msgBox($["dt-page-alert"], "ok", r.message || "Saved.");
      }, function (e) { st.saving = false; $["dt-fd-save"].disabled = false; msgBox($["dt-fd-err"], "err", e); });
    };

    root.addEventListener("click", function (e) {
      var b;
      if ((b = e.target.closest(".dt-tab"))) { setTab(b.getAttribute("data-tab")); return; }
      if ((b = e.target.closest(".dt-pill"))) { setFilter(b.getAttribute("data-f")); return; }
      if ((b = e.target.closest(".dt-tok"))) { var inp = $[b.parentNode.getAttribute("data-tok-target")]; if (inp) { inp.value += b.textContent; inp.dispatchEvent(new Event("input")); inp.focus(); } return; }
      b = e.target.closest("[data-a]"); if (!b) return;
      var a = b.getAttribute("data-a"), id = b.getAttribute("data-id");
      if (a === "sel") { st.selId = Number(id); renderList(); renderDetail(); }
      else if (a === "ed-t") openTypeDrw(Number(id));
      else if (a === "test-t") { $["dt-sim"].classList.add("open"); $["sim-type"].value = id; renderSim(); }
      else if (a === "add-f") openFmtDrw({ typeId: Number(id) });
      else if (a === "ed-f") openFmtDrw({ fmtId: Number(id) });
      else if (a === "cl-f") openFmtDrw({ fmtId: Number(id), clone: true });
      else if (a === "sim-ov") openFmtDrw({ typeId: N($["sim-type"].value), compId: N($["sim-comp"].value), locId: N($["sim-loc"].value) });
      else if (a === "prov") runBtn(b, cfg.callbacks.provisionDefault, { x01: id });
      else if (a === "tog-t") runBtn(b, cfg.callbacks.toggleType, { x01: id, x02: b.getAttribute("data-yn") });
      else if (a === "tog-f") runBtn(b, cfg.callbacks.toggleFormat, { x01: id, x02: b.getAttribute("data-yn") });
      else if (a === "del-t") {
        var dtObj = byId(st.types, "type_id", id);
        apex.message.confirm('Permanently delete document type "' + (dtObj ? dtObj.type_name : id) + '"? This is allowed only when no documents, workflows, or serial numbers exist.', function (ok) {
          if (ok) runBtn(b, cfg.callbacks.deleteType || "DELETE_DOC_TYPE", { x01: id });
        });
      }
      else if (a === "del-f") {
        apex.message.confirm("Permanently delete this unused number format?", function (ok) {
          if (ok) runBtn(b, cfg.callbacks.deleteFormat || "DELETE_NUMBER_FORMAT", { x01: id });
        });
      }
    });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeDrw(); });
    setTab(cfg.defaultTab); renderAll(); done = true;
  }
  return { init: init };
})();
