/* ============================================================================
   Page 114 - Delegations Setup Studio (Global Module)
   Load via: Page 114 -> JavaScript -> Function and Global Variable Declaration
             OR Static Application File (#APP_FILES#p114_delegations_global.js)
   ============================================================================ */

var DFDelegationsPage = (function () {
  "use strict";

  var S = {
    cfg: null,
    boot: null,
    rows: [],
    roles: [],
    kpis: {},
    today: "",
    isSuperAdmin: false,
    statusFilter: "ALL",
    editId: null,
    acTimer: null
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

  function callAjax(name, opts) {
    return new Promise(function (resolve, reject) {
      var data = {};
      if (opts && opts.x01 !== undefined) data.x01 = opts.x01;
      if (opts && opts.x02 !== undefined) data.x02 = opts.x02;
      if (opts && opts.payload !== undefined) {
        var str = typeof opts.payload === "string" ? opts.payload : JSON.stringify(opts.payload);
        if (window.apex && apex.server && typeof apex.server.chunk === "function") {
          data.f01 = apex.server.chunk(str);
        } else {
          data.p_clob_01 = str;
        }
      }
      apex.server.process(name, data, {
        dataType: "json",
        success: function (res) {
          if (res && res.ok === false) reject(new Error(res.error_msg || "Operation failed."));
          else resolve(res || { ok: true });
        },
        error: function (jqXHR, textStatus, errorThrown) {
          reject(new Error(errorThrown || textStatus || "Server error."));
        }
      });
    });
  }

  function showAlert(id, kind, msg) {
    var el = $(id);
    if (!el) return;
    if (!msg) { el.className = "dl-alert"; el.innerHTML = ""; return; }
    var ic = kind === "ok" ? "fa-check-circle" : "fa-times-circle";
    el.className = "dl-alert show dl-alert-" + kind;
    el.innerHTML = '<span class="fa ' + ic + '"></span><span style="flex:1;">' + esc(msg) + '</span>' +
      '<button type="button" class="dl-btn dl-btn-xs dl-btn-gh" onclick="this.parentNode.className=\'dl-alert\'">&times;</button>';
  }

  function statusBadge(st) {
    var map = {
      CURRENT:  { cls: "dl-b-ok", lbl: "Active Today" },
      UPCOMING: { cls: "dl-b-in", lbl: "Upcoming" },
      EXPIRED:  { cls: "dl-b-mu", lbl: "Expired" },
      INACTIVE: { cls: "dl-b-er", lbl: "Inactive" }
    };
    var m = map[st] || { cls: "dl-b-mu", lbl: st || "-" };
    return '<span class="dl-b ' + m.cls + '">' + esc(m.lbl) + "</span>";
  }

  function applyData(res) {
    S.rows = res.delegations || [];
    S.kpis = res.kpis || {};
    renderKpis();
    renderTable();
  }

  function renderKpis() {
    var k = S.kpis || {};
    $("dl-kv-tot").textContent = String(k.total || 0);
    $("dl-kv-cur").textContent = String(k.current || 0);
    $("dl-kv-upc").textContent = String(k.upcoming || 0);
    $("dl-kv-exp").textContent = String((k.expired || 0) + (k.inactive || 0));
    $("dl-ks-exp").textContent = (k.expired || 0) + " expired, " + (k.inactive || 0) + " inactive";
  }

  function renderTable() {
    var q = ($("dl-q").value || "").trim().toLowerCase();
    var roleFlt = $("dl-role-flt").value || "";

    var filtered = S.rows.filter(function (r) {
      if (S.statusFilter !== "ALL") {
        if (S.statusFilter === "EXPIRED" && r.effective_status !== "EXPIRED" && r.effective_status !== "INACTIVE") return false;
        if (S.statusFilter !== "EXPIRED" && r.effective_status !== S.statusFilter) return false;
      }
      if (roleFlt === "GLOBAL" && r.role_id !== null && r.role_id !== undefined) return false;
      if (roleFlt && roleFlt !== "GLOBAL" && String(r.role_id || "") !== roleFlt) return false;
      if (q) {
        var hay = ((r.from_emp_name || "") + " " + (r.from_emp_code || "") + " " +
          (r.to_emp_name || "") + " " + (r.to_emp_code || "") + " " +
          (r.role_scope_label || "") + " " + (r.reason || "")).toLowerCase();
        if (hay.indexOf(q) < 0) return false;
      }
      return true;
    });

    var tbody = $("dl-tbody");
    if (!filtered.length) {
      tbody.innerHTML = '<tr><td colspan="6" class="dl-empty">No delegations match the current filters.</td></tr>';
      return;
    }

    tbody.innerHTML = filtered.map(function (r) {
      var isAct = r.active_yn === "Y";
      var delBtn = (S.isSuperAdmin && r.can_delete_yn === "Y")
        ? ' <button type="button" class="dl-btn dl-btn-xs dl-btn-rss dl-del" data-id="' + esc(r.delegation_id) + '" title="Super Admin Delete"><span class="fa fa-trash"></span></button>'
        : "";
      return "<tr>" +
        "<td><strong>" + esc(r.from_emp_name || "-") + "</strong> (" + esc(r.from_emp_code || "-") + ")" +
          '<div class="dl-help">' + esc(r.from_designation || "") + (r.from_department ? " &middot; " + esc(r.from_department) : "") + "</div></td>" +
        "<td><strong>" + esc(r.to_emp_name || "-") + "</strong> (" + esc(r.to_emp_code || "-") + ")" +
          '<div class="dl-help">' + esc(r.to_designation || "") + (r.to_department ? " &middot; " + esc(r.to_department) : "") + "</div></td>" +
        '<td><span class="dl-b ' + (r.role_id ? "dl-b-pr" : "dl-b-in") + '">' + esc(r.role_scope_label) + "</span>" +
          (r.tx_usage_count > 0 ? '<div class="dl-help">' + r.tx_usage_count + " routed step(s)</div>" : "") + "</td>" +
        "<td><strong>" + esc(r.start_display) + "</strong> &rarr; <strong>" + esc(r.end_display) + "</strong>" +
          '<div class="dl-help">' + esc(r.duration_days) + " day(s)" + (r.reason ? " &middot; " + esc(r.reason) : "") + "</div></td>" +
        "<td>" + statusBadge(r.effective_status) + "</td>" +
        '<td style="text-align:right;white-space:nowrap;">' +
          '<button type="button" class="dl-btn dl-btn-xs dl-edit" data-id="' + esc(r.delegation_id) + '"><span class="fa fa-pencil"></span> Edit</button> ' +
          '<button type="button" class="dl-btn dl-btn-xs ' + (isAct ? "dl-btn-rss" : "dl-btn-ems") + ' dl-tog" data-id="' + esc(r.delegation_id) + '" data-to="' + (isAct ? "N" : "Y") + '">' + (isAct ? "Disable" : "Enable") + "</button>" +
          delBtn +
        "</td>" +
      "</tr>";
    }).join("");

    tbody.querySelectorAll(".dl-edit").forEach(function (b) {
      b.addEventListener("click", function () {
        var id = Number(this.getAttribute("data-id"));
        var row = S.rows.find(function (x) { return Number(x.delegation_id) === id; });
        if (row) openDrawer(row);
      });
    });

    tbody.querySelectorAll(".dl-tog").forEach(function (b) {
      b.addEventListener("click", function () {
        var id = this.getAttribute("data-id");
        var to = this.getAttribute("data-to");
        callAjax(S.cfg.callbacks.toggleActive, { x01: id, x02: to })
          .then(function (res) { applyData(res); showAlert("dl-page-alert", "ok", res.message); })
          .catch(function (e) { showAlert("dl-page-alert", "err", e.message); });
      });
    });

    tbody.querySelectorAll(".dl-del").forEach(function (b) {
      b.addEventListener("click", function () {
        var id = this.getAttribute("data-id");
        if (!window.confirm("Super Admin Action: Permanently delete this unused delegation?")) return;
        callAjax(S.cfg.callbacks.deleteDelegation, { x01: id })
          .then(function (res) { applyData(res); showAlert("dl-page-alert", "ok", res.message); })
          .catch(function (e) { showAlert("dl-page-alert", "err", e.message); });
      });
    });
  }

  // ---------------------------------------------------------------------------
  // Employee Autocomplete
  // ---------------------------------------------------------------------------
  function bindAutocomplete(inputId, hiddenId, boxId) {
    var inp = $(inputId);
    var hid = $(hiddenId);
    var box = $(boxId);

    function run(term) {
      callAjax(S.cfg.callbacks.searchEmployees, { x01: term })
        .then(function (res) {
          var items = res.items || [];
          if (!items.length) {
            box.innerHTML = '<div class="dl-ac-item dl-help">No active employees matched.</div>';
            box.style.display = "block";
            return;
          }
          box.innerHTML = items.map(function (e) {
            return '<div class="dl-ac-item" data-id="' + esc(e.id) + '" data-lbl="' + esc(e.label || (e.name + " (" + e.code + ")")) + '">' +
              "<strong>" + esc(e.name) + "</strong> (" + esc(e.code) + ")" +
              (e.designation_name ? '<div class="dl-help">' + esc(e.designation_name) + (e.department_name ? " &middot; " + esc(e.department_name) : "") + "</div>" : "") +
            "</div>";
          }).join("");
          box.style.display = "block";
          box.querySelectorAll(".dl-ac-item[data-id]").forEach(function (it) {
            it.addEventListener("click", function () {
              hid.value = this.getAttribute("data-id");
              inp.value = this.getAttribute("data-lbl");
              box.style.display = "none";
            });
          });
        })
        .catch(function () { box.style.display = "none"; });
    }

    inp.addEventListener("focus", function () {
      if (!hid.value) run((this.value || "").trim());
    });
    inp.addEventListener("input", function () {
      hid.value = "";
      var term = (this.value || "").trim();
      if (S.acTimer) clearTimeout(S.acTimer);
      S.acTimer = setTimeout(function () { run(term); }, 220);
    });
    document.addEventListener("click", function (ev) {
      if (!inp.contains(ev.target) && !box.contains(ev.target)) box.style.display = "none";
    });
  }

  // ---------------------------------------------------------------------------
  // Drawer
  // ---------------------------------------------------------------------------
  function addDays(isoDate, days) {
    var parts = (isoDate || S.today).split("-");
    var dt = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
    dt.setDate(dt.getDate() + (days - 1));
    var y = dt.getFullYear();
    var m = String(dt.getMonth() + 1).padStart(2, "0");
    var d = String(dt.getDate()).padStart(2, "0");
    return y + "-" + m + "-" + d;
  }

  function openDrawer(row) {
    showAlert("dl-drw-err", "", "");
    if (row) {
      S.editId = row.delegation_id;
      $("dl-drw-title").textContent = "Edit Delegation #" + row.delegation_id;
      $("f-from-id").value = String(row.from_emp_id || "");
      $("f-from-q").value = (row.from_emp_name || "") + " (" + (row.from_emp_code || "") + ")";
      $("f-to-id").value = String(row.to_emp_id || "");
      $("f-to-q").value = (row.to_emp_name || "") + " (" + (row.to_emp_code || "") + ")";
      $("f-role").value = row.role_id ? String(row.role_id) : "";
      $("f-start").value = row.start_date || S.today;
      $("f-end").value = row.end_date || S.today;
      $("f-reason").value = row.reason || "";
      $("f-active").checked = row.active_yn === "Y";
    } else {
      S.editId = null;
      $("dl-drw-title").textContent = "New Authority Delegation";
      $("f-from-id").value = "";
      $("f-from-q").value = "";
      $("f-to-id").value = "";
      $("f-to-q").value = "";
      $("f-role").value = "";
      $("f-start").value = S.today;
      $("f-end").value = addDays(S.today, 7);
      $("f-reason").value = "";
      $("f-active").checked = true;
    }
    $("dl-bdp").classList.add("open");
    $("dl-drw").classList.add("open");
    $("dl-drw").setAttribute("aria-hidden", "false");
  }

  function closeDrawer() {
    $("dl-bdp").classList.remove("open");
    $("dl-drw").classList.remove("open");
    $("dl-drw").setAttribute("aria-hidden", "true");
  }

  function saveDelegation() {
    showAlert("dl-drw-err", "", "");
    var fromId = $("f-from-id").value;
    var toId = $("f-to-id").value;
    var startDt = $("f-start").value;
    var endDt = $("f-end").value;

    if (!fromId) { showAlert("dl-drw-err", "err", "Select the Delegator (From Employee) from the list."); return; }
    if (!toId) { showAlert("dl-drw-err", "err", "Select the Acting Delegate (To Employee) from the list."); return; }
    if (fromId === toId) { showAlert("dl-drw-err", "err", "An employee cannot delegate authority to themselves."); return; }
    if (!startDt || !endDt) { showAlert("dl-drw-err", "err", "Start Date and End Date are required."); return; }
    if (endDt < startDt) { showAlert("dl-drw-err", "err", "End Date cannot be earlier than Start Date."); return; }

    var btn = $("dl-drw-save");
    btn.disabled = true;
    callAjax(S.cfg.callbacks.save, {
      payload: {
        delegation_id: S.editId,
        from_emp_id: Number(fromId),
        to_emp_id: Number(toId),
        role_id: $("f-role").value ? Number($("f-role").value) : null,
        start_date: startDt,
        end_date: endDt,
        reason: ($("f-reason").value || "").trim(),
        active_yn: $("f-active").checked ? "Y" : "N"
      }
    }).then(function (res) {
      btn.disabled = false;
      closeDrawer();
      applyData(res);
      showAlert("dl-page-alert", "ok", res.message || "Delegation saved.");
    }).catch(function (e) {
      btn.disabled = false;
      showAlert("dl-drw-err", "err", e.message);
    });
  }

  function setStatusFilter(f) {
    S.statusFilter = f;
    document.querySelectorAll("#dl-pills .dl-pill").forEach(function (p) {
      p.classList.toggle("active", p.getAttribute("data-f") === f);
    });
    renderTable();
  }

  function init(cfg) {
    S.cfg = cfg || { callbacks: {} };
    var el = $("df-dl-init-data");
    if (!el) return;

    try {
      S.boot = JSON.parse(el.textContent || "{}");
    } catch (e) {
      showAlert("dl-page-alert", "err", "Failed to parse Page 114 bootstrap data.");
      return;
    }

    S.today = S.boot.today || new Date().toISOString().slice(0, 10);
    S.isSuperAdmin = S.boot.is_super_admin_yn === "Y";
    S.roles = S.boot.roles || [];

    var urls = S.boot.urls || {};
    if (urls.p104_roles) $("dl-link-roles").setAttribute("href", urls.p104_roles);
    if (urls.p113_preview) $("dl-link-sim").setAttribute("href", urls.p113_preview);

    var roleOpts = '<option value="">All Roles (Global Delegation)</option>' + S.roles.map(function (r) {
      return '<option value="' + esc(r.role_id) + '">' + esc(r.role_name + " (" + r.role_code + ")") + "</option>";
    }).join("");
    $("f-role").innerHTML = roleOpts;

    $("dl-role-flt").innerHTML = '<option value="">All Role Scopes</option><option value="GLOBAL">All Roles (Global)</option>' + S.roles.map(function (r) {
      return '<option value="' + esc(r.role_id) + '">' + esc(r.role_name) + "</option>";
    }).join("");

    $("dl-btn-new").addEventListener("click", function () { openDrawer(null); });
    $("dl-btn-refresh").addEventListener("click", function () {
      callAjax(S.cfg.callbacks.list).then(applyData).catch(function (e) { showAlert("dl-page-alert", "err", e.message); });
    });
    $("dl-drw-close").addEventListener("click", closeDrawer);
    $("dl-drw-cancel").addEventListener("click", closeDrawer);
    $("dl-bdp").addEventListener("click", closeDrawer);
    $("dl-drw-save").addEventListener("click", saveDelegation);

    document.querySelectorAll("#dl-pills .dl-pill").forEach(function (p) {
      p.addEventListener("click", function () { setStatusFilter(this.getAttribute("data-f")); });
    });
    document.querySelectorAll(".dl-kpi[data-kstat]").forEach(function (k) {
      k.addEventListener("click", function () { setStatusFilter(this.getAttribute("data-kstat")); });
    });
    $("dl-q").addEventListener("input", renderTable);
    $("dl-role-flt").addEventListener("change", renderTable);

    document.querySelectorAll(".dl-dur").forEach(function (b) {
      b.addEventListener("click", function () {
        var days = Number(this.getAttribute("data-days"));
        var st = $("f-start").value || S.today;
        $("f-start").value = st;
        $("f-end").value = addDays(st, days);
      });
    });

    bindAutocomplete("f-from-q", "f-from-id", "f-from-ac");
    bindAutocomplete("f-to-q", "f-to-id", "f-to-ac");

    applyData(S.boot);
  }

  return { init: init };
})();
