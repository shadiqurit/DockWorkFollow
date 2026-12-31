/* ============================================================================
   Page 108 - Approval Policy Studio Client Script (Oracle APEX 21.2)
   1. Place in: Page 108 -> JavaScript -> File URLs (#APP_FILES#p108_approval_policy_entry.js)
                OR Page 108 -> JavaScript -> Function and Global Variable Declaration
   2. Call in:  Page 108 -> JavaScript -> Execute when Page Loads:
                DFApprovalPolicyEditor.init();
   AJAX Callbacks used on Page 108:
     - SAVE_POLICY
     - SEARCH_EMPLOYEES
     - GET_WORKFLOW_CONTEXT
   ============================================================================ */

window.DFApprovalPolicyEditor = (function () {
  var initialized = false;

  function extractAjaxError(jqXHR, textStatus, errorThrown) {
    console.error("APEX AJAX Error:", { textStatus: textStatus, errorThrown: errorThrown, responseText: jqXHR && jqXHR.responseText });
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

  function init() {
    if (initialized) return;
    var root = document.getElementById("df-ap-root");
    if (!root || root.getAttribute("data-page") !== "108") return;

    var initNode = document.getElementById("df-ap-init-data");
    if (!initNode) return;
    initialized = true;

    var DATA = JSON.parse(initNode.textContent);

    var state = {
      ruleId: DATA.rule.rule_id || null,
      steps: (DATA.steps || []).map(function (s, idx) {
        return {
          uid: "s_" + idx + "_" + Date.now(),
          rule_step_id: s.rule_step_id || null,
          step_no: s.step_no,
          step_name: s.step_name || "",
          actor_type: s.actor_type || "ROLE",
          actor_id: s.actor_id || "",
          actor_label: s.actor_label || "",
          action_required: s.action_required || "APPROVE",
          approval_limit:
            s.approval_limit === null || s.approval_limit === undefined
              ? ""
              : String(s.approval_limit),
          can_review_yn: s.can_review_yn || "Y",
          can_return_yn: s.can_return_yn || "Y",
          can_reject_yn: s.can_reject_yn || "Y",
          active_yn: s.active_yn || "Y"
        };
      })
    };

    var el = {
      heading:    document.getElementById("ap-editor-heading"),
      alert:      document.getElementById("ap-editor-alert"),
      health:     document.getElementById("ap-ladder-health"),
      specPill:   document.getElementById("ap-spec-pill"),
      fixedBox:   document.getElementById("ap-fixed-steps-box"),
      stepList:   document.getElementById("ap-step-list"),
      simStatus:  document.getElementById("ap-sim-status"),
      simLine:    document.getElementById("ap-sim-timeline"),
      ruleName:   document.getElementById("f-rule-name"),
      typeId:     document.getElementById("f-type-id"),
      workflowId: document.getElementById("f-workflow-id"),
      minAmt:     document.getElementById("f-min-amount"),
      maxAmt:     document.getElementById("f-max-amount"),
      priority:   document.getElementById("f-priority-no"),
      effFrom:    document.getElementById("f-effective-from"),
      effTo:      document.getElementById("f-effective-to"),
      companyId:  document.getElementById("f-company-id"),
      locationId: document.getElementById("f-location-id"),
      unitId:     document.getElementById("f-unit-id"),
      catId:      document.getElementById("f-category-id"),
      itemId:     document.getElementById("f-item-id"),
      activeYn:   document.getElementById("f-active-yn"),
      activeLbl:  document.getElementById("f-active-label"),
      testAmt:    document.getElementById("f-test-amount"),
      btnSave:    document.getElementById("ap-btn-save")
    };

    function esc(v) {
      return apex.util.escapeHTML(v === null || v === undefined ? "" : String(v));
    }

    function fmtNum(n) {
      if (n === null || n === undefined || n === "") return "Unlimited";
      var num = Number(n);
      if (isNaN(num)) return String(n);
      return num.toLocaleString(undefined, { maximumFractionDigits: 2 });
    }

    function numOrNull(v) {
      if (v === null || v === undefined || String(v).trim() === "") return null;
      var n = Number(v);
      return isNaN(n) ? v : n;
    }

    function showAlert(kind, msg) {
      el.alert.className = "ap-alert show " + (kind === "ok" ? "ap-alert-ok" : "ap-alert-err");
      el.alert.innerHTML =
        '<span class="fa ' + (kind === "ok" ? "fa-check-circle" : "fa-exclamation-triangle") + '"></span>' +
        "<span>" + esc(msg) + "</span>";
      el.alert.scrollIntoView({ behavior: "smooth", block: "nearest" });
    }

    function clearAlert() {
      el.alert.className = "ap-alert";
      el.alert.innerHTML = "";
    }

    function fillSelect(selectEl, items, placeholder, selectedVal, labelFn, valFn) {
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

    function getSelectedWorkflow() {
      var wfId = Number(el.workflowId.value);
      for (var i = 0; i < DATA.workflows.length; i++) {
        if (DATA.workflows[i].id === wfId) return DATA.workflows[i];
      }
      return null;
    }

    function populateWorkflows(selectedWfId) {
      var tId = Number(el.typeId.value);
      var filtered = DATA.workflows.filter(function (w) {
        return w.type_id === tId;
      });
      fillSelect(
        el.workflowId,
        filtered,
        filtered.length ? "Select Workflow..." : "No active workflows for this type",
        selectedWfId,
        function (w) { return w.name + " (" + w.code + ", v" + w.version_no + ")"; },
        function (w) { return w.id; }
      );
      renderFixedSteps();
      evaluateHealthAndPreview();
    }

    function populateItems(selectedItemId) {
      var cId = el.catId.value ? Number(el.catId.value) : null;
      var filtered = DATA.items.filter(function (it) {
        return !cId || it.category_id === cId || (selectedItemId && it.id === Number(selectedItemId));
      });
      fillSelect(
        el.itemId,
        filtered,
        "All Items (No item restriction)",
        selectedItemId,
        function (it) { return it.name + " (" + it.code + ")"; },
        function (it) { return it.id; }
      );
      updateSpecificity();
    }

    function renderFixedSteps() {
      var wf = getSelectedWorkflow();
      if (!wf || !wf.fixed_steps || !wf.fixed_steps.length) {
        el.fixedBox.style.display = "none";
        el.fixedBox.innerHTML = "";
        return;
      }
      var html =
        '<div class="ap-fixed-title"><span class="fa fa-sitemap"></span> Fixed Workflow Steps Running Before Approval Ladder</div>' +
        '<div style="display:flex;flex-wrap:wrap;align-items:center;gap:6px;">';
      for (var i = 0; i < wf.fixed_steps.length; i++) {
        var fs = wf.fixed_steps[i];
        if (i > 0) html += '<span class="ap-ladder-arrow fa fa-arrow-right"></span>';
        html +=
          '<span class="ap-ladder-chip"><strong>#' + esc(fs.step_no) + "</strong> " + esc(fs.step_name) +
          ' <span style="color:#0369a1;font-size:11px;">(' + esc(fs.actor_label) + ")</span></span>";
      }
      html += "</div>";
      el.fixedBox.innerHTML = html;
      el.fixedBox.style.display = "block";
    }

    function updateSpecificity() {
      var score = 0;
      var flags = {
        item: !!el.itemId.value,
        cat:  !!el.catId.value,
        co:   !!el.companyId.value,
        loc:  !!el.locationId.value,
        unit: !!el.unitId.value
      };
      if (flags.item) score += 16;
      if (flags.cat)  score += 8;
      if (flags.co)   score += 4;
      if (flags.loc)  score += 2;
      if (flags.unit) score += 1;

      el.specPill.textContent = "Specificity " + score + " / 31";
      var chips = root.querySelectorAll("#ap-spec-chips .ap-spec-chip");
      for (var i = 0; i < chips.length; i++) {
        var key = chips[i].getAttribute("data-w");
        chips[i].classList.toggle("on", !!flags[key]);
      }
    }

    function getActorDisplay(step) {
      if (step.actor_type === "ROLE") {
        for (var i = 0; i < DATA.roles.length; i++) {
          if (DATA.roles[i].code === step.actor_id) {
            return DATA.roles[i].name + " (" + DATA.roles[i].code + ")";
          }
        }
        return step.actor_id || "Select Role";
      }
      if (step.actor_type === "EMPLOYEE") {
        return step.actor_label || step.actor_id || "Select Employee";
      }
      var map = {
        DEPT_HEAD: "Department Head",
        ITEM_EXPERT: "Item Expert",
        CONCERNED_ED: "Concerned Executive Director",
        DOCUMENT_CREATOR: "Document Creator"
      };
      return map[step.actor_type] || step.actor_type;
    }

    function getNextStepNo() {
      var maxNo = 30;
      var wf = getSelectedWorkflow();
      if (wf && wf.fixed_steps) {
        for (var i = 0; i < wf.fixed_steps.length; i++) {
          if (Number(wf.fixed_steps[i].step_no) > maxNo) maxNo = Number(wf.fixed_steps[i].step_no);
        }
      }
      for (var j = 0; j < state.steps.length; j++) {
        var n = Number(state.steps[j].step_no);
        if (!isNaN(n) && n > maxNo) maxNo = n;
      }
      return Math.ceil((maxNo + 1) / 10) * 10;
    }

    function renderSteps() {
      if (!state.steps.length) {
        el.stepList.innerHTML =
          '<div class="ap-empty" style="padding:28px 16px;">' +
          '<span class="fa fa-list-ol" style="font-size:26px;color:#94a3b8;"></span>' +
          "<h3>No approval steps yet</h3>" +
          "<p>Add cumulative authority levels (e.g., 10,000, 30,000, 50,000, 100,000, Unlimited) or click Standard Ladder.</p>" +
          "</div>";
        evaluateHealthAndPreview();
        return;
      }

      var atypes = [
        ["DEPT_HEAD", "Department Head"],
        ["ROLE", "Role"],
        ["EMPLOYEE", "Specific Employee"],
        ["CONCERNED_ED", "Concerned ED"],
        ["ITEM_EXPERT", "Item Expert"],
        ["DOCUMENT_CREATOR", "Document Creator"]
      ];
      var acts = ["APPROVE", "RECOMMEND", "FORWARD"];

      var html = "";
      for (var i = 0; i < state.steps.length; i++) {
        var s = state.steps[i];
        var isUnlimited = s.approval_limit === "" || s.approval_limit === null || s.approval_limit === undefined;
        var rowCls = "ap-step-row" + (s.active_yn === "N" ? " inactive" : "");

        html += '<div class="' + rowCls + '" data-idx="' + i + '">';
        html += '  <div class="ap-step-top">';

        html +=
          '    <div class="ap-field"><label class="ap-label">Step #</label>' +
          '<input type="number" class="ap-input ap-input-sm ap-s-no" min="1" step="1" value="' + esc(s.step_no) + '"></div>';

        html +=
          '    <div class="ap-field"><label class="ap-label">Authority Step Name</label>' +
          '<input type="text" class="ap-input ap-input-sm ap-s-name" maxlength="150" placeholder="e.g. CFO Authority" value="' +
          esc(s.step_name) + '"></div>';

        html += '    <div class="ap-field"><label class="ap-label">Actor Type</label><select class="ap-select ap-select-sm ap-s-atype">';
        for (var a = 0; a < atypes.length; a++) {
          html += '<option value="' + atypes[a][0] + '"' + (s.actor_type === atypes[a][0] ? " selected" : "") + ">" + atypes[a][1] + "</option>";
        }
        html += "</select></div>";

        html += '    <div class="ap-field"><label class="ap-label">Actor</label>';
        if (s.actor_type === "ROLE") {
          html += '<select class="ap-select ap-select-sm ap-s-aid"><option value="">Select Role...</option>';
          for (var r = 0; r < DATA.roles.length; r++) {
            var ro = DATA.roles[r];
            html += '<option value="' + esc(ro.code) + '"' + (s.actor_id === ro.code ? " selected" : "") + ">" +
              esc(ro.name + " (" + ro.code + ")") + "</option>";
          }
          html += "</select>";
        } else if (s.actor_type === "EMPLOYEE") {
          html +=
            '<div class="ap-emp-picker">' +
            '<input type="text" class="ap-input ap-input-sm ap-s-emp-search" placeholder="Search employee name or ID..." value="' +
            esc(s.actor_label || s.actor_id) + '" autocomplete="off">' +
            '<div class="ap-emp-results"></div>' +
            "</div>";
        } else {
          html += '<div class="ap-auto-actor"><span class="fa fa-magic"></span> Auto-resolved at submit</div>';
        }
        html += "</div>";

        html += '    <div class="ap-field"><label class="ap-label">Action</label><select class="ap-select ap-select-sm ap-s-act">';
        for (var ac = 0; ac < acts.length; ac++) {
          html += '<option value="' + acts[ac] + '"' + (s.action_required === acts[ac] ? " selected" : "") + ">" + acts[ac] + "</option>";
        }
        html += "</select></div>";

        html +=
          '    <div class="ap-field"><label class="ap-label">Approval Ceiling</label>' +
          '<input type="number" class="ap-input ap-input-sm ap-s-limit" min="0" step="any" placeholder="Unlimited (Final)" value="' +
          esc(isUnlimited ? "" : s.approval_limit) + '"' + (isUnlimited ? " disabled" : "") + "></div>";

        html +=
          '    <div style="display:flex;gap:4px;">' +
          '<button type="button" class="ap-btn ap-btn-icon ap-s-up" title="Move up"' + (i === 0 ? " disabled" : "") + '><span class="fa fa-arrow-up"></span></button>' +
          '<button type="button" class="ap-btn ap-btn-icon ap-s-dn" title="Move down"' + (i === state.steps.length - 1 ? " disabled" : "") + '><span class="fa fa-arrow-down"></span></button>' +
          '<button type="button" class="ap-btn ap-btn-icon ap-btn-danger-soft ap-s-del" title="Remove step"><span class="fa fa-trash-o"></span></button>' +
          "</div>";

        html += "  </div>";

        html += '  <div class="ap-step-bottom">';
        html += '    <div class="ap-step-flags">';
        html += '      <label class="ap-flag-chk"><input type="checkbox" class="ap-s-unlim"' + (isUnlimited ? " checked" : "") + "> Unlimited Final Authority</label>";
        html += '      <label class="ap-flag-chk"><input type="checkbox" class="ap-s-rev"' + (s.can_review_yn === "Y" ? " checked" : "") + "> Can Review</label>";
        html += '      <label class="ap-flag-chk"><input type="checkbox" class="ap-s-ret"' + (s.can_return_yn === "Y" ? " checked" : "") + "> Can Return</label>";
        html += '      <label class="ap-flag-chk"><input type="checkbox" class="ap-s-rej"' + (s.can_reject_yn === "Y" ? " checked" : "") + "> Can Reject</label>";
        html += '      <label class="ap-flag-chk"><input type="checkbox" class="ap-s-active"' + (s.active_yn === "Y" ? " checked" : "") + "> Active</label>";
        html += "    </div>";
        html += '    <span style="font-size:11.5px;color:#64748b;">' +
          (isUnlimited
            ? '<strong style="color:#059669;">Covers all higher amounts</strong>'
            : "Stops at \u2264 " + fmtNum(s.approval_limit)) +
          "</span>";
        html += "  </div>";
        html += "</div>";
      }
      el.stepList.innerHTML = html;
      evaluateHealthAndPreview();
    }

    function evaluateHealthAndPreview() {
      var issues = [];
      var wf = getSelectedWorkflow();
      var fixedNos = {};
      if (wf && wf.fixed_steps) {
        for (var f = 0; f < wf.fixed_steps.length; f++) {
          fixedNos[Number(wf.fixed_steps[f].step_no)] = true;
        }
      }

      var activeSteps = state.steps
        .filter(function (s) { return s.active_yn === "Y"; })
        .slice()
        .sort(function (a, b) { return Number(a.step_no) - Number(b.step_no); });

      var seenNos = {};
      for (var i = 0; i < state.steps.length; i++) {
        var st = state.steps[i];
        var sn = Number(st.step_no);
        if (!sn || sn < 1) issues.push("Every step requires a positive Step #.");
        else if (seenNos[sn]) issues.push("Duplicate Step #" + sn + " found in ladder.");
        else seenNos[sn] = true;

        if (st.active_yn === "Y" && fixedNos[sn]) {
          issues.push("Step #" + sn + " collides with a fixed workflow step. Use a higher number.");
        }
        if ((st.actor_type === "ROLE" || st.actor_type === "EMPLOYEE") && !st.actor_id) {
          issues.push("Step #" + (st.step_no || "?") + " requires selecting a " + st.actor_type.toLowerCase() + ".");
        }
      }

      for (var j = 0; j < activeSteps.length; j++) {
        var cur = activeSteps[j];
        var curLim = cur.approval_limit === "" || cur.approval_limit === null ? null : Number(cur.approval_limit);
        if (curLim === null && j < activeSteps.length - 1) {
          issues.push("Only the final active step may be Unlimited (check Step #" + cur.step_no + ").");
        }
        if (j > 0) {
          var prevLim = activeSteps[j - 1].approval_limit === "" || activeSteps[j - 1].approval_limit === null
            ? null
            : Number(activeSteps[j - 1].approval_limit);
          if (prevLim !== null && curLim !== null && curLim <= prevLim) {
            issues.push(
              "Step #" + cur.step_no + " ceiling (" + fmtNum(curLim) + ") must be greater than previous ceiling (" + fmtNum(prevLim) + ")."
            );
          }
        }
      }

      var maxRuleAmt = el.maxAmt.value !== "" ? Number(el.maxAmt.value) : null;
      if (el.activeYn.checked && activeSteps.length === 0) {
        issues.push("Active policy requires at least one active step.");
      }
      if (activeSteps.length > 0) {
        var lastLim = activeSteps[activeSteps.length - 1].approval_limit;
        var lastNum = lastLim === "" || lastLim === null ? null : Number(lastLim);
        if (maxRuleAmt === null && lastNum !== null) {
          issues.push("Open-ended policy (blank Max Amount) requires an Unlimited final step.");
        }
        if (maxRuleAmt !== null && lastNum !== null && lastNum < maxRuleAmt) {
          issues.push("Final step ceiling (" + fmtNum(lastNum) + ") must cover policy Maximum Amount (" + fmtNum(maxRuleAmt) + ").");
        }
      }

      if (issues.length > 0) {
        el.health.className = "ap-alert show ap-alert-warn";
        el.health.innerHTML =
          '<span class="fa fa-exclamation-triangle"></span><div>' + esc(issues[0]) +
          (issues.length > 1 ? " (+" + (issues.length - 1) + " more)" : "") + "</div>";
      } else if (activeSteps.length > 0) {
        el.health.className = "ap-alert show ap-alert-ok";
        el.health.innerHTML =
          '<span class="fa fa-check-circle"></span><div>Ladder valid: ' + activeSteps.length +
          " strictly increasing cumulative tier(s).</div>";
      } else {
        el.health.className = "ap-alert";
        el.health.innerHTML = "";
      }

      // Live Route Simulator
      var testAmt    = el.testAmt.value !== "" ? Number(el.testAmt.value) : 0;
      var minRuleAmt = el.minAmt.value !== "" ? Number(el.minAmt.value) : 0;
      var inRange    = testAmt >= minRuleAmt && (maxRuleAmt === null || testAmt <= maxRuleAmt);

      el.simStatus.innerHTML = inRange
        ? '<div class="ap-alert show ap-alert-ok" style="margin:0;padding:8px 11px;font-size:12px;">' +
          '<span class="fa fa-check-circle"></span><span>Matches policy range (' + fmtNum(minRuleAmt) + " - " + fmtNum(maxRuleAmt) + ").</span></div>"
        : '<div class="ap-alert show ap-alert-warn" style="margin:0;padding:8px 11px;font-size:12px;">' +
          '<span class="fa fa-info-circle"></span><span>Test amount ' + fmtNum(testAmt) +
          " is outside this policy range (" + fmtNum(minRuleAmt) + " - " + fmtNum(maxRuleAmt) + ").</span></div>";

      var tlHtml = "";
      if (wf && wf.fixed_steps) {
        for (var k = 0; k < wf.fixed_steps.length; k++) {
          var fs = wf.fixed_steps[k];
          tlHtml +=
            '<div class="ap-tl-item fixed"><div>' +
            '<div class="ap-tl-step">#' + esc(fs.step_no) + " " + esc(fs.step_name) + "</div>" +
            '<div class="ap-tl-sub">' + esc(fs.actor_label) + " · " + esc(fs.action_required) + "</div>" +
            '</div><span class="ap-badge ap-badge-future">Fixed</span></div>';
        }
      }

      var cutoffIdx = -1;
      for (var m = 0; m < activeSteps.length; m++) {
        var limVal = activeSteps[m].approval_limit === "" || activeSteps[m].approval_limit === null
          ? null
          : Number(activeSteps[m].approval_limit);
        if (limVal === null || testAmt <= limVal) {
          cutoffIdx = m;
          break;
        }
      }

      for (var n = 0; n < activeSteps.length; n++) {
        var stp = activeSteps[n];
        var lim = stp.approval_limit === "" || stp.approval_limit === null ? null : Number(stp.approval_limit);
        var cls = "included";
        var badgeHtml = '<span class="ap-badge ap-badge-cumulative">' + (lim === null ? "Unlimited" : "\u2264 " + fmtNum(lim)) + "</span>";

        if (cutoffIdx !== -1 && n === cutoffIdx) {
          cls = "cutoff";
          badgeHtml = '<span class="ap-badge ap-badge-current">Final (' + (lim === null ? "Unlimited" : "\u2264 " + fmtNum(lim)) + ")</span>";
        } else if (cutoffIdx !== -1 && n > cutoffIdx) {
          cls = "skipped";
          badgeHtml = '<span class="ap-badge ap-badge-inactive">Skipped</span>';
        }

        tlHtml +=
          '<div class="ap-tl-item ' + cls + '"><div>' +
          '<div class="ap-tl-step">#' + esc(stp.step_no) + " " + esc(stp.step_name || "Unnamed Step") + "</div>" +
          '<div class="ap-tl-sub">' + esc(getActorDisplay(stp)) + " · " + esc(stp.action_required) + "</div>" +
          "</div>" + badgeHtml + "</div>";
      }

      if (!tlHtml) {
        tlHtml = '<div style="text-align:center;padding:18px;color:#64748b;font-size:12.5px;">Select a workflow and add approval steps to preview the cumulative route.</div>';
      }
      el.simLine.innerHTML = tlHtml;
    }

    // Live AJAX Employee Search
    var empSearchTimer = null;
    function showEmployeeDropdown(inputEl, query) {
      var box = inputEl.parentNode.querySelector(".ap-emp-results");
      if (!box) return;
      var q = (query || "").trim();

      function renderOpts(list) {
        if (!list.length) {
          box.innerHTML = '<div style="padding:8px 10px;font-size:12px;color:#64748b;">No matching active employees</div>';
          box.classList.add("open");
          return;
        }
        var h = "";
        for (var i = 0; i < list.length; i++) {
          h +=
            '<div class="ap-emp-opt" data-code="' + esc(list[i].code) + '" data-label="' +
            esc(list[i].name + " (" + list[i].code + ")") + '"><span>' + esc(list[i].name) +
            "</span><strong>" + esc(list[i].code) + "</strong></div>";
        }
        box.innerHTML = h;
        box.classList.add("open");
      }

      if (q.length < 2) {
        var low = q.toLowerCase();
        var local = DATA.employees
          .filter(function (e) {
            return !low || e.name.toLowerCase().indexOf(low) !== -1 || e.code.toLowerCase().indexOf(low) !== -1;
          })
          .slice(0, 20);
        renderOpts(local);
        return;
      }

      clearTimeout(empSearchTimer);
      empSearchTimer = setTimeout(function () {
        apex.server.process(
          "SEARCH_EMPLOYEES",
          { x01: q },
          {
            dataType: "json",
            success: function (res) {
              if (res && res.ok && res.items) renderOpts(res.items);
            },
            error: function (jqXHR, textStatus, errorThrown) {
              extractAjaxError(jqXHR, textStatus, errorThrown);
            }
          }
        );
      }, 220);
    }

    // Initialize Dropdowns
    fillSelect(el.typeId, DATA.doc_types, "Select Document Type...", DATA.rule.type_id,
      function (d) { return d.name + " (" + d.code + ")"; }, function (d) { return d.id; });
    fillSelect(el.companyId, DATA.companies, "All Companies", DATA.rule.company_id,
      function (x) { return x.label; }, function (x) { return x.id; });
    fillSelect(el.locationId, DATA.locations, "All Locations", DATA.rule.location_id,
      function (x) { return x.label; }, function (x) { return x.id; });
    fillSelect(el.unitId, DATA.units, "All Units / Branches", DATA.rule.unit_id,
      function (x) { return x.label; }, function (x) { return x.id; });
    fillSelect(el.catId, DATA.categories, "All Item Categories", DATA.rule.item_category_id,
      function (x) { return x.label; }, function (x) { return x.id; });

    populateWorkflows(DATA.rule.workflow_id);
    populateItems(DATA.rule.item_id);
    updateSpecificity();
    renderSteps();

    // Header & Scope Event Listeners
    el.ruleName.addEventListener("input", function () {
      el.heading.textContent = el.ruleName.value.trim() || (state.ruleId ? "Edit Approval Policy" : "Create Approval Policy");
    });
    el.typeId.addEventListener("change", function () { populateWorkflows(null); });
    el.workflowId.addEventListener("change", function () { renderFixedSteps(); evaluateHealthAndPreview(); });
    el.catId.addEventListener("change", function () { populateItems(null); });
    el.itemId.addEventListener("change", updateSpecificity);
    el.companyId.addEventListener("change", updateSpecificity);
    el.locationId.addEventListener("change", updateSpecificity);
    el.unitId.addEventListener("change", updateSpecificity);
    el.minAmt.addEventListener("input", evaluateHealthAndPreview);
    el.maxAmt.addEventListener("input", evaluateHealthAndPreview);
    el.testAmt.addEventListener("input", evaluateHealthAndPreview);
    el.activeYn.addEventListener("change", function () {
      el.activeLbl.textContent = el.activeYn.checked ? "Active" : "Inactive (Draft)";
      evaluateHealthAndPreview();
    });

    document.getElementById("ap-toggle-scope").addEventListener("click", function () {
      var bd = document.getElementById("ap-scope-body");
      var hidden = bd.style.display === "none";
      bd.style.display = hidden ? "block" : "none";
      this.textContent = hidden ? "Collapse" : "Expand";
    });

    document.getElementById("ap-sim-presets").addEventListener("click", function (ev) {
      var btn = ev.target.closest(".ap-preset-btn");
      if (!btn) return;
      var all = root.querySelectorAll(".ap-preset-btn");
      for (var i = 0; i < all.length; i++) all[i].classList.remove("active");
      btn.classList.add("active");
      el.testAmt.value = btn.getAttribute("data-amt");
      evaluateHealthAndPreview();
    });

    // Ladder Toolbar Listeners (supports unlimited tiers: 4, 5, 6, 10+ tiers)
    document.getElementById("ap-btn-add-step").addEventListener("click", function () {
      // If the final active tier is Unlimited, insert the new tier right before it
      // so admins can seamlessly expand beyond 4 tiers without triggering an ordering error.
      var unlimIdx = -1;
      for (var i = state.steps.length - 1; i >= 0; i--) {
        if (state.steps[i].active_yn === "Y") {
          if (state.steps[i].approval_limit === "" || state.steps[i].approval_limit === null) {
            unlimIdx = i;
          }
          break;
        }
      }

      if (unlimIdx >= 0) {
        var prevLimit = 0;
        for (var k = unlimIdx - 1; k >= 0; k--) {
          if (state.steps[k].active_yn === "Y" && state.steps[k].approval_limit !== "" && state.steps[k].approval_limit !== null) {
            prevLimit = Number(state.steps[k].approval_limit) || 0;
            break;
          }
        }
        var suggestedLimit = prevLimit > 0 ? String(prevLimit * 2) : "10000";
        var insertStepNo = Number(state.steps[unlimIdx].step_no) || getNextStepNo();
        state.steps[unlimIdx].step_no = insertStepNo + 10;
        state.steps.splice(unlimIdx, 0, {
          uid: "new_" + Date.now(),
          rule_step_id: null,
          step_no: insertStepNo,
          step_name: "",
          actor_type: "ROLE",
          actor_id: "",
          actor_label: "",
          action_required: "APPROVE",
          approval_limit: suggestedLimit,
          can_review_yn: "Y",
          can_return_yn: "Y",
          can_reject_yn: "Y",
          active_yn: "Y"
        });
      } else {
        state.steps.push({
          uid: "new_" + Date.now(),
          rule_step_id: null,
          step_no: getNextStepNo(),
          step_name: "",
          actor_type: "ROLE",
          actor_id: "",
          actor_label: "",
          action_required: "APPROVE",
          approval_limit: "",
          can_review_yn: "Y",
          can_return_yn: "Y",
          can_reject_yn: "Y",
          active_yn: "Y"
        });
      }
      renderSteps();
    });

    document.getElementById("ap-btn-renumber").addEventListener("click", function () {
      var base = 40;
      var wf = getSelectedWorkflow();
      if (wf && wf.fixed_steps && wf.fixed_steps.length) {
        var maxF = 0;
        for (var i = 0; i < wf.fixed_steps.length; i++) {
          if (Number(wf.fixed_steps[i].step_no) > maxF) maxF = Number(wf.fixed_steps[i].step_no);
        }
        base = Math.ceil((maxF + 1) / 10) * 10;
      }
      for (var j = 0; j < state.steps.length; j++) {
        state.steps[j].step_no = base + j * 10;
      }
      renderSteps();
    });

    document.getElementById("ap-btn-template").addEventListener("click", function () {
      function applyTpl() {
        function hasRole(code) {
          return DATA.roles.some(function (r) { return r.code === code; });
        }
        state.steps = [
          { uid: "t1", rule_step_id: null, step_no: 40, step_name: "Head of Purchase Dept. (HPD)", actor_type: "ROLE", actor_id: hasRole("PURCHASE_HEAD") ? "PURCHASE_HEAD" : "", actor_label: "", action_required: "APPROVE", approval_limit: "10000", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" },
          { uid: "t2", rule_step_id: null, step_no: 50, step_name: "Concerned ED", actor_type: "CONCERNED_ED", actor_id: "", actor_label: "Concerned ED", action_required: "APPROVE", approval_limit: "50000", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" },
          { uid: "t3", rule_step_id: null, step_no: 60, step_name: "Finance Director (FD)", actor_type: "ROLE", actor_id: hasRole("CFO") ? "CFO" : "", actor_label: "", action_required: "APPROVE", approval_limit: "200000", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" },
          { uid: "t4", rule_step_id: null, step_no: 70, step_name: "Managing Director (MD)", actor_type: "ROLE", actor_id: hasRole("MANAGING_DIRECTOR") ? "MANAGING_DIRECTOR" : "", actor_label: "", action_required: "APPROVE", approval_limit: "", can_review_yn: "Y", can_return_yn: "Y", can_reject_yn: "Y", active_yn: "Y" }
        ];
        renderSteps();
      }

      if (state.steps.length > 0) {
        apex.message.confirm("Replace current ladder rows with the standard 4-tier financial delegation template?", function (ok) {
          if (ok) applyTpl();
        });
      } else {
        applyTpl();
      }
    });

    // Delegated Step Row Listeners
    el.stepList.addEventListener("input", function (ev) {
      var row = ev.target.closest(".ap-step-row");
      if (!row) return;
      var st = state.steps[Number(row.getAttribute("data-idx"))];
      if (!st) return;

      if (ev.target.classList.contains("ap-s-no")) {
        st.step_no = ev.target.value;
        evaluateHealthAndPreview();
      } else if (ev.target.classList.contains("ap-s-name")) {
        st.step_name = ev.target.value;
        evaluateHealthAndPreview();
      } else if (ev.target.classList.contains("ap-s-limit")) {
        st.approval_limit = ev.target.value;
        evaluateHealthAndPreview();
      } else if (ev.target.classList.contains("ap-s-emp-search")) {
        st.actor_id = "";
        st.actor_label = ev.target.value;
        showEmployeeDropdown(ev.target, ev.target.value);
      }
    });

    el.stepList.addEventListener("focusin", function (ev) {
      if (ev.target.classList.contains("ap-s-emp-search")) {
        showEmployeeDropdown(ev.target, ev.target.value);
      }
    });

    el.stepList.addEventListener("change", function (ev) {
      var row = ev.target.closest(".ap-step-row");
      if (!row) return;
      var st = state.steps[Number(row.getAttribute("data-idx"))];
      if (!st) return;

      if (ev.target.classList.contains("ap-s-atype")) {
        st.actor_type = ev.target.value;
        st.actor_id = "";
        st.actor_label = "";
        renderSteps();
      } else if (ev.target.classList.contains("ap-s-aid")) {
        st.actor_id = ev.target.value;
        evaluateHealthAndPreview();
      } else if (ev.target.classList.contains("ap-s-act")) {
        st.action_required = ev.target.value;
        evaluateHealthAndPreview();
      } else if (ev.target.classList.contains("ap-s-unlim")) {
        if (ev.target.checked) {
          st.approval_limit = "";
        } else {
          var prevLim = 0;
          var idxCur = Number(row.getAttribute("data-idx"));
          for (var p = idxCur - 1; p >= 0; p--) {
            if (state.steps[p].active_yn === "Y" && state.steps[p].approval_limit !== "" && state.steps[p].approval_limit !== null) {
              prevLim = Number(state.steps[p].approval_limit) || 0;
              break;
            }
          }
          st.approval_limit = prevLim > 0 ? String(prevLim * 2) : "10000";
        }
        renderSteps();
      } else if (ev.target.classList.contains("ap-s-rev")) {
        st.can_review_yn = ev.target.checked ? "Y" : "N";
      } else if (ev.target.classList.contains("ap-s-ret")) {
        st.can_return_yn = ev.target.checked ? "Y" : "N";
      } else if (ev.target.classList.contains("ap-s-rej")) {
        st.can_reject_yn = ev.target.checked ? "Y" : "N";
      } else if (ev.target.classList.contains("ap-s-active")) {
        st.active_yn = ev.target.checked ? "Y" : "N";
        renderSteps();
      }
    });

    el.stepList.addEventListener("click", function (ev) {
      var empOpt = ev.target.closest(".ap-emp-opt");
      if (empOpt) {
        var idxE = Number(empOpt.closest(".ap-step-row").getAttribute("data-idx"));
        state.steps[idxE].actor_id = empOpt.getAttribute("data-code");
        state.steps[idxE].actor_label = empOpt.getAttribute("data-label");
        renderSteps();
        return;
      }

      var row = ev.target.closest(".ap-step-row");
      if (!row) return;
      var idx = Number(row.getAttribute("data-idx"));

      if (ev.target.closest(".ap-s-up") && idx > 0) {
        var tmpNo = state.steps[idx].step_no;
        state.steps[idx].step_no = state.steps[idx - 1].step_no;
        state.steps[idx - 1].step_no = tmpNo;
        var swp = state.steps[idx];
        state.steps[idx] = state.steps[idx - 1];
        state.steps[idx - 1] = swp;
        renderSteps();
      } else if (ev.target.closest(".ap-s-dn") && idx < state.steps.length - 1) {
        var tmpNo2 = state.steps[idx].step_no;
        state.steps[idx].step_no = state.steps[idx + 1].step_no;
        state.steps[idx + 1].step_no = tmpNo2;
        var swp2 = state.steps[idx];
        state.steps[idx] = state.steps[idx + 1];
        state.steps[idx + 1] = swp2;
        renderSteps();
      } else if (ev.target.closest(".ap-s-del")) {
        state.steps.splice(idx, 1);
        renderSteps();
      }
    });

    document.addEventListener("click", function (ev) {
      if (!ev.target.closest(".ap-emp-picker")) {
        var openBoxes = root.querySelectorAll(".ap-emp-results.open");
        for (var i = 0; i < openBoxes.length; i++) openBoxes[i].classList.remove("open");
      }
    });

    // Save Policy (Atomic AJAX POST via apex.server.chunk -> f01)
    el.btnSave.addEventListener("click", function () {
      clearAlert();
      if (!el.ruleName.value.trim()) {
        showAlert("err", "Policy Name is required.");
        el.ruleName.focus();
        return;
      }
      if (!el.workflowId.value) {
        showAlert("err", "Please select both Document Type and Workflow.");
        el.workflowId.focus();
        return;
      }

      var payload = {
        rule_id:          numOrNull(state.ruleId),
        workflow_id:      numOrNull(el.workflowId.value),
        rule_name:        el.ruleName.value.trim(),
        company_id:       numOrNull(el.companyId.value),
        unit_id:          numOrNull(el.unitId.value),
        location_id:      numOrNull(el.locationId.value),
        item_category_id: numOrNull(el.catId.value),
        item_id:          numOrNull(el.itemId.value),
        min_amount:       numOrNull(el.minAmt.value),
        max_amount:       numOrNull(el.maxAmt.value),
        priority_no:      numOrNull(el.priority.value),
        effective_from:   el.effFrom.value,
        effective_to:     el.effTo.value || null,
        active_yn:        el.activeYn.checked ? "Y" : "N",
        steps: state.steps.map(function (s) {
          return {
            rule_step_id:    numOrNull(s.rule_step_id),
            step_no:         numOrNull(s.step_no),
            step_name:       (s.step_name || "").trim(),
            actor_type:      s.actor_type,
            actor_id:        s.actor_type === "ROLE" || s.actor_type === "EMPLOYEE" ? s.actor_id || null : null,
            action_required: s.action_required,
            approval_limit:  numOrNull(s.approval_limit),
            can_review_yn:   s.can_review_yn,
            can_return_yn:   s.can_return_yn,
            can_reject_yn:   s.can_reject_yn,
            active_yn:       s.active_yn
          };
        })
      };

      var chunks = apex.server.chunk(JSON.stringify(payload));
      var f01Arr = Array.isArray(chunks) ? chunks : [chunks];

      el.btnSave.disabled = true;
      el.btnSave.innerHTML = '<span class="fa fa-refresh fa-spin"></span> Saving...';

      apex.server.process(
        "SAVE_POLICY",
        { f01: f01Arr },
        {
          dataType: "json",
          success: function (res) {
            el.btnSave.disabled = false;
            el.btnSave.innerHTML = '<span class="fa fa-save"></span> Save Policy';
            if (res && res.ok) {
              showAlert("ok", res.message || "Approval policy saved successfully.");
              if (!state.ruleId && res.edit_url) {
                setTimeout(function () { window.location.href = res.edit_url; }, 650);
              } else if (res.steps) {
                state.ruleId = res.rule_id;
                state.steps = res.steps.map(function (s, idx) {
                  return {
                    uid: "sv_" + idx + "_" + Date.now(),
                    rule_step_id: s.rule_step_id,
                    step_no: s.step_no,
                    step_name: s.step_name,
                    actor_type: s.actor_type,
                    actor_id: s.actor_id || "",
                    actor_label: s.actor_label || "",
                    action_required: s.action_required,
                    approval_limit:
                      s.approval_limit === null || s.approval_limit === undefined
                        ? ""
                        : String(s.approval_limit),
                    can_review_yn: s.can_review_yn,
                    can_return_yn: s.can_return_yn,
                    can_reject_yn: s.can_reject_yn,
                    active_yn: s.active_yn
                  };
                });
                renderSteps();
              }
            } else {
              showAlert("err", (res && (res.error_msg || res.error)) || "Unable to save approval policy.");
            }
          },
          error: function (jqXHR, textStatus, errorThrown) {
            el.btnSave.disabled = false;
            el.btnSave.innerHTML = '<span class="fa fa-save"></span> Save Policy';
            showAlert("err", "Save failed: " + extractAjaxError(jqXHR, textStatus, errorThrown));
          }
        }
      );
    });
  }

  return { init: init };
})();
