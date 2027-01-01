/* Page 104 - Workflow Roles Master (Oracle APEX 21.2 - Compact, safe inline or Static File) */
window.DFRolesPage = (function () {
  "use strict";
  var cfg, root, $ = {}, done = false;
  var st = { p105Url: "", p109Url: "", isSuperAdmin: false, kpis: {}, roles: [], q: "", filter: "ALL", edId: null, saving: false };

  var E = function (v) { return apex.util.escapeHTML(v == null ? "" : String(v)); };
  var byId = function (id) { for (var i = 0; i < st.roles.length; i++) if (Number(st.roles[i].role_id) === Number(id)) return st.roles[i]; return null; };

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
  }

  function p105Link(roleId) {
    if (!st.p105Url) return "#";
    return st.p105Url.split("#")[0] + "#role=" + encodeURIComponent(roleId);
  }

  function render() {
    var k = st.kpis;
    $["rl-kv-total"].textContent = k.total_roles || 0;
    $["rl-ks-active"].textContent = (k.active_roles || 0) + " active roles";
    $["rl-kv-cov"].textContent = k.covered_roles || 0;
    $["rl-kv-un"].textContent = k.unassigned_roles || 0;
    $["rl-kv-asg"].textContent = k.curr_assignments || 0;

    var q = st.q.trim().toLowerCase();
    var rows = st.roles.filter(function (r) {
      if (st.filter === "ACTIVE" && r.active_yn !== "Y") return false;
      if (st.filter === "INACTIVE" && r.active_yn !== "N") return false;
      if (st.filter === "UNASSIGNED" && r.coverage_status !== "UNASSIGNED") return false;
      if (st.filter === "SYSTEM" && r.is_system_role_yn !== "Y") return false;
      return !q || (r.role_code + " " + r.role_name).toLowerCase().indexOf(q) !== -1;
    });
    $["rl-cnt"].textContent = rows.length + " of " + st.roles.length + " roles";

    if (!rows.length) {
      $["rl-tbl"].innerHTML = '<div class="rl-empty">No matching workflow roles found.</div>';
      return;
    }

    $["rl-tbl"].innerHTML = '<table class="rl-tbl"><thead><tr><th>Role</th><th>Coverage</th><th>Active Assignees</th><th>Workflow / Rule Usage</th><th>Created</th><th style="text-align:right;">Actions</th></tr></thead><tbody>' +
      rows.map(function (r) {
        var tog = r.active_yn === "Y" ? "N" : "Y";
        var covB = r.coverage_status === "COVERED" ? '<span class="rl-b rl-b-ok">Covered</span>'
          : (r.coverage_status === "UNASSIGNED" ? '<span class="rl-b rl-b-wn">Unassigned</span>' : '<span class="rl-b rl-b-mu">Inactive</span>');
        var usage = Number(r.workflow_step_usage_count || 0) + Number(r.approval_step_usage_count || 0);
        return "<tr>" +
          '<td><div><b>' + E(r.role_name) + '</b></div><div class="rl-row" style="margin-top:3px;"><span class="rl-code">' + E(r.role_code) + "</span>" +
            (r.is_system_role_yn === "Y" ? '<span class="rl-b rl-b-vi">System</span>' : "") +
            (r.code_locked_yn === "Y" ? '<span class="rl-help" title="Code locked"><span class="fa fa-lock"></span></span>' : "") + "</div></td>" +
          "<td>" + covB + "</td>" +
          '<td><b>' + E(r.current_assignment_count) + '</b> <span class="rl-help">/ ' + E(r.total_assignment_count) + " total</span></td>" +
          '<td><b>' + E(usage) + '</b> <span class="rl-help">steps (' + E(r.route_usage_count) + " routes)</span></td>" +
          '<td class="rl-help">' + E(r.created_by || "-") + "<br>" + E(r.created_at || "-") + "</td>" +
          '<td style="text-align:right;white-space:nowrap;"><div class="rl-row" style="justify-content:flex-end;">' +
            '<a href="' + E(p105Link(r.role_id)) + '" class="rl-btn rl-btn-xs rl-btn-ins">Assignees</a>' +
            '<button type="button" class="rl-btn rl-btn-xs" data-a="ed" data-id="' + E(r.role_id) + '">Edit</button>' +
            '<button type="button" class="rl-btn rl-btn-xs ' + (r.active_yn === "Y" ? "rl-btn-rss" : "rl-btn-ems") + '" data-a="tog" data-id="' + E(r.role_id) + '" data-yn="' + tog + '">' + (r.active_yn === "Y" ? "Disable" : "Enable") + "</button>" +
            (st.isSuperAdmin ? '<button type="button" class="rl-btn rl-btn-xs rl-btn-rss" data-a="del" data-id="' + E(r.role_id) + '"' + (r.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: system role or already referenced"') + '>Delete</button>' : "") +
          "</div></td></tr>";
      }).join("") + "</tbody></table>";
  }

  function closeDrw() {
    $["rl-bdp"].classList.remove("open");
    $["rl-drw"].classList.remove("open");
    $["rl-drw"].setAttribute("aria-hidden", "true");
  }

  function openDrw(id) {
    msgBox($["rl-d-err"], "", ""); msgBox($["rl-d-lock"], "", "");
    var r = id != null ? byId(id) : null;
    st.edId = r ? r.role_id : null;
    $["rl-d-title"].textContent = r ? ("Edit Role: " + r.role_code) : "New Workflow Role";
    $["fr-code"].value = r ? r.role_code : "";
    $["fr-name"].value = r ? r.role_name : "";
    $["fr-active"].checked = !r || r.active_yn === "Y";
    var locked = !!(r && r.code_locked_yn === "Y");
    $["fr-code"].disabled = locked;
    if (locked) msgBox($["rl-d-lock"], "info", "Role Code is locked because it is a system role or already referenced by assignments, workflows, or routes.");
    $["rl-bdp"].classList.add("open");
    $["rl-drw"].classList.add("open");
    $["rl-drw"].setAttribute("aria-hidden", "false");
    setTimeout(function () { (locked ? $["fr-name"] : $["fr-code"]).focus(); }, 120);
  }

  function setFilter(f) {
    st.filter = f;
    [].forEach.call($["rl-pills"].querySelectorAll(".rl-pill"), function (b) { b.classList.toggle("active", b.getAttribute("data-f") === f); });
    render();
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
        st.p105Url = b.page105_url || ""; st.p109Url = b.page109_url || "";
        hydrate(b);
      } catch (e) { console.error(e); }
    }
    if (st.p105Url && $["rl-link-p105"]) $["rl-link-p105"].href = st.p105Url;
    if (st.p109Url && $["rl-link-p109"]) $["rl-link-p109"].href = st.p109Url;

    $["rl-btn-new"].onclick = function () { openDrw(null); };
    $["rl-btn-refresh"].onclick = function () {
      $["rl-btn-refresh"].disabled = true; msgBox($["rl-page-alert"], "", "");
      ajax(cfg.callbacks.list, {}, function (r) { $["rl-btn-refresh"].disabled = false; hydrate(r); render(); msgBox($["rl-page-alert"], "ok", "Roles refreshed."); },
        function (e) { $["rl-btn-refresh"].disabled = false; msgBox($["rl-page-alert"], "err", e); });
    };
    $["rl-kpi-all"].onclick = function () { setFilter("ALL"); };
    $["rl-kpi-cov"].onclick = function () { setFilter("ACTIVE"); };
    $["rl-kpi-un"].onclick = function () { setFilter("UNASSIGNED"); };
    $["rl-kpi-asg"].onclick = function () { if (st.p105Url) window.location.href = st.p105Url; };
    $["rl-q"].oninput = function () { st.q = $["rl-q"].value; render(); };
    $["fr-code"].oninput = function () { $["fr-code"].value = $["fr-code"].value.toUpperCase().replace(/[^A-Z0-9_-]/g, ""); };
    ["rl-bdp", "rl-d-close", "rl-d-cancel"].forEach(function (id) { $[id].onclick = closeDrw; });

    $["rl-d-save"].onclick = function () {
      if (st.saving) return; msgBox($["rl-d-err"], "", "");
      var p = { role_id: st.edId, role_code: $["fr-code"].value.trim().toUpperCase(), role_name: $["fr-name"].value.trim(), active_yn: $["fr-active"].checked ? "Y" : "N" };
      if (!p.role_code) { msgBox($["rl-d-err"], "err", "Role Code is required."); return; }
      if (!p.role_name) { msgBox($["rl-d-err"], "err", "Role Name is required."); return; }
      st.saving = true; $["rl-d-save"].disabled = true;
      ajax(cfg.callbacks.save, { f01: apex.server.chunk(JSON.stringify(p)) }, function (r) {
        st.saving = false; $["rl-d-save"].disabled = false; hydrate(r); closeDrw(); render(); msgBox($["rl-page-alert"], "ok", r.message || "Saved.");
      }, function (e) { st.saving = false; $["rl-d-save"].disabled = false; msgBox($["rl-d-err"], "err", e); });
    };

    root.addEventListener("click", function (e) {
      var b;
      if ((b = e.target.closest(".rl-pill"))) { setFilter(b.getAttribute("data-f")); return; }
      b = e.target.closest("[data-a]"); if (!b) return;
      var a = b.getAttribute("data-a"), id = b.getAttribute("data-id");
      if (a === "ed") openDrw(Number(id));
      else if (a === "tog") {
        b.disabled = true; msgBox($["rl-page-alert"], "", "");
        ajax(cfg.callbacks.toggle, { x01: id, x02: b.getAttribute("data-yn") },
          function (r) { hydrate(r); render(); msgBox($["rl-page-alert"], "ok", r.message); },
          function (err) { b.disabled = false; msgBox($["rl-page-alert"], "err", err); });
      } else if (a === "del") {
        var ro = byId(id);
        apex.message.confirm('Permanently delete role "' + (ro ? ro.role_name : id) + '"? Allowed only when no assignments, steps, or route transactions exist.', function (ok) {
          if (!ok) return;
          b.disabled = true; msgBox($["rl-page-alert"], "", "");
          ajax(cfg.callbacks.deleteRole || "DELETE_ROLE", { x01: id },
            function (r) { hydrate(r); render(); msgBox($["rl-page-alert"], "ok", r.message || "Role deleted."); },
            function (err) { b.disabled = false; msgBox($["rl-page-alert"], "err", err); });
        });
      }
    });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeDrw(); });
    render(); done = true;
  }
  return { init: init };
})();
