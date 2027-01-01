/* ============================================================================
   Page 103 - Items & Item Experts Studio (Global Declaration)
   Oracle APEX 21.2 - DF_ITEM + DF_ITEM_EXPERT

   Where to place:
     - Option A (Recommended): Upload to Shared Components -> Static Application Files
       and reference #APP_FILES#p103_items_experts_global.js in Page 103 -> JavaScript -> File URLs.
     - Option B: Paste directly into Page 103 -> JavaScript ->
       Function and Global Variable Declaration.

   Initialization:
     - Call DFItemsExpertsPage.init(...) in Page 103 -> JavaScript ->
       Execute when Page Loads (see p103_items_experts_init.js).

   AJAX Callbacks used on Page 103:
     - LIST_ITEMS_EXPERTS
     - SAVE_ITEM
     - TOGGLE_ITEM_ACTIVE
     - SAVE_ITEM_EXPERT
     - TOGGLE_EXPERT_ACTIVE
     - PROMOTE_EXPERT_PRIMARY
     - SEARCH_EMPLOYEES
   ============================================================================ */

window.DFItemsExpertsPage = (function () {
  "use strict";

  var DEFAULTS = {
    rootId: "df-ie-root",
    initDataId: "df-ie-init-data",
    defaultTab: "studio",
    callbacks: {
      list: "LIST_ITEMS_EXPERTS",
      saveItem: "SAVE_ITEM",
      toggleItem: "TOGGLE_ITEM_ACTIVE",
      deleteItem: "DELETE_ITEM",
      saveExpert: "SAVE_ITEM_EXPERT",
      toggleExpert: "TOGGLE_EXPERT_ACTIVE",
      deleteExpert: "DELETE_ITEM_EXPERT",
      promotePrimary: "PROMOTE_EXPERT_PRIMARY",
      searchEmployees: "SEARCH_EMPLOYEES"
    }
  };

  var cfg = null;
  var initialized = false;
  var root = null;
  var dom = {};
  var empSearchTimer = null;

  var state = {
    today: "",
    page113Url: "",
    page106Url: "",
    isSuperAdmin: false,
    kpis: {
      total_items: 0,
      active_items: 0,
      uncovered_items: 0,
      current_experts: 0,
      primary_experts: 0,
      non_curr_experts: 0
    },
    items: [],
    experts: [],
    lovs: {
      categories: [],
      companies: [],
      units: [],
      locations: [],
      departments: []
    },
    activeTab: "studio",
    selectedItemId: null,
    itemFilters: {
      q: "",
      categoryId: "",
      status: "ALL"
    },
    detailExpertFilter: "ALL",
    dirFilters: {
      q: "",
      itemId: "",
      locationId: "",
      tier: "ALL",
      status: "ALL"
    },
    simWinnerId: null,
    editingItemId: null,
    editingItemUsage: 0,
    editingExpertId: null,
    selectedEmployeeObj: null,
    expertPrimaryYn: "Y",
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

  function initials(name, fallbackCode) {
    var src = (name || fallbackCode || "?").trim();
    var parts = src.split(/\s+/);
    if (parts.length >= 2) {
      return (parts[0].charAt(0) + parts[parts.length - 1].charAt(0)).toUpperCase();
    }
    return src.slice(0, 2).toUpperCase();
  }

  function statusBadgeClass(status) {
    switch (status) {
      case "CURRENT": return "ie-badge-current";
      case "FUTURE":  return "ie-badge-future";
      case "EXPIRED": return "ie-badge-expired";
      default:        return "ie-badge-inactive";
    }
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

  function showAlert(el, kind, msg) {
    if (!el) return;
    var cls = kind === "ok"
      ? "ie-alert-ok"
      : kind === "warn"
      ? "ie-alert-warn"
      : kind === "info"
      ? "ie-alert-info"
      : "ie-alert-err";
    var icon = kind === "ok"
      ? "fa-check-circle"
      : kind === "info"
      ? "fa-info-circle"
      : "fa-exclamation-triangle";
    el.className = "ie-alert show " + cls;
    el.innerHTML = '<span class="fa ' + icon + '"></span><span>' + esc(msg) + "</span>";
    el.scrollIntoView({ behavior: "smooth", block: "nearest" });
  }

  function clearAlert(el) {
    if (!el) return;
    el.className = "ie-alert";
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

  function findItemById(id) {
    var num = numOrNull(id);
    if (num === null) return null;
    for (var i = 0; i < state.items.length; i++) {
      if (Number(state.items[i].item_id) === num) return state.items[i];
    }
    return null;
  }

  function findExpertById(id) {
    var num = numOrNull(id);
    if (num === null) return null;
    for (var i = 0; i < state.experts.length; i++) {
      if (Number(state.experts[i].item_expert_id) === num) return state.experts[i];
    }
    return null;
  }

  function getExpertsForItem(itemId) {
    var out = [];
    for (var i = 0; i < state.experts.length; i++) {
      if (Number(state.experts[i].item_id) === Number(itemId)) {
        out.push(state.experts[i]);
      }
    }
    return out;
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

    saveItem: function (payload, onSuccess, onError) {
      var chunks = apex.server.chunk(JSON.stringify(payload));
      var f01Arr = Array.isArray(chunks) ? chunks : [chunks];
      api.call(cfg.callbacks.saveItem, { f01: f01Arr }, onSuccess, onError);
    },

    toggleItem: function (itemId, targetYn, onSuccess, onError) {
      api.call(cfg.callbacks.toggleItem, {
        x01: String(itemId),
        x02: targetYn
      }, onSuccess, onError);
    },

    deleteItem: function (itemId, onSuccess, onError) {
      api.call(cfg.callbacks.deleteItem || "DELETE_ITEM", {
        x01: String(itemId)
      }, onSuccess, onError);
    },

    saveExpert: function (payload, onSuccess, onError) {
      var chunks = apex.server.chunk(JSON.stringify(payload));
      var f01Arr = Array.isArray(chunks) ? chunks : [chunks];
      api.call(cfg.callbacks.saveExpert, { f01: f01Arr }, onSuccess, onError);
    },

    toggleExpert: function (expertId, targetYn, onSuccess, onError) {
      api.call(cfg.callbacks.toggleExpert, {
        x01: String(expertId),
        x02: targetYn
      }, onSuccess, onError);
    },

    deleteExpert: function (expertId, onSuccess, onError) {
      api.call(cfg.callbacks.deleteExpert || "DELETE_ITEM_EXPERT", {
        x01: String(expertId)
      }, onSuccess, onError);
    },

    promotePrimary: function (expertId, onSuccess, onError) {
      api.call(cfg.callbacks.promotePrimary, { x01: String(expertId) }, onSuccess, onError);
    },

    searchEmployees: function (q, onSuccess, onError) {
      api.call(cfg.callbacks.searchEmployees, { x01: q }, onSuccess, onError);
    }
  };

  // ---------------------------------------------------------------------------
  // State Refresh & LOV Synchronization
  // ---------------------------------------------------------------------------
  function applyServerData(data, preferItemId) {
    if (data.is_super_admin !== undefined) state.isSuperAdmin = !!data.is_super_admin;
    if (data.kpis) state.kpis = data.kpis;
    if (Array.isArray(data.items)) state.items = data.items;
    if (Array.isArray(data.experts)) state.experts = data.experts;
    if (Array.isArray(data.categories)) state.lovs.categories = data.categories;

    if (preferItemId !== undefined && preferItemId !== null && findItemById(preferItemId)) {
      state.selectedItemId = Number(preferItemId);
    } else if (!findItemById(state.selectedItemId)) {
      state.selectedItemId = state.items.length > 0 ? Number(state.items[0].item_id) : null;
    }

    syncDynamicLovs();
    renderKpis();
    renderAll();
  }

  function syncDynamicLovs() {
    var catVal = dom.itemCatFilter ? dom.itemCatFilter.value : "";
    populateSelect(
      dom.itemCatFilter,
      state.lovs.categories,
      "All Categories",
      catVal,
      function (x) { return x.label; },
      function (x) { return x.id; }
    );

    var dirItemVal = dom.dirItem ? dom.dirItem.value : "";
    populateSelect(
      dom.dirItem,
      state.items,
      "All Items",
      dirItemVal,
      function (x) { return x.item_name + " (" + x.item_code + ")"; },
      function (x) { return x.item_id; }
    );

    var simItemVal = dom.simItem ? dom.simItem.value : (state.selectedItemId || "");
    populateSelect(
      dom.simItem,
      state.items,
      "-- Select Primary Item --",
      simItemVal,
      function (x) { return x.item_name + " (" + x.item_code + ")" + (x.active_yn === "N" ? " [Inactive]" : ""); },
      function (x) { return x.item_id; }
    );
  }

  function syncStaticOrgLovs() {
    populateSelect(dom.simCompany, state.lovs.companies, "Any / Global", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.simUnit, state.lovs.units, "Any / Global", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.simLocation, state.lovs.locations, "Any / Global", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.dirLoc, state.lovs.locations, "All Locations", "", function (x) { return x.label; }, function (x) { return x.id; });

    populateSelect(dom.fItemCompanyId, state.lovs.companies, "-- All Companies --", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.fItemUnitId, state.lovs.units, "-- All Units --", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.fItemDeptId, state.lovs.departments, "-- All Departments --", "", function (x) { return x.label; }, function (x) { return x.id; });

    populateSelect(dom.fExCompanyId, state.lovs.companies, "-- All Companies (Global) --", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.fExUnitId, state.lovs.units, "-- All Units (Global) --", "", function (x) { return x.label; }, function (x) { return x.id; });
    populateSelect(dom.fExLocationId, state.lovs.locations, "-- All Locations (Global) --", "", function (x) { return x.label; }, function (x) { return x.id; });
  }

  // ---------------------------------------------------------------------------
  // Rendering: KPIs, Tabs, Split Studio, Directory Table
  // ---------------------------------------------------------------------------
  function renderKpis() {
    dom.kpiTotalItems.textContent = String(state.kpis.total_items || 0);
    dom.kpiActiveItemsSub.textContent = String(state.kpis.active_items || 0) + " active items";
    dom.kpiCurrExperts.textContent = String(state.kpis.current_experts || 0);
    dom.kpiPrimarySub.textContent = String(state.kpis.primary_experts || 0) + " primary assignments";
    dom.kpiUncovered.textContent = String(state.kpis.uncovered_items || 0);
    dom.kpiNonCurr.textContent = String(state.kpis.non_curr_experts || 0);
    dom.tabCntItems.textContent = String(state.items.length);
    dom.tabCntExperts.textContent = String(state.experts.length);
  }

  function setActiveTab(tabName) {
    state.activeTab = tabName === "directory" ? "directory" : "studio";
    var btns = dom.modeTabs.querySelectorAll(".ie-tab-btn");
    for (var i = 0; i < btns.length; i++) {
      btns[i].classList.toggle("active", btns[i].getAttribute("data-tab") === state.activeTab);
    }
    dom.tabStudio.style.display = state.activeTab === "studio" ? "" : "none";
    dom.tabDirectory.style.display = state.activeTab === "directory" ? "" : "none";
    renderAll();
  }

  function renderAll() {
    if (state.activeTab === "studio") {
      renderItemCatalog();
      renderSelectedItemDetail();
    } else {
      renderDirectoryTable();
    }
    if (dom.simPanel.classList.contains("open")) {
      runSimulator();
    }
  }

  function filterItems() {
    var q = (state.itemFilters.q || "").trim().toLowerCase();
    var catId = state.itemFilters.categoryId;
    var st = state.itemFilters.status;

    return state.items.filter(function (it) {
      if (catId && String(it.category_id || "") !== String(catId)) return false;
      if (st === "ACTIVE" && it.active_yn !== "Y") return false;
      if (st === "INACTIVE" && it.active_yn !== "N") return false;
      if (st === "UNCOVERED" && !(it.active_yn === "Y" && Number(it.current_expert_count || 0) === 0)) return false;

      if (q) {
        var hay = [
          it.item_code,
          it.item_name,
          it.category_code,
          it.category_id,
          it.org_summary,
          it.department_code
        ].join(" ").toLowerCase();

        if (hay.indexOf(q) === -1) {
          // Also match by assigned expert name or EMP_ID
          var exList = getExpertsForItem(it.item_id);
          var matchedEx = false;
          for (var j = 0; j < exList.length; j++) {
            var exHay = (exList[j].emp_id + " " + (exList[j].emp_code || "") + " " + exList[j].employee_name + " " + exList[j].scope_summary).toLowerCase();
            if (exHay.indexOf(q) !== -1) {
              matchedEx = true;
              break;
            }
          }
          if (!matchedEx) return false;
        }
      }
      return true;
    });
  }

  function renderItemCatalog() {
    var rows = filterItems();
    dom.itemCountLbl.textContent = rows.length + " of " + state.items.length + " items";

    if (rows.length === 0) {
      dom.itemList.innerHTML =
        '<div class="ie-empty">' +
        '  <div class="ie-empty-icon"><span class="fa fa-cubes"></span></div>' +
        '  <h3>No items found</h3>' +
        '  <p>Adjust your search or create a new procurement item.</p>' +
        '  <button type="button" class="ie-btn ie-btn-primary ie-btn-sm" data-act="create-item"><span class="fa fa-plus"></span> New Item</button>' +
        "</div>";
      return;
    }

    // Ensure selected item is still valid; if none selected, select first visible
    if (state.selectedItemId === null) {
      state.selectedItemId = Number(rows[0].item_id);
    }

    var html = [];
    for (var i = 0; i < rows.length; i++) {
      var it = rows[i];
      var isSel = Number(it.item_id) === Number(state.selectedItemId);
      var currCnt = Number(it.current_expert_count || 0);
      var covBadge = it.active_yn === "N"
        ? '<span class="ie-badge ie-badge-inactive">Inactive</span>'
        : currCnt > 0
        ? '<span class="ie-badge ie-badge-current"><span class="fa fa-user-check"></span> ' + currCnt + " Active</span>"
        : '<span class="ie-badge ie-badge-warn"><span class="fa fa-exclamation-triangle"></span> No Expert</span>';

      html.push(
        '<div class="ie-item-card' + (isSel ? " selected" : "") + (it.active_yn === "N" ? " inactive" : "") + '" data-item-id="' + esc(it.item_id) + '">' +
        '  <div class="ie-item-top">' +
        '    <span class="ie-item-code">' + esc(it.item_code) + "</span>" +
             covBadge +
        "  </div>" +
        '  <div class="ie-item-name">' + esc(it.item_name) + "</div>" +
        '  <div class="ie-item-meta">' +
             (it.category_id ? '<span><span class="fa fa-tag"></span> ' + esc(it.category_code || ("Cat " + it.category_id)) + "</span>" : "") +
             (it.org_summary && it.org_summary !== "All Org Units" ? '<span><span class="fa fa-building-o"></span> ' + esc(it.org_summary) + "</span>" : "") +
             '<span><span class="fa fa-users"></span> ' + esc(it.total_expert_count || 0) + " total</span>" +
        "  </div>" +
        "</div>"
      );
    }
    dom.itemList.innerHTML = html.join("");
  }

  function renderSelectedItemDetail() {
    var it = findItemById(state.selectedItemId);
    if (!it) {
      dom.detailContent.innerHTML =
        '<div class="ie-empty">' +
        '  <div class="ie-empty-icon"><span class="fa fa-hand-pointer-o"></span></div>' +
        '  <h3>Select an item from the catalog</h3>' +
        '  <p>Choose any procurement item on the left to manage its scope-based Primary and Backup Item Experts, or create your first item.</p>' +
        '  <button type="button" class="ie-btn ie-btn-primary" data-act="create-item"><span class="fa fa-plus"></span> Create First Item</button>' +
        "</div>";
      return;
    }

    var allEx = getExpertsForItem(it.item_id);
    var df = state.detailExpertFilter;
    var filteredEx = allEx.filter(function (ex) {
      if (df === "CURRENT") return ex.effective_status === "CURRENT";
      if (df === "PRIMARY") return ex.primary_yn === "Y";
      if (df === "BACKUP") return ex.primary_yn === "N";
      if (df === "NONCURR") return ex.effective_status !== "CURRENT";
      return true;
    });

    var statusBadge = it.active_yn === "Y"
      ? '<span class="ie-badge ie-badge-current"><span class="fa fa-check-circle"></span> Active Item</span>'
      : '<span class="ie-badge ie-badge-inactive">Inactive Item</span>';

    var toggleItemBtn = it.active_yn === "Y"
      ? '<button type="button" class="ie-btn ie-btn-sm ie-btn-danger-soft" data-act="toggle-item" data-id="' + esc(it.item_id) + '" data-target="N"><span class="fa fa-ban"></span> Deactivate</button>'
      : '<button type="button" class="ie-btn ie-btn-sm ie-btn-emerald-soft" data-act="toggle-item" data-id="' + esc(it.item_id) + '" data-target="Y"><span class="fa fa-check"></span> Activate</button>';

    var deleteItemBtn = state.isSuperAdmin
      ? '<button type="button" class="ie-btn ie-btn-sm ie-btn-danger-soft" data-act="delete-item" data-id="' + esc(it.item_id) + '"' +
          (it.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: linked experts, approval rules, or purchase transactions exist"') +
        '><span class="fa fa-trash-o"></span> Delete</button>'
      : "";

    var heroHtml =
      '<div class="ie-detail-hero">' +
      '  <div>' +
      '    <div class="ie-title-row">' +
      '      <span class="ie-item-code">' + esc(it.item_code) + "</span>" +
             statusBadge +
             (Number(it.current_expert_count || 0) === 0 && it.active_yn === "Y"
               ? '<span class="ie-badge ie-badge-warn"><span class="fa fa-exclamation-triangle"></span> Missing Active Expert</span>'
               : "") +
      "    </div>" +
      '    <h2 class="ie-detail-title">' + esc(it.item_name) + "</h2>" +
      '    <div class="ie-meta-strip">' +
      '      <span class="ie-meta-chip"><span class="fa fa-tag"></span> Category: ' + esc(it.category_id ? (it.category_code ? it.category_code + " (ID " + it.category_id + ")" : "ID " + it.category_id) : "Uncategorized") + "</span>" +
      '      <span class="ie-meta-chip"><span class="fa fa-building-o"></span> Default Org: ' + esc(it.org_summary || "All Org Units") + "</span>" +
      '      <span class="ie-meta-chip"><span class="fa fa-shopping-cart"></span> Purchases: ' + esc(it.purchase_usage_count || 0) + "</span>" +
      '      <span class="ie-meta-chip"><span class="fa fa-shield"></span> Policies: ' + esc(it.rule_count || 0) + "</span>" +
      "    </div>" +
      "  </div>" +
      '  <div class="ie-btn-group">' +
      '    <button type="button" class="ie-btn ie-btn-sm" data-act="edit-item" data-id="' + esc(it.item_id) + '"><span class="fa fa-pencil"></span> Edit Item</button>' +
           toggleItemBtn +
           deleteItemBtn +
      '    <button type="button" class="ie-btn ie-btn-sm ie-btn-indigo" data-act="add-expert-for-item" data-id="' + esc(it.item_id) + '"><span class="fa fa-user-plus"></span> Add Expert</button>' +
      "  </div>" +
      "</div>";

    var toolbarHtml =
      '<div class="ie-detail-toolbar">' +
      '  <div class="ie-pills" id="ie-detail-ex-pills">' +
      '    <button type="button" class="ie-pill-btn' + (df === "ALL" ? " active" : "") + '" data-ex-filter="ALL">All (' + allEx.length + ")</button>" +
      '    <button type="button" class="ie-pill-btn' + (df === "CURRENT" ? " active" : "") + '" data-ex-filter="CURRENT">Current (' + Number(it.current_expert_count || 0) + ")</button>" +
      '    <button type="button" class="ie-pill-btn' + (df === "PRIMARY" ? " active" : "") + '" data-ex-filter="PRIMARY">Primary</button>' +
      '    <button type="button" class="ie-pill-btn' + (df === "BACKUP" ? " active" : "") + '" data-ex-filter="BACKUP">Backup</button>' +
      '    <button type="button" class="ie-pill-btn' + (df === "NONCURR" ? " active" : "") + '" data-ex-filter="NONCURR">Non-Current</button>' +
      "  </div>" +
      '  <span class="ie-help">Ranked in engine resolution order (highest specificity &amp; primary first)</span>' +
      "</div>";

    var bodyHtml;
    if (filteredEx.length === 0) {
      bodyHtml =
        '<div class="ie-empty">' +
        '  <div class="ie-empty-icon"><span class="fa fa-user-times"></span></div>' +
        '  <h3>' + (allEx.length === 0 ? "No experts assigned to this item" : "No experts match this filter") + "</h3>" +
        '  <p>' + (allEx.length === 0
            ? "Procurement Notes selecting this item require at least one active Item Expert at submission time."
            : "Try switching back to All to inspect inactive, future, or expired rows.") + "</p>" +
        '  <button type="button" class="ie-btn ie-btn-indigo ie-btn-sm" data-act="add-expert-for-item" data-id="' + esc(it.item_id) + '"><span class="fa fa-user-plus"></span> Assign Item Expert</button>' +
        "</div>";
    } else {
      var cards = [];
      for (var i = 0; i < filteredEx.length; i++) {
        cards.push(renderExpertCard(filteredEx[i], i + 1));
      }
      bodyHtml = '<div class="ie-expert-list">' + cards.join("") + "</div>";
    }

    dom.detailContent.innerHTML = heroHtml + toolbarHtml + bodyHtml;
  }

  function renderExpertCard(ex, rankNum) {
    var isWinner = state.simWinnerId !== null && Number(state.simWinnerId) === Number(ex.item_expert_id);
    var isPrimaryCurr = ex.effective_status === "CURRENT" && ex.primary_yn === "Y";
    var cardCls = "ie-ex-card" +
      (isPrimaryCurr ? " primary-curr" : "") +
      (isWinner ? " sim-winner" : "") +
      (ex.active_yn === "N" ? " inactive" : "");

    var tierBadge = ex.primary_yn === "Y"
      ? '<span class="ie-badge ie-badge-indigo"><span class="fa fa-star"></span> PRIMARY</span>'
      : '<span class="ie-badge ie-badge-inactive"><span class="fa fa-shield"></span> BACKUP</span>';

    var hrWarn = ex.emp_active_yn === "N"
      ? '<span class="ie-badge ie-badge-expired" title="This employee is inactive in HR EMPLOYEES and will be skipped at runtime"><span class="fa fa-exclamation-circle"></span> HR Inactive</span>'
      : "";

    var winnerTag = isWinner
      ? '<span class="ie-badge ie-badge-current"><span class="fa fa-trophy"></span> Simulator Winner</span>'
      : "";

    var promoteBtn = ex.primary_yn === "N" && ex.active_yn === "Y"
      ? '<button type="button" class="ie-btn ie-btn-xs ie-btn-indigo-soft" data-act="promote-expert" data-id="' + esc(ex.item_expert_id) + '" title="Promote to Primary for this scope"><span class="fa fa-star"></span> Set Primary</button>'
      : "";

    var toggleBtn = ex.active_yn === "Y"
      ? '<button type="button" class="ie-btn ie-btn-xs ie-btn-danger-soft" data-act="toggle-expert" data-id="' + esc(ex.item_expert_id) + '" data-target="N"><span class="fa fa-ban"></span> Deactivate</button>'
      : '<button type="button" class="ie-btn ie-btn-xs ie-btn-emerald-soft" data-act="toggle-expert" data-id="' + esc(ex.item_expert_id) + '" data-target="Y"><span class="fa fa-check"></span> Activate</button>';

    var deleteExBtn = state.isSuperAdmin
      ? '<button type="button" class="ie-btn ie-btn-xs ie-btn-danger-soft" data-act="delete-expert" data-id="' + esc(ex.item_expert_id) + '"' +
          (ex.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: used in ' + esc(ex.tx_usage_count || 1) + ' route transaction(s)"') +
        '><span class="fa fa-trash-o"></span> Delete</button>'
      : "";

    return (
      '<div class="' + cardCls + '">' +
      '  <div class="ie-ex-top">' +
      '    <div class="ie-ex-person">' +
      '      <div class="ie-avatar' + (ex.primary_yn === "N" ? " backup" : "") + '">' + esc(initials(ex.employee_name, ex.emp_code || ex.emp_id)) + "</div>" +
      '      <div>' +
      '        <div class="ie-ex-name">' +
      '          <span>' + esc(ex.employee_name) + "</span>" +
      '          <span class="ie-item-code">' + esc(ex.emp_code || ex.emp_id) + "</span>" +
                 hrWarn + winnerTag +
      "        </div>" +
      '        <div class="ie-ex-sub">' +
      '          <span>Rank #' + rankNum + "</span>" +
                 (ex.designation_name ? '<span><span class="fa fa-briefcase"></span> ' + esc(ex.designation_name) + "</span>" : "") +
                 (ex.emp_department_name ? '<span><span class="fa fa-sitemap"></span> ' + esc(ex.emp_department_name) + "</span>" : "") +
                 (ex.email ? '<span><span class="fa fa-envelope-o"></span> ' + esc(ex.email) + "</span>" : "") +
      "        </div>" +
      "      </div>" +
      "    </div>" +
      '    <div class="ie-ex-badges">' +
             tierBadge +
             '<span class="ie-badge ' + statusBadgeClass(ex.effective_status) + '">' + esc(ex.effective_status) + "</span>" +
             '<span class="ie-badge ie-badge-primary">Specificity ' + esc(ex.scope_specificity) + "/3</span>" +
             '<span class="ie-badge ie-badge-cyan">Priority ' + esc(ex.priority_no) + "</span>" +
      "    </div>" +
      "  </div>" +
      '  <div class="ie-ex-bottom">' +
      '    <div class="ie-ex-scope-row">' +
      '      <span class="ie-meta-chip"><span class="fa fa-map-marker"></span> ' + esc(ex.scope_summary) + "</span>" +
      '      <span class="ie-meta-chip"><span class="fa fa-calendar"></span> ' + esc(ex.effective_from_disp) + " &rarr; " + esc(ex.effective_to_disp) + "</span>" +
      "    </div>" +
      '    <div class="ie-btn-group">' +
             promoteBtn +
      '      <button type="button" class="ie-btn ie-btn-xs" data-act="clone-expert" data-id="' + esc(ex.item_expert_id) + '" title="Clone to another scope or employee"><span class="fa fa-copy"></span> Clone</button>' +
      '      <button type="button" class="ie-btn ie-btn-xs" data-act="edit-expert" data-id="' + esc(ex.item_expert_id) + '"><span class="fa fa-pencil"></span> Edit</button>' +
             toggleBtn +
             deleteExBtn +
      "    </div>" +
      "  </div>" +
      "</div>"
    );
  }

  // ---------------------------------------------------------------------------
  // Rendering: Tab 2 - All Experts Directory Table
  // ---------------------------------------------------------------------------
  function filterDirectoryExperts() {
    var f = state.dirFilters;
    var q = (f.q || "").trim().toLowerCase();
    return state.experts.filter(function (ex) {
      if (f.itemId && String(ex.item_id) !== String(f.itemId)) return false;
      if (f.locationId && String(ex.location_id || "") !== String(f.locationId)) return false;
      if (f.tier !== "ALL" && ex.primary_yn !== f.tier) return false;
      if (f.status !== "ALL" && ex.effective_status !== f.status) return false;
      if (q) {
        var hay = [
          ex.emp_id,
          ex.emp_code,
          ex.employee_name,
          ex.email,
          ex.item_code,
          ex.item_name,
          ex.scope_summary
        ].join(" ").toLowerCase();
        if (hay.indexOf(q) === -1) return false;
      }
      return true;
    });
  }

  function renderDirectoryTable() {
    var rows = filterDirectoryExperts();
    dom.dirCount.textContent = rows.length + " of " + state.experts.length + " assignments";

    if (rows.length === 0) {
      dom.dirTableWrap.innerHTML =
        '<div class="ie-empty">' +
        '  <div class="ie-empty-icon"><span class="fa fa-table"></span></div>' +
        '  <h3>No expert assignments match your filters</h3>' +
        '  <p>Clear filters or assign a new expert to a procurement item.</p>' +
        '  <button type="button" class="ie-btn ie-btn-indigo ie-btn-sm" data-act="create-expert"><span class="fa fa-user-plus"></span> Assign Expert</button>' +
        "</div>";
      return;
    }

    var body = [];
    for (var i = 0; i < rows.length; i++) {
      var ex = rows[i];
      var isWinner = state.simWinnerId !== null && Number(state.simWinnerId) === Number(ex.item_expert_id);
      var tierBadge = ex.primary_yn === "Y"
        ? '<span class="ie-badge ie-badge-indigo">PRIMARY</span>'
        : '<span class="ie-badge ie-badge-inactive">BACKUP</span>';
      var toggleBtn = ex.active_yn === "Y"
        ? '<button type="button" class="ie-btn ie-btn-xs ie-btn-danger-soft" data-act="toggle-expert" data-id="' + esc(ex.item_expert_id) + '" data-target="N">Deactivate</button>'
        : '<button type="button" class="ie-btn ie-btn-xs ie-btn-emerald-soft" data-act="toggle-expert" data-id="' + esc(ex.item_expert_id) + '" data-target="Y">Activate</button>';
      var deleteDirBtn = state.isSuperAdmin
        ? '<button type="button" class="ie-btn ie-btn-xs ie-btn-danger-soft" data-act="delete-expert" data-id="' + esc(ex.item_expert_id) + '"' +
            (ex.can_delete_yn === "Y" ? "" : ' disabled title="Cannot delete: used in ' + esc(ex.tx_usage_count || 1) + ' route transaction(s)"') +
          '>Delete</button>'
        : "";

      body.push(
        '<tr class="' + (isWinner ? "sim-winner" : "") + '">' +
        "  <td>" +
        '    <a href="#" data-act="jump-item" data-id="' + esc(ex.item_id) + '" style="font-weight:700;color:var(--ie-primary);">' + esc(ex.item_name) + "</a><br>" +
        '    <span class="ie-help">' + esc(ex.item_code) + (ex.item_active_yn === "N" ? " (Item Inactive)" : "") + "</span>" +
        "  </td>" +
        "  <td>" +
        '    <div style="font-weight:700;">' + esc(ex.employee_name) + "</div>" +
        '    <div class="ie-help">' + esc(ex.emp_code || ex.emp_id) +
             (ex.designation_name ? " &middot; " + esc(ex.designation_name) : "") +
             (ex.emp_department_name ? " (" + esc(ex.emp_department_name) + ")" : "") +
             (ex.emp_active_yn === "N" ? ' <span class="ie-badge ie-badge-expired">HR Inactive</span>' : "") +
        "    </div>" +
        "  </td>" +
        "  <td>" + tierBadge + '<div class="ie-help" style="margin-top:3px;">Priority ' + esc(ex.priority_no) + "</div></td>" +
        "  <td>" +
        '    <div>' + esc(ex.scope_summary) + "</div>" +
        '    <span class="ie-badge ie-badge-primary" style="margin-top:3px;">' + esc(ex.scope_specificity) + "/3</span>" +
        "  </td>" +
        "  <td>" +
        '    <div>' + esc(ex.effective_from_disp) + "</div>" +
        '    <div class="ie-help">to ' + esc(ex.effective_to_disp) + "</div>" +
        "  </td>" +
        '  <td><span class="ie-badge ' + statusBadgeClass(ex.effective_status) + '">' + esc(ex.effective_status) + "</span></td>" +
        "  <td>" +
        '    <div class="ie-btn-group">' +
        '      <button type="button" class="ie-btn ie-btn-xs" data-act="edit-expert" data-id="' + esc(ex.item_expert_id) + '">Edit</button>' +
               toggleBtn +
               deleteDirBtn +
        "    </div>" +
        "  </td>" +
        "</tr>"
      );
    }

    dom.dirTableWrap.innerHTML =
      '<table class="ie-table">' +
      "  <thead><tr>" +
      "    <th>Item</th>" +
      "    <th>Expert Employee</th>" +
      "    <th>Tier / Priority</th>" +
      "    <th>Scope</th>" +
      "    <th>Effective Window</th>" +
      "    <th>Status</th>" +
      "    <th>Actions</th>" +
      "  </tr></thead>" +
      "  <tbody>" + body.join("") + "</tbody>" +
      "</table>";
  }

  // ---------------------------------------------------------------------------
  // Live Item Expert Resolution Simulator (Mirrors PKG_DF_ACTOR.GET_ITEM_EXPERT)
  // ---------------------------------------------------------------------------
  function runSimulator() {
    var itemId = numOrNull(dom.simItem.value);
    var coId = numOrNull(dom.simCompany.value);
    var unitId = numOrNull(dom.simUnit.value);
    var locId = numOrNull(dom.simLocation.value);
    var asOf = dom.simDate.value || state.today;

    state.simWinnerId = null;

    if (itemId === null) {
      dom.simResult.className = "ie-sim-result";
      dom.simResult.innerHTML = "Select a Primary Item and optional Company, Unit, and Location to preview which active Item Expert will be resolved at submission time.";
      return;
    }

    var matches = state.experts.filter(function (ex) {
      if (Number(ex.item_id) !== itemId) return false;
      if (ex.active_yn !== "Y") return false;
      if (ex.emp_active_yn !== "Y") return false;
      if (ex.effective_from && asOf < ex.effective_from) return false;
      if (ex.effective_to && asOf > ex.effective_to) return false;
      if (ex.company_id !== null && ex.company_id !== "" && Number(ex.company_id) !== coId) return false;
      if (ex.unit_id !== null && ex.unit_id !== "" && Number(ex.unit_id) !== unitId) return false;
      if (ex.location_id !== null && ex.location_id !== "" && Number(ex.location_id) !== locId) return false;
      return true;
    });

    // Exact PKG_DF_ACTOR.GET_ITEM_EXPERT ORDER BY:
    // specificity DESC, primary_yn DESC, priority_no ASC, effective_from DESC, item_expert_id ASC
    matches.sort(function (a, b) {
      if (b.scope_specificity !== a.scope_specificity) return b.scope_specificity - a.scope_specificity;
      if (b.primary_yn !== a.primary_yn) return b.primary_yn > a.primary_yn ? 1 : -1;
      if (a.priority_no !== b.priority_no) return a.priority_no - b.priority_no;
      if (b.effective_from !== a.effective_from) return b.effective_from > a.effective_from ? 1 : -1;
      return a.item_expert_id - b.item_expert_id;
    });

    if (matches.length === 0) {
      dom.simResult.className = "ie-sim-result ie-sim-miss";
      dom.simResult.innerHTML =
        '<div style="display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:10px;">' +
        '  <div><span class="fa fa-exclamation-triangle"></span> <strong>No active Item Expert matches this scope on ' + esc(asOf) + ".</strong> Submission of a Procurement Note for this item/scope will raise ORA-20003.</div>" +
        '  <button type="button" class="ie-btn ie-btn-sm ie-btn-indigo" data-act="assign-from-sim"><span class="fa fa-user-plus"></span> Assign Expert for This Scope</button>' +
        "</div>";
      return;
    }

    var win = matches[0];
    state.simWinnerId = Number(win.item_expert_id);

    var chainHtml = [];
    for (var i = 0; i < matches.length; i++) {
      var m = matches[i];
      chainHtml.push(
        '<span class="ie-sim-chip">' +
        "<strong>#" + (i + 1) + "</strong> " +
        esc(m.employee_name) + " (" + esc(m.emp_code || m.emp_id) + ") " +
        "[" + (m.primary_yn === "Y" ? "Primary" : "Backup") + ", Spec " + esc(m.scope_specificity) + "/3, P" + esc(m.priority_no) + "]" +
        "</span>"
      );
    }

    dom.simResult.className = "ie-sim-result ie-sim-win";
    dom.simResult.innerHTML =
      '<div><span class="fa fa-check-circle"></span> <strong>Resolved Expert: ' + esc(win.employee_name) + " (" + esc(win.emp_code || win.emp_id) + ")</strong> &mdash; " +
      (win.primary_yn === "Y" ? "Primary" : "Backup") + " | Scope: " + esc(win.scope_summary) + " (" + esc(win.scope_specificity) + "/3) | Priority: " + esc(win.priority_no) +
      "</div>" +
      (matches.length > 1 ? '<div class="ie-sim-chain">' + chainHtml.join("") + "</div>" : "");

    // Refresh visual highlight on current view
    if (state.activeTab === "studio") {
      if (Number(state.selectedItemId) !== itemId) {
        state.selectedItemId = itemId;
        renderItemCatalog();
      }
      renderSelectedItemDetail();
    } else {
      renderDirectoryTable();
    }
  }

  // ---------------------------------------------------------------------------
  // Drawers Management
  // ---------------------------------------------------------------------------
  function closeDrawers() {
    dom.backdrop.classList.remove("open");
    dom.itemDrawer.classList.remove("open");
    dom.itemDrawer.setAttribute("aria-hidden", "true");
    dom.expertDrawer.classList.remove("open");
    dom.expertDrawer.setAttribute("aria-hidden", "true");
    closeEmpDropdown();
  }

  function openItemDrawer(itemObj) {
    closeDrawers();
    clearAlert(dom.itemDrawerAlert);
    clearAlert(dom.itemLockNotice);

    populateSelect(
      dom.fItemCatPreset,
      state.lovs.categories,
      "-- Pick existing category --",
      itemObj && itemObj.category_id ? itemObj.category_id : "",
      function (x) { return x.label; },
      function (x) { return x.id; }
    );

    if (itemObj) {
      state.editingItemId = Number(itemObj.item_id);
      state.editingItemUsage = Number(itemObj.purchase_usage_count || 0);
      dom.itemDrawerTitle.textContent = "Edit Item: " + itemObj.item_code;
      dom.itemDrawerSub.textContent = "Update procurement item metadata and default organizational ownership.";
      dom.fItemActive.checked = itemObj.active_yn === "Y";
      dom.fItemCode.value = itemObj.item_code || "";
      dom.fItemName.value = itemObj.item_name || "";
      dom.fItemCatId.value = itemObj.category_id !== null && itemObj.category_id !== undefined ? String(itemObj.category_id) : "";
      dom.fItemCatCode.value = itemObj.category_code || "";
      dom.fItemCompanyId.value = itemObj.company_id !== null && itemObj.company_id !== undefined ? String(itemObj.company_id) : "";
      dom.fItemCompanyCode.value = itemObj.company_code || "";
      dom.fItemUnitId.value = itemObj.unit_id !== null && itemObj.unit_id !== undefined ? String(itemObj.unit_id) : "";
      dom.fItemUnitCode.value = itemObj.unit_code || "";
      dom.fItemDeptId.value = itemObj.department_id !== null && itemObj.department_id !== undefined ? String(itemObj.department_id) : "";
      dom.fItemDeptCode.value = itemObj.department_code || "";
      dom.itemDrawerMeta.textContent = "Created by " + (itemObj.created_by || "-") + " on " + (itemObj.created_at || "-");

      if (state.editingItemUsage > 0) {
        dom.fItemCode.disabled = true;
        showAlert(dom.itemLockNotice, "info", "Item Code is locked because " + state.editingItemUsage + " procurement record(s) reference this item.");
      } else {
        dom.fItemCode.disabled = false;
      }
    } else {
      state.editingItemId = null;
      state.editingItemUsage = 0;
      dom.itemDrawerTitle.textContent = "New Procurement Item";
      dom.itemDrawerSub.textContent = "Define item code, name, category, and optional default organization scope.";
      dom.fItemActive.checked = true;
      dom.fItemCode.disabled = false;
      dom.fItemCode.value = "";
      dom.fItemName.value = "";
      dom.fItemCatId.value = "";
      dom.fItemCatCode.value = "";
      dom.fItemCompanyId.value = "";
      dom.fItemCompanyCode.value = "";
      dom.fItemUnitId.value = "";
      dom.fItemUnitCode.value = "";
      dom.fItemDeptId.value = "";
      dom.fItemDeptCode.value = "";
      dom.itemDrawerMeta.textContent = "New DF_ITEM record";
    }

    syncItemActiveLabel();
    dom.backdrop.classList.add("open");
    dom.itemDrawer.classList.add("open");
    dom.itemDrawer.setAttribute("aria-hidden", "false");
    setTimeout(function () {
      if (!dom.fItemCode.disabled) dom.fItemCode.focus();
      else dom.fItemName.focus();
    }, 120);
  }

  function syncItemActiveLabel() {
    dom.fItemActiveLbl.textContent = dom.fItemActive.checked ? "Active" : "Inactive";
  }

  function saveItemFromDrawer() {
    if (state.isSaving) return;
    clearAlert(dom.itemDrawerAlert);

    var code = (dom.fItemCode.value || "").trim().toUpperCase();
    var name = (dom.fItemName.value || "").trim();
    dom.fItemCode.value = code;

    if (!code) {
      showAlert(dom.itemDrawerAlert, "err", "Item Code is required.");
      dom.fItemCode.focus();
      return;
    }
    if (!name) {
      showAlert(dom.itemDrawerAlert, "err", "Item Name is required.");
      dom.fItemName.focus();
      return;
    }

    var payload = {
      item_id: state.editingItemId,
      item_code: code,
      item_name: name,
      category_id: numOrNull(dom.fItemCatId.value),
      category_code: strOrNull(dom.fItemCatCode.value),
      company_id: numOrNull(dom.fItemCompanyId.value),
      company_code: strOrNull(dom.fItemCompanyCode.value),
      unit_id: numOrNull(dom.fItemUnitId.value),
      unit_code: strOrNull(dom.fItemUnitCode.value),
      department_id: numOrNull(dom.fItemDeptId.value),
      department_code: strOrNull(dom.fItemDeptCode.value),
      active_yn: dom.fItemActive.checked ? "Y" : "N"
    };

    state.isSaving = true;
    dom.itemBtnSave.disabled = true;
    dom.itemBtnSave.innerHTML = '<span class="fa fa-spinner fa-spin"></span> Saving...';

    api.saveItem(payload, function (res) {
      state.isSaving = false;
      dom.itemBtnSave.disabled = false;
      dom.itemBtnSave.innerHTML = '<span class="fa fa-save"></span> Save Item';
      closeDrawers();
      applyServerData(res, res.item_id);
      showAlert(dom.pageAlert, "ok", res.message || "Item saved successfully.");
    }, function (errMsg) {
      state.isSaving = false;
      dom.itemBtnSave.disabled = false;
      dom.itemBtnSave.innerHTML = '<span class="fa fa-save"></span> Save Item';
      showAlert(dom.itemDrawerAlert, "err", errMsg);
    });
  }

  // ---------------------------------------------------------------------------
  // Drawer B: Create / Edit / Clone Item Expert
  // ---------------------------------------------------------------------------
  function setExpertTier(primaryYn) {
    state.expertPrimaryYn = primaryYn === "N" ? "N" : "Y";
    dom.fExTierPrimary.className = "ie-seg-btn" + (state.expertPrimaryYn === "Y" ? " active-primary" : "");
    dom.fExTierBackup.className = "ie-seg-btn" + (state.expertPrimaryYn === "N" ? " active-backup" : "");
  }

  function syncExpertActiveLabel() {
    dom.fExActiveLbl.textContent = dom.fExActive.checked ? "Active" : "Inactive";
  }

  function syncExpertSpecificityMeter() {
    var hasCo = numOrNull(dom.fExCompanyId.value) !== null;
    var hasUnit = numOrNull(dom.fExUnitId.value) !== null;
    var hasLoc = numOrNull(dom.fExLocationId.value) !== null;
    var score = (hasCo ? 1 : 0) + (hasUnit ? 1 : 0) + (hasLoc ? 1 : 0);

    dom.fExSpecBadge.textContent = (score === 0 ? "Global 0 / 3" : "Scoped " + score + " / 3");
    var chips = dom.fExSpecChips.querySelectorAll(".ie-spec-chip");
    for (var i = 0; i < chips.length; i++) {
      var dim = chips[i].getAttribute("data-dim");
      var on = (dim === "co" && hasCo) || (dim === "unit" && hasUnit) || (dim === "loc" && hasLoc);
      chips[i].classList.toggle("on", on);
    }
  }

  function setSelectedEmployee(empObj) {
    state.selectedEmployeeObj = empObj || null;
    if (empObj && empObj.id != null) {
      dom.fExEmpId.value = String(empObj.id);
      dom.fExEmpSelected.innerHTML =
        '<div>' +
        '  <div style="font-weight:700;font-size:13px;">' + esc(empObj.name || empObj.code || empObj.id) + ' <span class="ie-item-code">' + esc(empObj.code || empObj.id) + "</span></div>" +
        '  <div class="ie-help">' +
             (empObj.designation_name ? esc(empObj.designation_name) + " | " : "") +
             (empObj.department_name ? esc(empObj.department_name) + " | " : "") +
             (empObj.email ? esc(empObj.email) + " | " : "") +
             (empObj.company_id ? "Co:" + esc(empObj.company_code || empObj.company_id) + " " : "") +
             (empObj.unit_id ? "Br:" + esc(empObj.unit_code || empObj.unit_id) + " " : "") +
             (empObj.location_id ? "Loc:" + esc(empObj.location_code || empObj.location_id) : "") +
        "  </div>" +
        "</div>" +
        '<button type="button" class="ie-btn ie-btn-xs ie-btn-ghost" id="f-ex-emp-clear" title="Change employee"><span class="fa fa-times"></span></button>';
      dom.fExEmpSelected.classList.add("show");
      var hasOrg = empObj.company_id || empObj.unit_id || empObj.location_id;
      dom.fExUseEmpScope.style.display = hasOrg ? "" : "none";
      dom.fExEmpSearch.value = "";
    } else {
      dom.fExEmpId.value = "";
      dom.fExEmpSelected.innerHTML = "";
      dom.fExEmpSelected.classList.remove("show");
      dom.fExUseEmpScope.style.display = "none";
    }
    closeEmpDropdown();
  }

  function closeEmpDropdown() {
    if (dom.fExEmpDropdown) {
      dom.fExEmpDropdown.classList.remove("open");
      dom.fExEmpDropdown.innerHTML = "";
    }
  }

  function runEmployeeSearch(query) {
    var q = (query || "").trim();
    if (q.length < 1) {
      closeEmpDropdown();
      return;
    }
    dom.fExEmpDropdown.classList.add("open");
    dom.fExEmpDropdown.innerHTML = '<div class="ie-emp-opt"><span class="ie-help"><span class="fa fa-spinner fa-spin"></span> Searching active employees...</span></div>';

    api.searchEmployees(q, function (res) {
      var list = res.employees || [];
      if (list.length === 0) {
        dom.fExEmpDropdown.innerHTML = '<div class="ie-emp-opt"><span class="ie-help">No active employees matched "' + esc(q) + '".</span></div>';
        return;
      }
      var html = [];
      for (var i = 0; i < list.length; i++) {
        var e = list[i];
        var scopeHint = [];
        if (e.company_id) scopeHint.push("Co:" + (e.company_code || e.company_id));
        if (e.unit_id) scopeHint.push("Br:" + (e.unit_code || e.unit_id));
        if (e.location_id) scopeHint.push("Loc:" + (e.location_code || e.location_id));
        var roleSub = [];
        if (e.designation_name) roleSub.push(e.designation_name);
        if (e.department_name) roleSub.push(e.department_name);
        if (e.email) roleSub.push(e.email);
        html.push(
          '<div class="ie-emp-opt" data-emp-idx="' + i + '">' +
          '  <div>' +
          '    <div class="ie-emp-opt-title">' + esc(e.name) + ' <span class="ie-item-code">' + esc(e.code) + "</span></div>" +
          '    <div class="ie-emp-opt-sub">' + esc(roleSub.join(" | ")) + "</div>" +
          "  </div>" +
          '  <span class="ie-help">' + esc(scopeHint.join(" / ")) + "</span>" +
          "</div>"
        );
      }
      dom.fExEmpDropdown._results = list;
      dom.fExEmpDropdown.innerHTML = html.join("");
    }, function (errMsg) {
      dom.fExEmpDropdown.innerHTML = '<div class="ie-emp-opt"><span class="ie-help" style="color:var(--ie-rose);">' + esc(errMsg) + "</span></div>";
    });
  }

  function openExpertDrawer(expertObj, presetOpts) {
    closeDrawers();
    clearAlert(dom.exDrawerAlert);

    var opts = presetOpts || {};
    var defaultItemId = expertObj
      ? expertObj.item_id
      : (opts.item_id !== undefined ? opts.item_id : state.selectedItemId);

    populateSelect(
      dom.fExItemId,
      state.items,
      "-- Select Procurement Item --",
      defaultItemId || "",
      function (x) { return x.item_name + " (" + x.item_code + ")" + (x.active_yn === "N" ? " [Inactive]" : ""); },
      function (x) { return x.item_id; }
    );

    if (expertObj && !opts.cloneMode) {
      state.editingExpertId = Number(expertObj.item_expert_id);
      dom.exDrawerTitle.textContent = "Edit Item Expert";
      dom.exDrawerSub.textContent = "Update employee, tier, priority, organizational scope, or effective dates.";
      dom.fExActive.checked = expertObj.active_yn === "Y";
      setSelectedEmployee({
        id: expertObj.emp_id,
        code: expertObj.emp_code || expertObj.emp_id,
        name: expertObj.employee_name,
        designation_name: expertObj.designation_name,
        department_name: expertObj.emp_department_name,
        email: expertObj.email
      });
      setExpertTier(expertObj.primary_yn);
      dom.fExPriority.value = String(expertObj.priority_no || 100);
      dom.fExEffFrom.value = expertObj.effective_from || state.today;
      dom.fExEffTo.value = expertObj.effective_to || "";
      dom.fExCompanyId.value = expertObj.company_id !== null && expertObj.company_id !== undefined ? String(expertObj.company_id) : "";
      dom.fExCompanyCode.value = expertObj.company_code || "";
      dom.fExUnitId.value = expertObj.unit_id !== null && expertObj.unit_id !== undefined ? String(expertObj.unit_id) : "";
      dom.fExUnitCode.value = expertObj.unit_code || "";
      dom.fExLocationId.value = expertObj.location_id !== null && expertObj.location_id !== undefined ? String(expertObj.location_id) : "";
      dom.fExLocationCode.value = expertObj.location_code || "";
      dom.exDrawerMeta.textContent = "Created by " + (expertObj.created_by || "-") + " on " + (expertObj.created_at || "-");
    } else {
      state.editingExpertId = null;
      var src = expertObj || opts;
      dom.exDrawerTitle.textContent = opts.cloneMode ? "Clone Item Expert Assignment" : "Assign Item Expert";
      dom.exDrawerSub.textContent = opts.cloneMode
        ? "Adjust employee, scope, tier, or priority to create a new assignment."
        : "Assign an active HR employee as Primary or Backup technical expert.";
      dom.fExActive.checked = true;
      setSelectedEmployee(null);
      setExpertTier(src.primary_yn || "Y");
      dom.fExPriority.value = String(opts.cloneMode ? (Number(src.priority_no || 100) + 10) : (src.priority_no || 100));
      dom.fExEffFrom.value = state.today;
      dom.fExEffTo.value = "";
      dom.fExCompanyId.value = src.company_id !== null && src.company_id !== undefined ? String(src.company_id) : "";
      dom.fExCompanyCode.value = src.company_code || findLovCode(state.lovs.companies, src.company_id);
      dom.fExUnitId.value = src.unit_id !== null && src.unit_id !== undefined ? String(src.unit_id) : "";
      dom.fExUnitCode.value = src.unit_code || findLovCode(state.lovs.units, src.unit_id);
      dom.fExLocationId.value = src.location_id !== null && src.location_id !== undefined ? String(src.location_id) : "";
      dom.fExLocationCode.value = src.location_code || findLovCode(state.lovs.locations, src.location_id);
      dom.exDrawerMeta.textContent = "New DF_ITEM_EXPERT record";
    }

    syncExpertActiveLabel();
    syncExpertSpecificityMeter();
    dom.backdrop.classList.add("open");
    dom.expertDrawer.classList.add("open");
    dom.expertDrawer.setAttribute("aria-hidden", "false");
    setTimeout(function () {
      if (!dom.fExEmpId.value) dom.fExEmpSearch.focus();
    }, 120);
  }

  function saveExpertFromDrawer() {
    if (state.isSaving) return;
    clearAlert(dom.exDrawerAlert);

    var itemId = numOrNull(dom.fExItemId.value);
    var empId = numOrNull(dom.fExEmpId.value);
    var prio = numOrNull(dom.fExPriority.value);
    var effFrom = strOrNull(dom.fExEffFrom.value);
    var effTo = strOrNull(dom.fExEffTo.value);

    if (itemId === null) {
      showAlert(dom.exDrawerAlert, "err", "Please select a Procurement Item.");
      dom.fExItemId.focus();
      return;
    }
    if (empId === null) {
      showAlert(dom.exDrawerAlert, "err", "Please search and select an active Expert Employee.");
      dom.fExEmpSearch.focus();
      return;
    }
    if (prio === null || prio < 1) {
      showAlert(dom.exDrawerAlert, "err", "Priority Number must be at least 1.");
      dom.fExPriority.focus();
      return;
    }
    if (!effFrom) {
      showAlert(dom.exDrawerAlert, "err", "Effective From date is required.");
      dom.fExEffFrom.focus();
      return;
    }
    if (effTo && effTo < effFrom) {
      showAlert(dom.exDrawerAlert, "err", "Effective To cannot be earlier than Effective From.");
      dom.fExEffTo.focus();
      return;
    }

    var payload = {
      item_expert_id: state.editingExpertId,
      item_id: itemId,
      emp_id: empId,
      company_id: numOrNull(dom.fExCompanyId.value),
      company_code: strOrNull(dom.fExCompanyCode.value),
      unit_id: numOrNull(dom.fExUnitId.value),
      unit_code: strOrNull(dom.fExUnitCode.value),
      location_id: numOrNull(dom.fExLocationId.value),
      location_code: strOrNull(dom.fExLocationCode.value),
      primary_yn: state.expertPrimaryYn,
      priority_no: Math.trunc(prio),
      effective_from: effFrom,
      effective_to: effTo,
      active_yn: dom.fExActive.checked ? "Y" : "N"
    };

    state.isSaving = true;
    dom.exBtnSave.disabled = true;
    dom.exBtnSave.innerHTML = '<span class="fa fa-spinner fa-spin"></span> Saving...';

    api.saveExpert(payload, function (res) {
      state.isSaving = false;
      dom.exBtnSave.disabled = false;
      dom.exBtnSave.innerHTML = '<span class="fa fa-save"></span> Save Expert';
      closeDrawers();
      applyServerData(res, itemId);
      showAlert(dom.pageAlert, "ok", res.message || "Item expert assignment saved successfully.");
    }, function (errMsg) {
      state.isSaving = false;
      dom.exBtnSave.disabled = false;
      dom.exBtnSave.innerHTML = '<span class="fa fa-save"></span> Save Expert';
      showAlert(dom.exDrawerAlert, "err", errMsg);
    });
  }

  // ---------------------------------------------------------------------------
  // Event Binding
  // ---------------------------------------------------------------------------
  function bindEvents() {
    // Header buttons
    dom.btnRefresh.addEventListener("click", function () {
      clearAlert(dom.pageAlert);
      dom.btnRefresh.disabled = true;
      api.list(function (res) {
        dom.btnRefresh.disabled = false;
        applyServerData(res, state.selectedItemId);
        showAlert(dom.pageAlert, "ok", "Items and experts refreshed.");
      }, function (errMsg) {
        dom.btnRefresh.disabled = false;
        showAlert(dom.pageAlert, "err", errMsg);
      });
    });

    dom.btnNewItem.addEventListener("click", function () { openItemDrawer(null); });
    dom.btnNewExpert.addEventListener("click", function () { openExpertDrawer(null); });

    dom.btnToggleSim.addEventListener("click", function () {
      var isOpen = dom.simPanel.classList.toggle("open");
      if (isOpen) {
        if (!dom.simItem.value && state.selectedItemId) {
          dom.simItem.value = String(state.selectedItemId);
        }
        runSimulator();
      } else {
        state.simWinnerId = null;
        renderAll();
      }
    });

    dom.simReset.addEventListener("click", function () {
      dom.simItem.value = state.selectedItemId ? String(state.selectedItemId) : "";
      dom.simCompany.value = "";
      dom.simUnit.value = "";
      dom.simLocation.value = "";
      dom.simDate.value = state.today;
      runSimulator();
    });

    [dom.simItem, dom.simCompany, dom.simUnit, dom.simLocation, dom.simDate].forEach(function (el) {
      el.addEventListener("change", runSimulator);
    });

    // KPI interactive shortcuts
    dom.kpiCardItems.addEventListener("click", function () {
      state.itemFilters.status = "ALL";
      syncItemStatusPills();
      setActiveTab("studio");
    });

    dom.kpiCardExperts.addEventListener("click", function () {
      state.dirFilters.status = "CURRENT";
      syncDirStatusPills();
      setActiveTab("directory");
    });

    dom.kpiCardUncovered.addEventListener("click", function () {
      state.itemFilters.status = "UNCOVERED";
      syncItemStatusPills();
      setActiveTab("studio");
    });

    dom.kpiCardNonCurr.addEventListener("click", function () {
      state.dirFilters.status = "INACTIVE";
      syncDirStatusPills();
      setActiveTab("directory");
    });

    // Mode tabs
    dom.modeTabs.addEventListener("click", function (ev) {
      var btn = ev.target.closest(".ie-tab-btn");
      if (!btn) return;
      setActiveTab(btn.getAttribute("data-tab"));
    });

    // Left item catalog filters
    dom.itemQ.addEventListener("input", function () {
      state.itemFilters.q = dom.itemQ.value;
      renderItemCatalog();
    });

    dom.itemCatFilter.addEventListener("change", function () {
      state.itemFilters.categoryId = dom.itemCatFilter.value;
      renderItemCatalog();
    });

    dom.itemStatusPills.addEventListener("click", function (ev) {
      var btn = ev.target.closest(".ie-pill-btn");
      if (!btn) return;
      state.itemFilters.status = btn.getAttribute("data-filter");
      syncItemStatusPills();
      renderItemCatalog();
    });

    // Directory filters
    dom.dirQ.addEventListener("input", function () {
      state.dirFilters.q = dom.dirQ.value;
      renderDirectoryTable();
    });

    dom.dirItem.addEventListener("change", function () {
      state.dirFilters.itemId = dom.dirItem.value;
      renderDirectoryTable();
    });

    dom.dirLoc.addEventListener("change", function () {
      state.dirFilters.locationId = dom.dirLoc.value;
      renderDirectoryTable();
    });

    dom.dirTier.addEventListener("change", function () {
      state.dirFilters.tier = dom.dirTier.value;
      renderDirectoryTable();
    });

    dom.dirStatusPills.addEventListener("click", function (ev) {
      var btn = ev.target.closest(".ie-pill-btn");
      if (!btn) return;
      state.dirFilters.status = btn.getAttribute("data-status");
      syncDirStatusPills();
      renderDirectoryTable();
    });

    // Delegated clicks inside root for cards, buttons, and table actions
    root.addEventListener("click", function (ev) {
      // Detail expert filter pills
      var exPill = ev.target.closest("[data-ex-filter]");
      if (exPill) {
        state.detailExpertFilter = exPill.getAttribute("data-ex-filter");
        renderSelectedItemDetail();
        return;
      }

      // Action buttons
      var actBtn = ev.target.closest("[data-act]");
      if (actBtn) {
        var act = actBtn.getAttribute("data-act");
        var id = numOrNull(actBtn.getAttribute("data-id"));

        if (act === "create-item") {
          openItemDrawer(null);
          return;
        }
        if (act === "create-expert") {
          openExpertDrawer(null);
          return;
        }
        if (act === "edit-item") {
          var it = findItemById(id);
          if (it) openItemDrawer(it);
          return;
        }
        if (act === "toggle-item") {
          var tYn = actBtn.getAttribute("data-target");
          clearAlert(dom.pageAlert);
          api.toggleItem(id, tYn, function (res) {
            applyServerData(res, id);
            showAlert(dom.pageAlert, "ok", res.message || "Item status updated.");
          }, function (errMsg) {
            showAlert(dom.pageAlert, "err", errMsg);
          });
          return;
        }
        if (act === "delete-item") {
          var delIt = findItemById(id);
          apex.message.confirm('Permanently delete item "' + (delIt ? delIt.item_name : id) + '"? Allowed only when no experts, policies, or purchase transactions exist.', function (ok) {
            if (!ok) return;
            clearAlert(dom.pageAlert);
            api.deleteItem(id, function (res) {
              applyServerData(res, null);
              showAlert(dom.pageAlert, "ok", res.message || "Item deleted.");
            }, function (errMsg) {
              showAlert(dom.pageAlert, "err", errMsg);
            });
          });
          return;
        }
        if (act === "add-expert-for-item") {
          openExpertDrawer(null, { item_id: id });
          return;
        }
        if (act === "assign-from-sim") {
          openExpertDrawer(null, {
            item_id: numOrNull(dom.simItem.value),
            company_id: numOrNull(dom.simCompany.value),
            unit_id: numOrNull(dom.simUnit.value),
            location_id: numOrNull(dom.simLocation.value)
          });
          return;
        }
        if (act === "edit-expert") {
          var ex = findExpertById(id);
          if (ex) openExpertDrawer(ex, { cloneMode: false });
          return;
        }
        if (act === "clone-expert") {
          var exClone = findExpertById(id);
          if (exClone) openExpertDrawer(exClone, { cloneMode: true });
          return;
        }
        if (act === "toggle-expert") {
          var exTarget = actBtn.getAttribute("data-target");
          clearAlert(dom.pageAlert);
          api.toggleExpert(id, exTarget, function (res) {
            applyServerData(res, state.selectedItemId);
            showAlert(dom.pageAlert, "ok", res.message || "Expert assignment updated.");
          }, function (errMsg) {
            showAlert(dom.pageAlert, "err", errMsg);
          });
          return;
        }
        if (act === "delete-expert") {
          var delEx = findExpertById(id);
          apex.message.confirm('Permanently delete expert assignment for "' + (delEx ? delEx.employee_name : id) + '"? Allowed only when no document route transactions used it.', function (ok) {
            if (!ok) return;
            clearAlert(dom.pageAlert);
            api.deleteExpert(id, function (res) {
              applyServerData(res, state.selectedItemId);
              showAlert(dom.pageAlert, "ok", res.message || "Item expert deleted.");
            }, function (errMsg) {
              showAlert(dom.pageAlert, "err", errMsg);
            });
          });
          return;
        }
        if (act === "promote-expert") {
          clearAlert(dom.pageAlert);
          api.promotePrimary(id, function (res) {
            applyServerData(res, state.selectedItemId);
            showAlert(dom.pageAlert, "ok", res.message || "Expert promoted to Primary.");
          }, function (errMsg) {
            showAlert(dom.pageAlert, "err", errMsg);
          });
          return;
        }
        if (act === "jump-item") {
          ev.preventDefault();
          state.selectedItemId = id;
          setActiveTab("studio");
          return;
        }
      }

      // Clicking an item card in left catalog
      var itemCard = ev.target.closest(".ie-item-card");
      if (itemCard) {
        var clickedId = numOrNull(itemCard.getAttribute("data-item-id"));
        if (clickedId !== null && clickedId !== state.selectedItemId) {
          state.selectedItemId = clickedId;
          state.detailExpertFilter = "ALL";
          renderItemCatalog();
          renderSelectedItemDetail();
        }
      }
    });

    // Drawer A events
    dom.backdrop.addEventListener("click", closeDrawers);
    dom.itemDrawerClose.addEventListener("click", closeDrawers);
    dom.itemBtnCancel.addEventListener("click", closeDrawers);
    dom.itemBtnSave.addEventListener("click", saveItemFromDrawer);
    dom.fItemActive.addEventListener("change", syncItemActiveLabel);
    dom.fItemCode.addEventListener("blur", function () {
      dom.fItemCode.value = (dom.fItemCode.value || "").trim().toUpperCase();
    });
    dom.fItemCatPreset.addEventListener("change", function () {
      var val = numOrNull(dom.fItemCatPreset.value);
      if (val !== null) {
        dom.fItemCatId.value = String(val);
        dom.fItemCatCode.value = findLovCode(state.lovs.categories, val);
      }
    });
    dom.fItemCompanyId.addEventListener("change", function () {
      dom.fItemCompanyCode.value = findLovCode(state.lovs.companies, dom.fItemCompanyId.value);
    });
    dom.fItemUnitId.addEventListener("change", function () {
      dom.fItemUnitCode.value = findLovCode(state.lovs.units, dom.fItemUnitId.value);
    });
    dom.fItemDeptId.addEventListener("change", function () {
      dom.fItemDeptCode.value = findLovCode(state.lovs.departments, dom.fItemDeptId.value);
    });
    dom.fItemClearOrg.addEventListener("click", function () {
      dom.fItemCompanyId.value = "";
      dom.fItemCompanyCode.value = "";
      dom.fItemUnitId.value = "";
      dom.fItemUnitCode.value = "";
      dom.fItemDeptId.value = "";
      dom.fItemDeptCode.value = "";
    });

    // Drawer B events
    dom.exDrawerClose.addEventListener("click", closeDrawers);
    dom.exBtnCancel.addEventListener("click", closeDrawers);
    dom.exBtnSave.addEventListener("click", saveExpertFromDrawer);
    dom.fExActive.addEventListener("change", syncExpertActiveLabel);
    dom.fExTierPrimary.addEventListener("click", function () { setExpertTier("Y"); });
    dom.fExTierBackup.addEventListener("click", function () { setExpertTier("N"); });

    dom.fExCompanyId.addEventListener("change", function () {
      dom.fExCompanyCode.value = findLovCode(state.lovs.companies, dom.fExCompanyId.value);
      syncExpertSpecificityMeter();
    });
    dom.fExUnitId.addEventListener("change", function () {
      dom.fExUnitCode.value = findLovCode(state.lovs.units, dom.fExUnitId.value);
      syncExpertSpecificityMeter();
    });
    dom.fExLocationId.addEventListener("change", function () {
      dom.fExLocationCode.value = findLovCode(state.lovs.locations, dom.fExLocationId.value);
      syncExpertSpecificityMeter();
    });

    dom.fExClearScope.addEventListener("click", function () {
      dom.fExCompanyId.value = "";
      dom.fExCompanyCode.value = "";
      dom.fExUnitId.value = "";
      dom.fExUnitCode.value = "";
      dom.fExLocationId.value = "";
      dom.fExLocationCode.value = "";
      syncExpertSpecificityMeter();
    });

    dom.fExUseEmpScope.addEventListener("click", function () {
      var emp = state.selectedEmployeeObj;
      if (!emp) return;
      dom.fExCompanyId.value = emp.company_id ? String(emp.company_id) : "";
      dom.fExCompanyCode.value = findLovCode(state.lovs.companies, emp.company_id);
      dom.fExUnitId.value = emp.unit_id ? String(emp.unit_id) : "";
      dom.fExUnitCode.value = findLovCode(state.lovs.units, emp.unit_id);
      dom.fExLocationId.value = emp.location_id ? String(emp.location_id) : "";
      dom.fExLocationCode.value = findLovCode(state.lovs.locations, emp.location_id);
      syncExpertSpecificityMeter();
    });

    // Employee live search picker
    dom.fExEmpSearch.addEventListener("input", function () {
      if (empSearchTimer) clearTimeout(empSearchTimer);
      var q = dom.fExEmpSearch.value;
      empSearchTimer = setTimeout(function () { runEmployeeSearch(q); }, 220);
    });

    dom.fExEmpDropdown.addEventListener("click", function (ev) {
      var opt = ev.target.closest(".ie-emp-opt");
      if (!opt) return;
      var idx = numOrNull(opt.getAttribute("data-emp-idx"));
      var list = dom.fExEmpDropdown._results || [];
      if (idx !== null && list[idx]) {
        setSelectedEmployee(list[idx]);
      }
    });

    dom.fExEmpSelected.addEventListener("click", function (ev) {
      if (ev.target.closest("#f-ex-emp-clear")) {
        setSelectedEmployee(null);
        dom.fExEmpSearch.focus();
      }
    });

    document.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape") {
        closeDrawers();
      }
    });
  }

  function syncItemStatusPills() {
    var btns = dom.itemStatusPills.querySelectorAll(".ie-pill-btn");
    for (var i = 0; i < btns.length; i++) {
      btns[i].classList.toggle("active", btns[i].getAttribute("data-filter") === state.itemFilters.status);
    }
  }

  function syncDirStatusPills() {
    var btns = dom.dirStatusPills.querySelectorAll(".ie-pill-btn");
    for (var i = 0; i < btns.length; i++) {
      btns[i].classList.toggle("active", btns[i].getAttribute("data-status") === state.dirFilters.status);
    }
  }

  // ---------------------------------------------------------------------------
  // DOM Caching & Initialization
  // ---------------------------------------------------------------------------
  function cacheDom() {
    dom.pageAlert = root.querySelector("#ie-page-alert");
    dom.linkP113 = root.querySelector("#ie-link-p113");
    dom.btnToggleSim = root.querySelector("#ie-btn-toggle-sim");
    dom.btnRefresh = root.querySelector("#ie-btn-refresh");
    dom.btnNewItem = root.querySelector("#ie-btn-new-item");
    dom.btnNewExpert = root.querySelector("#ie-btn-new-expert");

    dom.kpiCardItems = root.querySelector("#ie-kpi-card-items");
    dom.kpiCardExperts = root.querySelector("#ie-kpi-card-experts");
    dom.kpiCardUncovered = root.querySelector("#ie-kpi-card-uncovered");
    dom.kpiCardNonCurr = root.querySelector("#ie-kpi-card-noncurr");
    dom.kpiTotalItems = root.querySelector("#ie-kpi-total-items");
    dom.kpiActiveItemsSub = root.querySelector("#ie-kpi-active-items-sub");
    dom.kpiCurrExperts = root.querySelector("#ie-kpi-curr-experts");
    dom.kpiPrimarySub = root.querySelector("#ie-kpi-primary-sub");
    dom.kpiUncovered = root.querySelector("#ie-kpi-uncovered");
    dom.kpiNonCurr = root.querySelector("#ie-kpi-noncurr");

    dom.simPanel = root.querySelector("#ie-sim-panel");
    dom.simReset = root.querySelector("#ie-sim-reset");
    dom.simItem = root.querySelector("#sim-item-id");
    dom.simCompany = root.querySelector("#sim-company-id");
    dom.simUnit = root.querySelector("#sim-unit-id");
    dom.simLocation = root.querySelector("#sim-location-id");
    dom.simDate = root.querySelector("#sim-date");
    dom.simResult = root.querySelector("#ie-sim-result");

    dom.modeTabs = root.querySelector("#ie-mode-tabs");
    dom.tabCntItems = root.querySelector("#ie-tab-cnt-items");
    dom.tabCntExperts = root.querySelector("#ie-tab-cnt-experts");
    dom.tabStudio = root.querySelector("#ie-tab-studio");
    dom.tabDirectory = root.querySelector("#ie-tab-directory");

    dom.itemCountLbl = root.querySelector("#ie-item-count-lbl");
    dom.itemQ = root.querySelector("#ie-item-q");
    dom.itemCatFilter = root.querySelector("#ie-item-cat-filter");
    dom.itemStatusPills = root.querySelector("#ie-item-status-pills");
    dom.itemList = root.querySelector("#ie-item-list");
    dom.detailContent = root.querySelector("#ie-detail-content");

    dom.dirQ = root.querySelector("#ie-dir-q");
    dom.dirItem = root.querySelector("#ie-dir-item");
    dom.dirLoc = root.querySelector("#ie-dir-loc");
    dom.dirTier = root.querySelector("#ie-dir-tier");
    dom.dirStatusPills = root.querySelector("#ie-dir-status-pills");
    dom.dirCount = root.querySelector("#ie-dir-count");
    dom.dirTableWrap = root.querySelector("#ie-dir-table-wrap");

    dom.backdrop = root.querySelector("#ie-backdrop");

    // Drawer A: Item
    dom.itemDrawer = root.querySelector("#ie-item-drawer");
    dom.itemDrawerTitle = root.querySelector("#ie-item-drawer-title");
    dom.itemDrawerSub = root.querySelector("#ie-item-drawer-sub");
    dom.itemDrawerClose = root.querySelector("#ie-item-drawer-close");
    dom.itemDrawerAlert = root.querySelector("#ie-item-drawer-alert");
    dom.itemLockNotice = root.querySelector("#ie-item-lock-notice");
    dom.itemDrawerMeta = root.querySelector("#ie-item-drawer-meta");
    dom.itemBtnCancel = root.querySelector("#ie-item-btn-cancel");
    dom.itemBtnSave = root.querySelector("#ie-item-btn-save");

    dom.fItemActive = root.querySelector("#f-item-active");
    dom.fItemActiveLbl = root.querySelector("#f-item-active-lbl");
    dom.fItemCode = root.querySelector("#f-item-code");
    dom.fItemCatPreset = root.querySelector("#f-item-cat-preset");
    dom.fItemName = root.querySelector("#f-item-name");
    dom.fItemCatId = root.querySelector("#f-item-cat-id");
    dom.fItemCatCode = root.querySelector("#f-item-cat-code");
    dom.fItemCompanyId = root.querySelector("#f-item-company-id");
    dom.fItemCompanyCode = root.querySelector("#f-item-company-code");
    dom.fItemUnitId = root.querySelector("#f-item-unit-id");
    dom.fItemUnitCode = root.querySelector("#f-item-unit-code");
    dom.fItemDeptId = root.querySelector("#f-item-dept-id");
    dom.fItemDeptCode = root.querySelector("#f-item-dept-code");
    dom.fItemClearOrg = root.querySelector("#f-item-clear-org");

    // Drawer B: Expert
    dom.expertDrawer = root.querySelector("#ie-expert-drawer");
    dom.exDrawerTitle = root.querySelector("#ie-ex-drawer-title");
    dom.exDrawerSub = root.querySelector("#ie-ex-drawer-sub");
    dom.exDrawerClose = root.querySelector("#ie-ex-drawer-close");
    dom.exDrawerAlert = root.querySelector("#ie-ex-drawer-alert");
    dom.exDrawerMeta = root.querySelector("#ie-ex-drawer-meta");
    dom.exBtnCancel = root.querySelector("#ie-ex-btn-cancel");
    dom.exBtnSave = root.querySelector("#ie-ex-btn-save");

    dom.fExActive = root.querySelector("#f-ex-active");
    dom.fExActiveLbl = root.querySelector("#f-ex-active-lbl");
    dom.fExItemId = root.querySelector("#f-ex-item-id");
    dom.fExEmpSelected = root.querySelector("#f-ex-emp-selected");
    dom.fExEmpSearch = root.querySelector("#f-ex-emp-search");
    dom.fExEmpDropdown = root.querySelector("#f-ex-emp-dropdown");
    dom.fExEmpId = root.querySelector("#f-ex-emp-id");
    dom.fExTierPrimary = root.querySelector("#f-ex-tier-primary");
    dom.fExTierBackup = root.querySelector("#f-ex-tier-backup");
    dom.fExPriority = root.querySelector("#f-ex-priority");
    dom.fExEffFrom = root.querySelector("#f-ex-eff-from");
    dom.fExEffTo = root.querySelector("#f-ex-eff-to");
    dom.fExUseEmpScope = root.querySelector("#f-ex-use-emp-scope");
    dom.fExClearScope = root.querySelector("#f-ex-clear-scope");
    dom.fExCompanyId = root.querySelector("#f-ex-company-id");
    dom.fExCompanyCode = root.querySelector("#f-ex-company-code");
    dom.fExUnitId = root.querySelector("#f-ex-unit-id");
    dom.fExUnitCode = root.querySelector("#f-ex-unit-code");
    dom.fExLocationId = root.querySelector("#f-ex-location-id");
    dom.fExLocationCode = root.querySelector("#f-ex-location-code");
    dom.fExSpecBadge = root.querySelector("#f-ex-spec-badge");
    dom.fExSpecChips = root.querySelector("#f-ex-spec-chips");
  }

  function init(options) {
    if (initialized) return;
    cfg = Object.assign({}, DEFAULTS, options || {});
    cfg.callbacks = Object.assign({}, DEFAULTS.callbacks, (options && options.callbacks) || {});

    root = document.getElementById(cfg.rootId);
    if (!root) return;

    cacheDom();

    var dataEl = document.getElementById(cfg.initDataId);
    var initData = {};
    if (dataEl && dataEl.textContent) {
      try {
        initData = JSON.parse(dataEl.textContent);
      } catch (e) {
        console.error("Failed to parse Page 103 bootstrap JSON:", e);
      }
    }

    state.today = initData.today || new Date().toISOString().slice(0, 10);
    state.page113Url = initData.page113_url || "#";
    state.page106Url = initData.page106_url || "#";
    state.lovs.companies = initData.companies || [];
    state.lovs.units = initData.units || [];
    state.lovs.locations = initData.locations || [];
    state.lovs.departments = initData.departments || [];
    state.lovs.categories = initData.categories || [];

    if (dom.linkP113) {
      dom.linkP113.href = state.page113Url;
    }
    dom.simDate.value = state.today;

    syncStaticOrgLovs();
    bindEvents();
    applyServerData(initData);
    setActiveTab(cfg.defaultTab || "studio");
    initialized = true;
  }

  return {
    init: init
  };
})();
