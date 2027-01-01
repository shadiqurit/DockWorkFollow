/* ============================================================================
   Page 106 - Approval Policies List Client Script (Oracle APEX 21.2)
   1. Place in: Page 106 -> JavaScript -> File URLs (#APP_FILES#p106_approval_policy_list.js)
                OR Page 106 -> JavaScript -> Function and Global Variable Declaration
   2. Call in:  Page 106 -> JavaScript -> Execute when Page Loads:
                DFApprovalPolicyList.init();
   AJAX Callbacks used on Page 106:
     - TOGGLE_RULE_ACTIVE
     - CLONE_RULE
     - DELETE_RULE (Super Admin only)
   ============================================================================ */

window.DFApprovalPolicyList = (function () {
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
    if (!root || root.getAttribute("data-page") !== "106") return;
    initialized = true;

    var qInput      = document.getElementById("ap-filter-q");
    var typeSelect  = document.getElementById("ap-filter-type");
    var statusPills = root.querySelectorAll("#ap-status-pills .ap-pill-btn");
    var viewPills   = root.querySelectorAll("#ap-view-pills .ap-pill-btn");
    var cardsView   = document.getElementById("ap-cards-view");
    var tableView   = document.getElementById("ap-table-view");
    var noMatch     = document.getElementById("ap-no-match");
    var countEl     = document.getElementById("ap-result-count");
    var alertEl     = document.getElementById("ap-list-alert");

    var currentStatus = "ALL";
    var currentView   = "cards";

    function showAlert(type, msg) {
      if (!alertEl) return;
      alertEl.className = "ap-alert show " + (type === "ok" ? "ap-alert-ok" : "ap-alert-err");
      alertEl.innerHTML =
        '<span class="fa ' + (type === "ok" ? "fa-check-circle" : "fa-exclamation-triangle") + '"></span>' +
        "<span>" + apex.util.escapeHTML(msg) + "</span>";
      alertEl.scrollIntoView({ behavior: "smooth", block: "nearest" });
    }

    function matchesFilter(el, q, typeId) {
      var okStatus = currentStatus === "ALL" || el.getAttribute("data-status") === currentStatus;
      var okType   = !typeId || el.getAttribute("data-type") === typeId;
      var okQuery  = !q || (el.getAttribute("data-search") || "").indexOf(q) !== -1;
      return okStatus && okType && okQuery;
    }

    function applyFilters() {
      if (!cardsView) return;
      var q      = (qInput ? qInput.value : "").trim().toLowerCase();
      var typeId = typeSelect ? typeSelect.value : "";
      var visibleCount = 0;

      var cards = root.querySelectorAll(".ap-filterable");
      for (var i = 0; i < cards.length; i++) {
        var show = matchesFilter(cards[i], q, typeId);
        cards[i].style.display = show ? "" : "none";
        if (show) visibleCount++;
      }

      var rows = root.querySelectorAll(".ap-filterable-row");
      for (var j = 0; j < rows.length; j++) {
        rows[j].style.display = matchesFilter(rows[j], q, typeId) ? "" : "none";
      }

      if (countEl) {
        countEl.textContent = visibleCount + (visibleCount === 1 ? " policy" : " policies");
      }
      if (noMatch) {
        noMatch.style.display = visibleCount === 0 ? "block" : "none";
      }
      if (cardsView) {
        cardsView.style.display = visibleCount > 0 && currentView === "cards" ? "grid" : "none";
      }
      if (tableView) {
        tableView.style.display = visibleCount > 0 && currentView === "table" ? "block" : "none";
      }
    }

    if (qInput)     qInput.addEventListener("input", applyFilters);
    if (typeSelect) typeSelect.addEventListener("change", applyFilters);

    for (var s = 0; s < statusPills.length; s++) {
      statusPills[s].addEventListener("click", function () {
        for (var k = 0; k < statusPills.length; k++) statusPills[k].classList.remove("active");
        this.classList.add("active");
        currentStatus = this.getAttribute("data-status");
        applyFilters();
      });
    }

    for (var v = 0; v < viewPills.length; v++) {
      viewPills[v].addEventListener("click", function () {
        for (var k = 0; k < viewPills.length; k++) viewPills[k].classList.remove("active");
        this.classList.add("active");
        currentView = this.getAttribute("data-view");
        applyFilters();
      });
    }

    root.addEventListener("click", function (ev) {
      var toggleBtn = ev.target.closest(".ap-js-toggle");
      if (toggleBtn) {
        var ruleId = toggleBtn.getAttribute("data-id");
        var target = toggleBtn.getAttribute("data-target");
        var name   = toggleBtn.getAttribute("data-name");
        var verb   = target === "Y" ? "Activate" : "Deactivate";

        apex.message.confirm(verb + ' policy "' + name + '"?', function (confirmed) {
          if (!confirmed) return;
          toggleBtn.disabled = true;
          apex.server.process(
            "TOGGLE_RULE_ACTIVE",
            { x01: ruleId, x02: target },
            {
              dataType: "json",
              success: function (res) {
                if (res && res.ok) {
                  window.location.reload();
                } else {
                  toggleBtn.disabled = false;
                  showAlert("err", (res && (res.error_msg || res.error)) || "Unable to update policy status.");
                }
              },
              error: function (jqXHR, textStatus, errorThrown) {
                toggleBtn.disabled = false;
                showAlert("err", "Status update failed: " + extractAjaxError(jqXHR, textStatus, errorThrown));
              }
            }
          );
        });
        return;
      }

      var cloneBtn = ev.target.closest(".ap-js-clone");
      if (cloneBtn) {
        var cid   = cloneBtn.getAttribute("data-id");
        var cname = cloneBtn.getAttribute("data-name");

        apex.message.confirm('Clone "' + cname + '" as an inactive draft policy?', function (confirmed) {
          if (!confirmed) return;
          cloneBtn.disabled = true;
          apex.server.process(
            "CLONE_RULE",
            { x01: cid },
            {
              dataType: "json",
              success: function (res) {
                if (res && res.ok && res.edit_url) {
                  window.location.href = res.edit_url;
                } else {
                  cloneBtn.disabled = false;
                  showAlert("err", (res && (res.error_msg || res.error)) || "Unable to clone policy.");
                }
              },
            error: function (jqXHR, textStatus, errorThrown) {
              cloneBtn.disabled = false;
              showAlert("err", "Clone failed: " + extractAjaxError(jqXHR, textStatus, errorThrown));
            }
          }
        );
      });
      return;
    }

    var delBtn = ev.target.closest(".ap-js-delete");
    if (delBtn) {
      var did   = delBtn.getAttribute("data-id");
      var dname = delBtn.getAttribute("data-name");

      apex.message.confirm('Permanently delete approval policy "' + dname + '"? Allowed only when no document route transactions reference it.', function (confirmed) {
        if (!confirmed) return;
        delBtn.disabled = true;
        apex.server.process(
          "DELETE_RULE",
          { x01: did },
          {
            dataType: "json",
            success: function (res) {
              if (res && res.ok) {
                window.location.reload();
              } else {
                delBtn.disabled = false;
                showAlert("err", (res && (res.error_msg || res.error)) || "Unable to delete policy.");
              }
            },
            error: function (jqXHR, textStatus, errorThrown) {
              delBtn.disabled = false;
              showAlert("err", "Delete failed: " + extractAjaxError(jqXHR, textStatus, errorThrown));
            }
          }
        );
      });
    }
    });
  }

  return { init: init };
})();
