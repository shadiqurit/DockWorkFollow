/* ============================================================================
   Page 120 - Create / Edit Document Studio (Global Module)
   Load via: Page 120 -> JavaScript -> Function and Global Variable Declaration
             OR Static Application File (#APP_FILES#p120_document_create_global.js)
   ============================================================================ */

var DFDocumentCreatePage = (function () {
  "use strict";

  var S = {
    cfg: null,
    boot: null,
    user: null,
    types: [],
    items: [],
    companies: [],
    branches: [],
    departments: [],
    drafts: [],
    urls: {},
    maxFileBytes: 10485760,
    // Current document state
    docId: null,
    docNo: null,
    status: "NEW", // NEW | DRAFT | RETURNED
    versionNo: 1,
    lockVersion: 0,
    canDelete: false,
    typeId: null,
    priority: "NORMAL",
    lines: [],
    committedAtts: [],
    stagedAtts: [],
    routePreview: null,
    routeLoading: false,
    routeTimer: null,
    dirty: false,
    sourceMode: false,
    drwFilter: "ALL",
    busy: false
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

  function num(v) {
    var n = parseFloat(v);
    return isNaN(n) ? 0 : n;
  }

  function fmtMoney(v, cur) {
    var n = num(v);
    return (cur ? cur + " " : "") + n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  function fmtBytes(b) {
    var n = num(b);
    if (n < 1024) return n + " B";
    if (n < 1048576) return (n / 1024).toFixed(1) + " KB";
    return (n / 1048576).toFixed(2) + " MB";
  }

  function docKey() {
    return S.docId ? String(S.docId) : "NEW";
  }

  function selectedType() {
    for (var i = 0; i < S.types.length; i++) {
      if (Number(S.types[i].type_id) === Number(S.typeId)) return S.types[i];
    }
    return null;
  }

  function isPurchase() {
    var t = selectedType();
    return !!(t && t.is_purchase_yn === "Y");
  }

  function isSuperAdmin() {
    return !!(S.user && S.user.is_super_admin_yn === "Y");
  }

  // ---------------------------------------------------------------------------
  // AJAX helper (supports chunked CLOB payloads for APEX 21.2)
  // ---------------------------------------------------------------------------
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
          if (res && res.ok === false) {
            reject(new Error(res.error_msg || "Operation failed."));
          } else {
            resolve(res || { ok: true });
          }
        },
        error: function (jqXHR, textStatus, errorThrown) {
          var msg = errorThrown || textStatus || "Server request failed.";
          try {
            var parsed = JSON.parse(jqXHR.responseText);
            if (parsed && (parsed.error_msg || parsed.error)) {
              msg = parsed.error_msg || parsed.error;
            }
          } catch (e) { /* ignore */ }
          reject(new Error(msg));
        }
      });
    });
  }

  // ---------------------------------------------------------------------------
  // Alerts & Dirty state
  // ---------------------------------------------------------------------------
  function showAlert(id, kind, msg) {
    var el = $(id);
    if (!el) return;
    if (!msg) {
      el.className = "dc-alert";
      el.innerHTML = "";
      return;
    }
    var icon = kind === "ok" ? "fa-check-circle" : (kind === "warn" ? "fa-exclamation-triangle" : (kind === "info" ? "fa-info-circle" : "fa-times-circle"));
    el.className = "dc-alert show dc-alert-" + kind;
    el.innerHTML = '<span class="fa ' + icon + '"></span><span style="flex:1;">' + esc(msg) + '</span>' +
      '<button type="button" class="dc-btn dc-btn-xs dc-btn-gh" onclick="this.parentNode.className=\'dc-alert\'">&times;</button>';
  }

  function setDirty(flag) {
    S.dirty = !!flag;
    var b = $("dc-dirty-badge");
    if (b) b.style.display = S.dirty ? "inline-flex" : "none";
  }

  function setBusy(flag) {
    S.busy = !!flag;
    ["dc-btn-save", "dc-btn-submit", "dc-sm-confirm", "dc-cm-confirm", "dc-btn-delete-doc"].forEach(function (id) {
      var el = $(id);
      if (el) el.disabled = S.busy;
    });
  }

  // ---------------------------------------------------------------------------
  // Populate Dropdowns
  // ---------------------------------------------------------------------------
  function fillSelect(id, rows, valKey, lblKey, placeholder) {
    var el = $(id);
    if (!el) return;
    var html = placeholder ? '<option value="">' + esc(placeholder) + "</option>" : "";
    for (var i = 0; i < rows.length; i++) {
      html += '<option value="' + esc(rows[i][valKey]) + '">' + esc(rows[i][lblKey]) + "</option>";
    }
    el.innerHTML = html;
  }

  function populateMasterSelects() {
    fillSelect("dc-comp", S.companies, "id", "label", "-- Select Company --");
    fillSelect("dc-unit", S.branches, "id", "label", "-- Select Unit / Branch --");
    fillSelect("dc-loc", S.branches, "id", "label", "-- Select Location --");
    fillSelect("dc-dept", S.departments, "id", "label", "-- Select Department --");

    var itemOpts = S.items.map(function (it) {
      return {
        id: it.item_id,
        label: it.item_name + " (" + it.item_code + ")" + (it.category_code ? " [" + it.category_code + "]" : "")
      };
    });
    fillSelect("dc-primary-item", itemOpts, "id", "label", "-- Select Primary Item --");
  }

  // ---------------------------------------------------------------------------
  // Render Document Type Cards
  // ---------------------------------------------------------------------------
  function renderTypeCards() {
    var wrap = $("dc-type-grid");
    if (!wrap) return;
    var locked = S.status === "RETURNED";
    $("dc-type-lock-note").style.display = locked ? "inline-flex" : "none";

    if (!S.types.length) {
      wrap.innerHTML = '<div class="dc-empty-sm">No active Document Types configured. Ask Workflow Admin to set up Page 101.</div>';
      return;
    }

    var html = "";
    for (var i = 0; i < S.types.length; i++) {
      var t = S.types[i];
      var active = Number(t.type_id) === Number(S.typeId);
      var badges = '<span class="dc-code">' + esc(t.type_code) + "</span>";
      if (t.is_purchase_yn === "Y") {
        badges += '<span class="dc-b dc-b-vi"><span class="fa fa-shopping-cart"></span> Purchase</span>';
      }
      if (Number(t.active_wf_count || 0) === 0) {
        badges += '<span class="dc-b dc-b-wn">No Active Workflow</span>';
      }
      html += '<button type="button" class="dc-type-card' + (active ? " active" : "") + (locked ? " locked" : "") + '" data-type-id="' + esc(t.type_id) + '">' +
        '<div class="dc-row" style="justify-content:space-between;">' + badges + "</div>" +
        '<div class="dc-type-name">' + esc(t.type_name) + "</div>" +
        '<div class="dc-type-desc">' + esc(t.description || "Prefix: " + t.number_prefix) + "</div>" +
      "</button>";
    }
    wrap.innerHTML = html;

    var cards = wrap.querySelectorAll(".dc-type-card");
    for (var j = 0; j < cards.length; j++) {
      cards[j].addEventListener("click", function () {
        if (S.status === "RETURNED") return;
        var tid = Number(this.getAttribute("data-type-id"));
        if (tid !== Number(S.typeId)) {
          S.typeId = tid;
          setDirty(true);
          renderTypeCards();
          syncPurchaseVisibility();
          scheduleRoutePreview();
          renderChecklist();
        }
      });
    }
  }

  function syncPurchaseVisibility() {
    var pur = isPurchase();
    $("dc-purchase-card").style.display = pur ? "block" : "none";
    $("dc-att-step-num").textContent = pur ? "5" : "4";
    if (pur && !S.lines.length) {
      renderPurchaseLines();
    }
  }

  // ---------------------------------------------------------------------------
  // Header & Status UI
  // ---------------------------------------------------------------------------
  function renderHeaderState() {
    var badge = $("dc-status-badge");
    var docno = $("dc-docno-badge");
    var title = $("dc-page-title");
    var subLbl = $("dc-btn-submit-lbl");
    var btnCancel = $("dc-btn-cancel-doc");
    var btnDelete = $("dc-btn-delete-doc");

    if (S.status === "RETURNED") {
      title.textContent = "Revise & Resubmit Document";
      badge.className = "dc-b dc-b-wn";
      badge.textContent = "RETURNED (v" + S.versionNo + ")";
      subLbl.textContent = "Resubmit Document";
    } else if (S.status === "DRAFT" && S.docId) {
      title.textContent = "Edit Draft Document";
      badge.className = "dc-b dc-b-pr";
      badge.textContent = "DRAFT #" + S.docId;
      subLbl.textContent = "Submit for Approval";
    } else {
      title.textContent = "Create Document";
      badge.className = "dc-b dc-b-mu";
      badge.textContent = "NEW DRAFT";
      subLbl.textContent = "Submit for Approval";
    }

    if (S.docNo) {
      docno.textContent = S.docNo;
      docno.style.display = "inline-block";
    } else {
      docno.style.display = "none";
    }

    btnCancel.style.display = S.docId ? "inline-flex" : "none";
    btnDelete.style.display = (S.docId && S.status === "DRAFT" && S.canDelete && isSuperAdmin()) ? "inline-flex" : "none";
  }

  // ---------------------------------------------------------------------------
  // Rich Text Editor Helpers
  // ---------------------------------------------------------------------------
  function getBodyHtml() {
    return S.sourceMode ? $("dc-body-source").value : $("dc-body-editor").innerHTML;
  }

  function setBodyHtml(html) {
    var v = html || "";
    $("dc-body-editor").innerHTML = v;
    $("dc-body-source").value = v;
    updateWordCount();
  }

  function updateWordCount() {
    var tmp = document.createElement("div");
    tmp.innerHTML = getBodyHtml();
    var txt = (tmp.textContent || tmp.innerText || "").trim();
    var words = txt ? txt.split(/\s+/).length : 0;
    $("dc-word-count").textContent = words + (words === 1 ? " word" : " words");
  }

  function bindRteToolbar() {
    var bar = $("dc-rte-bar");
    var ed = $("dc-body-editor");
    var src = $("dc-body-source");

    bar.addEventListener("click", function (ev) {
      var btn = ev.target.closest("button");
      if (!btn) return;

      if (btn.id === "dc-rte-src-btn") {
        S.sourceMode = !S.sourceMode;
        btn.classList.toggle("active", S.sourceMode);
        if (S.sourceMode) {
          src.value = ed.innerHTML;
          ed.style.display = "none";
          src.style.display = "block";
          src.focus();
        } else {
          ed.innerHTML = src.value;
          src.style.display = "none";
          ed.style.display = "block";
          ed.focus();
        }
        updateWordCount();
        return;
      }

      if (S.sourceMode) return;
      ed.focus();
      var action = btn.getAttribute("data-action");
      if (action === "insertTable") {
        var tbl = '<table><thead><tr><th>Item / Particulars</th><th>Details</th><th>Remarks</th></tr></thead>' +
          '<tbody><tr><td>&nbsp;</td><td>&nbsp;</td><td>&nbsp;</td></tr></tbody></table><p><br></p>';
        document.execCommand("insertHTML", false, tbl);
      } else {
        var cmd = btn.getAttribute("data-cmd");
        var val = btn.getAttribute("data-val") || null;
        if (cmd) document.execCommand(cmd, false, val);
      }
      setDirty(true);
      updateWordCount();
      renderChecklist();
    });

    ed.addEventListener("input", function () {
      setDirty(true);
      updateWordCount();
      renderChecklist();
    });
    src.addEventListener("input", function () {
      setDirty(true);
      updateWordCount();
      renderChecklist();
    });
  }

  // ---------------------------------------------------------------------------
  // Purchase Line Items
  // ---------------------------------------------------------------------------
  function recalcLines() {
    var sum = 0;
    for (var i = 0; i < S.lines.length; i++) {
      var lt = num(S.lines[i].qty) * num(S.lines[i].unit_price);
      S.lines[i].total_amount = lt;
      sum += lt;
    }
    var cur = $("dc-currency").value || "BDT";
    $("dc-lines-subtotal").textContent = fmtMoney(sum, cur);

    if ($("dc-auto-sum").checked && S.lines.length > 0) {
      $("dc-amount").value = sum.toFixed(2);
    }
    updateAmountPill();
  }

  function updateAmountPill() {
    var cur = $("dc-currency").value || "BDT";
    var amt = num($("dc-amount").value);
    $("dc-pur-total-pill").textContent = fmtMoney(amt, cur);
  }

  function renderPurchaseLines() {
    var tbody = $("dc-lines-tbody");
    if (!tbody) return;
    if (!S.lines.length) {
      tbody.innerHTML = '<tr><td colspan="6" class="dc-empty-sm">No breakdown lines added yet. Click <strong>Add Line</strong> if you want itemized quantities and prices.</td></tr>';
      recalcLines();
      return;
    }

    var itemOptionsBase = '<option value="">-- Select Item --</option>' + S.items.map(function (it) {
      return '<option value="' + esc(it.item_id) + '">' + esc(it.item_name + " (" + it.item_code + ")") + "</option>";
    }).join("");

    var html = "";
    for (var i = 0; i < S.lines.length; i++) {
      var ln = S.lines[i];
      var canRemove = !ln.purchase_item_id || (isSuperAdmin() && S.status === "DRAFT");
      var lt = num(ln.qty) * num(ln.unit_price);
      html += '<tr data-idx="' + i + '">' +
        '<td><select class="dc-sel dc-ln-item">' + itemOptionsBase + "</select></td>" +
        '<td><input type="text" class="dc-in dc-ln-desc" maxlength="1000" value="' + esc(ln.description || "") + '" placeholder="Specs, model, unit..."></td>' +
        '<td><input type="number" class="dc-in dc-mono dc-ln-qty" min="0.01" step="any" value="' + esc(ln.qty) + '"></td>' +
        '<td><input type="number" class="dc-in dc-mono dc-ln-price" min="0" step="0.01" value="' + esc(ln.unit_price) + '"></td>' +
        '<td class="dc-mono dc-ln-tot" style="text-align:right;font-weight:700;">' + esc(fmtMoney(lt)) + "</td>" +
        '<td style="text-align:center;">' + (canRemove
          ? '<button type="button" class="dc-btn dc-btn-xs dc-btn-rss dc-ln-del" title="Remove line"><span class="fa fa-times"></span></button>'
          : '<span class="dc-help" title="Saved line"><span class="fa fa-lock"></span></span>') + "</td>" +
      "</tr>";
    }
    tbody.innerHTML = html;

    var rows = tbody.querySelectorAll("tr[data-idx]");
    for (var r = 0; r < rows.length; r++) {
      (function (tr, idx) {
        var sel = tr.querySelector(".dc-ln-item");
        if (S.lines[idx].item_id) sel.value = String(S.lines[idx].item_id);

        sel.addEventListener("change", function () {
          S.lines[idx].item_id = this.value ? Number(this.value) : null;
          if (!$("dc-primary-item").value && S.lines[idx].item_id) {
            $("dc-primary-item").value = String(S.lines[idx].item_id);
            scheduleRoutePreview();
          }
          setDirty(true);
        });
        tr.querySelector(".dc-ln-desc").addEventListener("input", function () {
          S.lines[idx].description = this.value;
          setDirty(true);
        });
        tr.querySelector(".dc-ln-qty").addEventListener("input", function () {
          S.lines[idx].qty = num(this.value);
          tr.querySelector(".dc-ln-tot").textContent = fmtMoney(S.lines[idx].qty * num(S.lines[idx].unit_price));
          recalcLines();
          setDirty(true);
          scheduleRoutePreview();
        });
        tr.querySelector(".dc-ln-price").addEventListener("input", function () {
          S.lines[idx].unit_price = num(this.value);
          tr.querySelector(".dc-ln-tot").textContent = fmtMoney(num(S.lines[idx].qty) * S.lines[idx].unit_price);
          recalcLines();
          setDirty(true);
          scheduleRoutePreview();
        });
        var delBtn = tr.querySelector(".dc-ln-del");
        if (delBtn) {
          delBtn.addEventListener("click", function () {
            S.lines.splice(idx, 1);
            setDirty(true);
            renderPurchaseLines();
            scheduleRoutePreview();
          });
        }
      })(rows[r], Number(rows[r].getAttribute("data-idx")));
    }
    recalcLines();
  }

  // ---------------------------------------------------------------------------
  // Attachments (Staged + Committed)
  // ---------------------------------------------------------------------------
  function renderAttachments() {
    var wrap = $("dc-att-list");
    var total = S.stagedAtts.length + S.committedAtts.length;
    $("dc-att-cnt").textContent = total + (total === 1 ? " file" : " files");
    if (!total) {
      wrap.innerHTML = "";
      return;
    }

    var html = "";
    for (var i = 0; i < S.stagedAtts.length; i++) {
      var a = S.stagedAtts[i];
      html += '<div class="dc-att-item">' +
        '<div class="dc-row" style="min-width:0;">' +
          '<span class="fa fa-paperclip" style="color:var(--pr);"></span>' +
          '<div><div class="dc-att-name">' + esc(a.file_name) + '</div>' +
          '<div class="dc-help">' + esc(a.attachment_type) + " &middot; " + esc(fmtBytes(a.file_size)) + ' &middot; <span class="dc-b dc-b-in">Staged for Submit</span></div></div>' +
        "</div>" +
        '<button type="button" class="dc-btn dc-btn-xs dc-btn-rss dc-rm-staged" data-seq="' + esc(a.seq_id) + '"><span class="fa fa-times"></span></button>' +
      "</div>";
    }
    for (var j = 0; j < S.committedAtts.length; j++) {
      var c = S.committedAtts[j];
      var canDel = isSuperAdmin() && S.status === "DRAFT";
      html += '<div class="dc-att-item">' +
        '<div class="dc-row" style="min-width:0;">' +
          '<span class="fa fa-file-o" style="color:var(--em);"></span>' +
          '<div><div class="dc-att-name">' + esc(c.file_name) + '</div>' +
          '<div class="dc-help">' + esc(c.attachment_type) + " &middot; " + esc(fmtBytes(c.file_size)) + ' &middot; <span class="dc-b dc-b-ok">Version ' + esc(c.version_no) + "</span></div></div>" +
        "</div>" +
        (canDel ? '<button type="button" class="dc-btn dc-btn-xs dc-btn-rss dc-rm-committed" data-att="' + esc(c.attachment_id) + '"><span class="fa fa-trash"></span></button>' : "") +
      "</div>";
    }
    wrap.innerHTML = html;

    wrap.querySelectorAll(".dc-rm-staged").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var seq = this.getAttribute("data-seq");
        callAjax(S.cfg.callbacks.removeStagedAttachment, { x01: seq, x02: docKey() })
          .then(function (res) {
            S.stagedAtts = res.staged_attachments || [];
            renderAttachments();
          })
          .catch(function (err) { showAlert("dc-page-alert", "err", err.message); });
      });
    });

    wrap.querySelectorAll(".dc-rm-committed").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var attId = this.getAttribute("data-att");
        if (!window.confirm("Permanently delete this committed attachment?")) return;
        callAjax(S.cfg.callbacks.deleteCommittedAttachment, { x01: attId, x02: S.docId || "" })
          .then(function (res) {
            if (res.document) S.committedAtts = res.document.committed_attachments || [];
            renderAttachments();
          })
          .catch(function (err) { showAlert("dc-page-alert", "err", err.message); });
      });
    });
  }

  function handleFileUploads(files) {
    if (!files || !files.length) return;
    var attType = $("dc-att-type").value || "SUPPORTING";
    var queue = Array.prototype.slice.call(files);

    function nextFile() {
      if (!queue.length) return;
      var file = queue.shift();
      if (file.size > S.maxFileBytes) {
        showAlert("dc-page-alert", "err", 'File "' + file.name + '" exceeds the 10 MB limit.');
        nextFile();
        return;
      }
      var reader = new FileReader();
      reader.onload = function () {
        var result = String(reader.result || "");
        var b64 = result.indexOf(",") >= 0 ? result.split(",")[1] : result;
        callAjax(S.cfg.callbacks.stageAttachment, {
          x01: docKey(),
          payload: {
            doc_key: docKey(),
            file_name: file.name,
            mime_type: file.type || "application/octet-stream",
            attachment_type: attType,
            base64_content: b64
          }
        }).then(function (res) {
          S.stagedAtts = res.staged_attachments || [];
          renderAttachments();
          nextFile();
        }).catch(function (err) {
          showAlert("dc-page-alert", "err", err.message);
          nextFile();
        });
      };
      reader.readAsDataURL(file);
    }
    nextFile();
  }

  // ---------------------------------------------------------------------------
  // Live Route Preview (Reuses PKG_DF_STEP_PREVIEW_API via PREVIEW_ROUTE)
  // ---------------------------------------------------------------------------
  function scheduleRoutePreview() {
    if (S.routeTimer) clearTimeout(S.routeTimer);
    S.routeTimer = setTimeout(runRoutePreview, 350);
  }

  function runRoutePreview() {
    if (!S.typeId) {
      S.routePreview = null;
      $("dc-route-body").innerHTML = '<div class="dc-empty-sm">Select a Document Type to preview the exact approval chain.</div>';
      renderChecklist();
      return;
    }

    S.routeLoading = true;
    $("dc-route-body").innerHTML = '<div class="dc-empty-sm"><span class="fa fa-spinner fa-spin"></span> Evaluating workflow &amp; approvers...</div>';

    var payload = {
      mode: "SYNTHETIC",
      type_id: Number(S.typeId),
      creator_emp_id: S.user ? Number(S.user.emp_id) : null,
      company_id: $("dc-comp").value ? Number($("dc-comp").value) : null,
      unit_id: $("dc-unit").value ? Number($("dc-unit").value) : null,
      location_id: $("dc-loc").value ? Number($("dc-loc").value) : null,
      department_id: $("dc-dept").value ? Number($("dc-dept").value) : null,
      item_id: isPurchase() && $("dc-primary-item").value ? Number($("dc-primary-item").value) : null,
      primary_item_id: isPurchase() && $("dc-primary-item").value ? Number($("dc-primary-item").value) : null,
      total_amount: isPurchase() ? num($("dc-amount").value) : 0
    };

    callAjax(S.cfg.callbacks.previewRoute, { payload: payload })
      .then(function (res) {
        S.routeLoading = false;
        S.routePreview = res;
        renderRoutePreview();
        renderChecklist();
      })
      .catch(function (err) {
        S.routeLoading = false;
        S.routePreview = { ok: false, ready_to_submit: false, workflow_error: err.message };
        renderRoutePreview();
        renderChecklist();
      });
  }

  function renderRoutePreview() {
    var box = $("dc-route-body");
    var r = S.routePreview;
    if (!r) {
      box.innerHTML = '<div class="dc-empty-sm">Select a Document Type to preview the approval route.</div>';
      return;
    }

    var html = '<div class="dc-route-meta">';
    if (r.preview_doc_no) {
      html += '<div><span class="dc-help">Predicted Doc No:</span> <span class="dc-code">' + esc(r.preview_doc_no) + "</span></div>";
    }
    if (r.matched_workflow) {
      html += '<div><span class="dc-help">Workflow:</span> <strong>' + esc(r.matched_workflow.workflow_name) + "</strong> (v" + esc(r.matched_workflow.version_no) + ")</div>";
    } else if (r.workflow_error) {
      html += '<div style="color:var(--rs);font-weight:600;"><span class="fa fa-exclamation-triangle"></span> ' + esc(r.workflow_error) + "</div>";
    }
    if (r.matched_rule) {
      html += '<div><span class="dc-help">Approval Policy:</span> <span class="dc-b dc-b-vi">' + esc(r.matched_rule.rule_name) + "</span></div>";
    }
    html += "</div>";

    var steps = r.steps || [];
    if (!steps.length) {
      html += '<div class="dc-empty-sm">No approval steps matched for the current scope/amount.</div>';
    } else {
      html += '<div class="dc-route-steps">';
      for (var i = 0; i < steps.length; i++) {
        var st = steps[i];
        var cls = "dc-rstep";
        var badge = '<span class="dc-b dc-b-pr">' + esc(st.action_required) + "</span>";
        if (st.eval_status === "ERROR") {
          cls += " err";
          badge = '<span class="dc-b dc-b-er">Missing Actor</span>';
        } else if (st.eval_status === "SKIPPED") {
          cls += " skip";
          badge = '<span class="dc-b dc-b-mu">Skipped</span>';
        } else if (st.is_final_yn === "Y") {
          cls += " final";
          badge = '<span class="dc-b dc-b-ok">Final Approval</span>';
        }

        var actorTxt = st.eval_status === "ERROR"
          ? '<span style="color:var(--rs);">' + esc(st.eval_reason || "Could not resolve actor") + "</span>"
          : (st.resolved_emp_name ? esc(st.resolved_emp_name) + " (" + esc(st.resolved_emp_code) + ")" : esc(st.actor_label));

        if (st.delegated_name) {
          actorTxt += ' <span class="dc-b dc-b-wn">Delegated from ' + esc(st.delegated_name) + "</span>";
        }
        if (st.eval_status === "SKIPPED" && st.eval_reason) {
          actorTxt += ' <span class="dc-help">(' + esc(st.eval_reason) + ")</span>";
        }

        html += '<div class="' + cls + '">' +
          '<div class="dc-rstep-top"><span class="dc-rstep-name">' + esc(st.step_no) + ". " + esc(st.step_name) + "</span>" + badge + "</div>" +
          '<div class="dc-rstep-actor"><span class="fa fa-user-o"></span> ' + actorTxt + "</div>" +
        "</div>";
      }
      html += "</div>";
    }
    box.innerHTML = html;
  }

  // ---------------------------------------------------------------------------
  // Submission Readiness Checklist
  // ---------------------------------------------------------------------------
  function renderChecklist() {
    var pur = isPurchase();
    var bodyTxt = (function () {
      var d = document.createElement("div");
      d.innerHTML = getBodyHtml();
      return (d.textContent || "").trim();
    })();

    var checks = [
      { ok: !!S.typeId, lbl: "Document Type selected" },
      { ok: !!($("dc-subject").value || "").trim(), lbl: "Subject entered" },
      { ok: bodyTxt.length > 0, lbl: "Document narrative written" }
    ];
    if (pur) {
      checks.push({ ok: !!$("dc-primary-item").value, lbl: "Primary procurement item chosen" });
      checks.push({ ok: $("dc-amount").value !== "" && num($("dc-amount").value) >= 0, lbl: "Approx. amount specified" });
    }
    checks.push({
      ok: !!(S.routePreview && S.routePreview.ready_to_submit),
      lbl: S.routeLoading ? "Checking approval route..." : "Approval route resolved with 0 errors"
    });

    $("dc-checklist").innerHTML = checks.map(function (c) {
      return '<div class="dc-chk-item">' +
        '<span class="fa ' + (c.ok ? "fa-check-circle dc-chk-ok" : "fa-circle-o dc-chk-no") + '"></span>' +
        "<span>" + esc(c.lbl) + "</span>" +
      "</div>";
    }).join("");
  }

  // ---------------------------------------------------------------------------
  // Build Payload + Client Validation
  // ---------------------------------------------------------------------------
  function buildPayload(submitComment) {
    var pur = isPurchase();
    var p = {
      document_id: S.docId,
      lock_version: S.lockVersion,
      type_id: S.typeId ? Number(S.typeId) : null,
      subject: ($("dc-subject").value || "").trim(),
      body_clob: getBodyHtml(),
      document_date: $("dc-date").value || (S.boot ? S.boot.today : null),
      priority_code: S.priority,
      confidentiality_level: $("dc-conf").value || "NORMAL",
      company_id: $("dc-comp").value ? Number($("dc-comp").value) : null,
      unit_id: $("dc-unit").value ? Number($("dc-unit").value) : null,
      location_id: $("dc-loc").value ? Number($("dc-loc").value) : null,
      department_id: $("dc-dept").value ? Number($("dc-dept").value) : null,
      currency_code: pur ? ($("dc-currency").value || "BDT") : "BDT",
      total_amount: pur && $("dc-amount").value !== "" ? num($("dc-amount").value) : null
    };
    if (pur) {
      p.purchase = {
        primary_item_id: $("dc-primary-item").value ? Number($("dc-primary-item").value) : null,
        purchase_type: $("dc-pur-type").value || "PRE_PROCUREMENT",
        total_amount: $("dc-amount").value !== "" ? num($("dc-amount").value) : 0,
        purpose: ($("dc-purpose").value || "").trim(),
        required_date: $("dc-req-date").value || null
      };
      p.purchase_items = S.lines.filter(function (ln) { return !!ln.item_id; }).map(function (ln) {
        return {
          purchase_item_id: ln.purchase_item_id || null,
          item_id: Number(ln.item_id),
          description: (ln.description || "").trim(),
          qty: num(ln.qty) || 1,
          unit_price: num(ln.unit_price)
        };
      });
    }
    if (submitComment !== undefined) {
      p.submit_comment = submitComment;
    }
    return p;
  }

  function validateForSave(forSubmit) {
    if (!S.typeId) return "Please select a Document Type.";
    if (!($("dc-subject").value || "").trim()) return "Document Subject is required.";
    if (forSubmit && isPurchase()) {
      if (!$("dc-primary-item").value) return "Primary Item is required for procurement documents before submission.";
      if ($("dc-amount").value === "" || num($("dc-amount").value) < 0) return "A non-negative Approx. Total Amount is required.";
    }
    if (forSubmit && S.routePreview && !S.routePreview.ready_to_submit) {
      return "Approval route has configuration error(s). Please check the Live Approval Route panel before submitting.";
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Load / Reset Document
  // ---------------------------------------------------------------------------
  function applyEmployeeDefaults() {
    if (!S.user) return;
    $("dc-comp").value = S.user.company_id ? String(S.user.company_id) : "";
    $("dc-unit").value = S.user.unit_id ? String(S.user.unit_id) : "";
    $("dc-loc").value = S.user.location_id ? String(S.user.location_id) : "";
    $("dc-dept").value = S.user.department_id ? String(S.user.department_id) : "";
    $("dc-creator-chip").textContent = "Initiator: " + S.user.emp_name + " (" + S.user.emp_code + ")";
  }

  function resetToNewDocument() {
    S.docId = null;
    S.docNo = null;
    S.status = "NEW";
    S.versionNo = 1;
    S.lockVersion = 0;
    S.canDelete = false;
    S.typeId = S.types.length ? Number(S.types[0].type_id) : null;
    S.priority = "NORMAL";
    S.lines = [];
    S.committedAtts = [];
    S.stagedAtts = (S.boot && S.boot.staged_attachments) ? S.boot.staged_attachments : [];

    $("dc-subject").value = "";
    $("dc-date").value = (S.boot && S.boot.today) || "";
    $("dc-conf").value = "NORMAL";
    setPriorityUI("NORMAL");
    applyEmployeeDefaults();
    setBodyHtml("");

    $("dc-primary-item").value = "";
    $("dc-pur-type").value = "PRE_PROCUREMENT";
    $("dc-req-date").value = "";
    $("dc-currency").value = "BDT";
    $("dc-amount").value = "";
    $("dc-auto-sum").checked = true;
    $("dc-purpose").value = "";
    $("dc-return-banner").style.display = "none";

    setDirty(false);
    renderHeaderState();
    renderTypeCards();
    syncPurchaseVisibility();
    renderPurchaseLines();
    renderAttachments();
    scheduleRoutePreview();
    renderChecklist();
  }

  function applyDocument(doc) {
    S.docId = Number(doc.document_id);
    S.docNo = doc.document_no || null;
    S.status = doc.current_status || "DRAFT";
    S.versionNo = Number(doc.version_no || 1);
    S.lockVersion = Number(doc.lock_version || 0);
    S.canDelete = doc.can_delete_yn === "Y";
    S.typeId = Number(doc.type_id);
    S.priority = doc.priority_code || "NORMAL";
    S.lines = doc.purchase_items || [];
    S.committedAtts = doc.committed_attachments || [];
    S.stagedAtts = doc.staged_attachments || [];

    $("dc-subject").value = doc.subject || "";
    $("dc-date").value = doc.document_date || (S.boot ? S.boot.today : "");
    $("dc-conf").value = doc.confidentiality_level || "NORMAL";
    setPriorityUI(S.priority);

    $("dc-comp").value = doc.company_id ? String(doc.company_id) : "";
    $("dc-unit").value = doc.unit_id ? String(doc.unit_id) : "";
    $("dc-loc").value = doc.location_id ? String(doc.location_id) : "";
    $("dc-dept").value = doc.department_id ? String(doc.department_id) : "";
    setBodyHtml(doc.body_clob || "");

    if (doc.purchase) {
      $("dc-primary-item").value = doc.purchase.primary_item_id ? String(doc.purchase.primary_item_id) : "";
      $("dc-pur-type").value = doc.purchase.purchase_type || "PRE_PROCUREMENT";
      $("dc-req-date").value = doc.purchase.required_date || "";
      $("dc-currency").value = doc.purchase.currency_code || doc.currency_code || "BDT";
      $("dc-amount").value = doc.purchase.total_amount !== null && doc.purchase.total_amount !== undefined ? String(doc.purchase.total_amount) : "";
      $("dc-purpose").value = doc.purchase.purpose || "";
      $("dc-auto-sum").checked = S.lines.length > 0;
    } else {
      $("dc-primary-item").value = "";
      $("dc-pur-type").value = "PRE_PROCUREMENT";
      $("dc-req-date").value = "";
      $("dc-currency").value = doc.currency_code || "BDT";
      $("dc-amount").value = doc.total_amount !== null && doc.total_amount !== undefined ? String(doc.total_amount) : "";
      $("dc-purpose").value = "";
    }

    if (S.status === "RETURNED" && doc.return_comment) {
      $("dc-ret-meta").textContent = (doc.returned_by_name ? "Returned by " + doc.returned_by_name : "") +
        (doc.returned_at ? " on " + doc.returned_at : "");
      $("dc-ret-reason").textContent = doc.return_comment;
      $("dc-return-banner").style.display = "flex";
    } else {
      $("dc-return-banner").style.display = "none";
    }

    setDirty(false);
    renderHeaderState();
    renderTypeCards();
    syncPurchaseVisibility();
    renderPurchaseLines();
    renderAttachments();
    scheduleRoutePreview();
    renderChecklist();
  }

  function setPriorityUI(val) {
    S.priority = val;
    document.querySelectorAll("#dc-priority-pills .dc-seg-btn").forEach(function (b) {
      b.classList.toggle("active", b.getAttribute("data-val") === val);
    });
  }

  // ---------------------------------------------------------------------------
  // My Drafts Drawer
  // ---------------------------------------------------------------------------
  function renderDraftsDrawer() {
    $("dc-drafts-cnt").textContent = String(S.drafts.length);
    var q = ($("dc-drw-q").value || "").trim().toLowerCase();
    var rows = S.drafts.filter(function (d) {
      if (S.drwFilter !== "ALL" && d.current_status !== S.drwFilter) return false;
      if (q) {
        var hay = ((d.subject || "") + " " + (d.type_name || "") + " " + (d.document_no || "")).toLowerCase();
        if (hay.indexOf(q) < 0) return false;
      }
      return true;
    });

    var list = $("dc-drw-list");
    if (!rows.length) {
      list.innerHTML = '<div class="dc-empty-sm">No editable drafts or returned documents found.</div>';
      return;
    }

    list.innerHTML = rows.map(function (d) {
      var isCur = S.docId && Number(S.docId) === Number(d.document_id);
      var isRet = d.current_status === "RETURNED";
      return '<div class="dc-draft-item' + (isCur ? " active" : "") + (isRet ? " returned" : "") + '" data-doc-id="' + esc(d.document_id) + '">' +
        '<div class="dc-row" style="justify-content:space-between;margin-bottom:4px;">' +
          '<span class="dc-b ' + (isRet ? "dc-b-wn" : "dc-b-pr") + '">' + esc(d.current_status) + "</span>" +
          '<span class="dc-help">' + esc(d.updated_at || "") + "</span>" +
        "</div>" +
        '<div style="font-weight:700;font-size:13px;">' + esc(d.subject) + "</div>" +
        '<div class="dc-help" style="margin-top:3px;">' + esc(d.type_name) +
          (d.total_amount ? " &middot; " + esc(fmtMoney(d.total_amount, d.currency_code)) : "") + "</div>" +
        (isRet && d.last_return_comment ? '<div class="dc-help" style="color:#9a3412;margin-top:4px;"><span class="fa fa-reply"></span> ' + esc(d.last_return_comment) + "</div>" : "") +
      "</div>";
    }).join("");

    list.querySelectorAll(".dc-draft-item").forEach(function (el) {
      el.addEventListener("click", function () {
        var id = Number(this.getAttribute("data-doc-id"));
        if (S.dirty && !window.confirm("You have unsaved changes. Discard them and open this document?")) return;
        closeOverlays();
        callAjax(S.cfg.callbacks.loadDocument, { x01: id })
          .then(function (res) {
            if (res.document) applyDocument(res.document);
            showAlert("dc-page-alert", "info", "Loaded document #" + id + ".");
          })
          .catch(function (err) { showAlert("dc-page-alert", "err", err.message); });
      });
    });
  }

  function openDraftsDrawer() {
    $("dc-bdp").classList.add("open");
    $("dc-drafts-drw").classList.add("open");
    $("dc-drafts-drw").setAttribute("aria-hidden", "false");
    renderDraftsDrawer();
  }

  function openSubmitModal() {
    var err = validateForSave(true);
    if (err) {
      showAlert("dc-page-alert", "err", err);
      return;
    }
    showAlert("dc-sm-err", "", "");
    var isResub = S.status === "RETURNED";
    var t = selectedType();
    $("dc-sm-title").innerHTML = '<span class="fa fa-paper-plane"></span> ' + (isResub ? "Confirm Resubmission" : "Confirm Document Submission");
    $("dc-sm-comment-lbl").innerHTML = isResub ? 'Resubmission Change Reason <span class="dc-req">*</span>' : "Submission Comment (optional)";
    $("dc-sm-comment").value = "";
    $("dc-sm-confirm").innerHTML = '<span class="fa fa-paper-plane"></span> ' + (isResub ? "Confirm & Resubmit" : "Confirm & Submit");

    var stepCnt = (S.routePreview && S.routePreview.included_count) ? S.routePreview.included_count : 0;
    $("dc-sm-summary").innerHTML =
      '<div><span class="dc-help">Type</span><div><strong>' + esc(t ? t.type_name : "-") + "</strong></div></div>" +
      '<div><span class="dc-help">Priority</span><div><strong>' + esc(S.priority) + "</strong></div></div>" +
      '<div style="grid-column:span 2;"><span class="dc-help">Subject</span><div><strong>' + esc($("dc-subject").value) + "</strong></div></div>" +
      (isPurchase() ? '<div><span class="dc-help">Approx. Amount</span><div><strong>' + esc(fmtMoney($("dc-amount").value, $("dc-currency").value)) + "</strong></div></div>" : "") +
      '<div><span class="dc-help">Attachments / Route Steps</span><div><strong>' + (S.stagedAtts.length + S.committedAtts.length) + " file(s) &middot; " + stepCnt + " step(s)</strong></div></div>";

    $("dc-bdp").classList.add("open");
    $("dc-submit-modal").classList.add("open");
    $("dc-submit-modal").setAttribute("aria-hidden", "false");
  }

  function openCancelModal() {
    if (!S.docId) return;
    showAlert("dc-cm-err", "", "");
    $("dc-cm-reason").value = "";
    $("dc-bdp").classList.add("open");
    $("dc-cancel-modal").classList.add("open");
    $("dc-cancel-modal").setAttribute("aria-hidden", "false");
  }

  function closeOverlays() {
    $("dc-bdp").classList.remove("open");
    $("dc-drafts-drw").classList.remove("open");
    $("dc-drafts-drw").setAttribute("aria-hidden", "true");
    $("dc-submit-modal").classList.remove("open");
    $("dc-submit-modal").setAttribute("aria-hidden", "true");
    $("dc-cancel-modal").classList.remove("open");
    $("dc-cancel-modal").setAttribute("aria-hidden", "true");
  }

  // ---------------------------------------------------------------------------
  // Actions: Save, Submit, Cancel, Delete
  // ---------------------------------------------------------------------------
  function saveDraft() {
    var err = validateForSave(false);
    if (err) {
      showAlert("dc-page-alert", "err", err);
      return;
    }
    setBusy(true);
    callAjax(S.cfg.callbacks.saveDocument, { payload: buildPayload() })
      .then(function (res) {
        setBusy(false);
        if (res.my_drafts) S.drafts = res.my_drafts;
        if (res.document) applyDocument(res.document);
        renderDraftsDrawer();
        showAlert("dc-page-alert", "ok", res.message || "Draft saved.");
      })
      .catch(function (e) {
        setBusy(false);
        showAlert("dc-page-alert", "err", e.message);
      });
  }

  function confirmSubmit() {
    var comment = ($("dc-sm-comment").value || "").trim();
    if (S.status === "RETURNED" && !comment) {
      showAlert("dc-sm-err", "err", "Resubmission change reason is required.");
      return;
    }
    setBusy(true);
    callAjax(S.cfg.callbacks.submitDocument, { payload: buildPayload(comment) })
      .then(function (res) {
        setBusy(false);
        closeOverlays();
        if (res.my_drafts) S.drafts = res.my_drafts;
        setDirty(false);

        var nextMsg = res.next_emp_name ? " Routed to " + res.next_emp_name + " (" + res.next_step_name + ")." : "";
        showAlert("dc-page-alert", "ok", (res.message || "Submitted!") + nextMsg);

        if (res.detail_url) {
          setTimeout(function () { window.location.href = res.detail_url; }, 1200);
        } else {
          resetToNewDocument();
          renderDraftsDrawer();
        }
      })
      .catch(function (e) {
        setBusy(false);
        showAlert("dc-sm-err", "err", e.message);
      });
  }

  function confirmCancelDoc() {
    var reason = ($("dc-cm-reason").value || "").trim();
    if (!reason) {
      showAlert("dc-cm-err", "err", "Cancellation reason is required.");
      return;
    }
    setBusy(true);
    callAjax(S.cfg.callbacks.cancelDocument, { x01: S.docId, x02: reason })
      .then(function (res) {
        setBusy(false);
        closeOverlays();
        if (res.my_drafts) S.drafts = res.my_drafts;
        resetToNewDocument();
        renderDraftsDrawer();
        showAlert("dc-page-alert", "ok", res.message || "Document cancelled.");
      })
      .catch(function (e) {
        setBusy(false);
        showAlert("dc-cm-err", "err", e.message);
      });
  }

  function deleteDraftDoc() {
    if (!S.docId || !isSuperAdmin()) return;
    if (!window.confirm("Super Admin Action: Permanently delete unsubmitted Draft #" + S.docId + "? This cannot be undone.")) return;
    setBusy(true);
    callAjax(S.cfg.callbacks.deleteDraft, { x01: S.docId })
      .then(function (res) {
        setBusy(false);
        if (res.my_drafts) S.drafts = res.my_drafts;
        resetToNewDocument();
        renderDraftsDrawer();
        showAlert("dc-page-alert", "ok", res.message || "Draft deleted permanently.");
      })
      .catch(function (e) {
        setBusy(false);
        showAlert("dc-page-alert", "err", e.message);
      });
  }

  // ---------------------------------------------------------------------------
  // Event Binding & Init
  // ---------------------------------------------------------------------------
  function bindEvents() {
    $("dc-btn-drafts").addEventListener("click", openDraftsDrawer);
    $("dc-drw-close").addEventListener("click", closeOverlays);
    $("dc-bdp").addEventListener("click", closeOverlays);
    $("dc-sm-close").addEventListener("click", closeOverlays);
    $("dc-sm-cancel").addEventListener("click", closeOverlays);
    $("dc-cm-close").addEventListener("click", closeOverlays);
    $("dc-cm-back").addEventListener("click", closeOverlays);

    $("dc-btn-new").addEventListener("click", function () {
      if (S.dirty && !window.confirm("Discard unsaved changes and start a new document?")) return;
      showAlert("dc-page-alert", "", "");
      resetToNewDocument();
    });
    $("dc-btn-save").addEventListener("click", saveDraft);
    $("dc-btn-submit").addEventListener("click", openSubmitModal);
    $("dc-sm-confirm").addEventListener("click", confirmSubmit);
    $("dc-btn-cancel-doc").addEventListener("click", openCancelModal);
    $("dc-cm-confirm").addEventListener("click", confirmCancelDoc);
    $("dc-btn-delete-doc").addEventListener("click", deleteDraftDoc);
    $("dc-btn-sim").addEventListener("click", runRoutePreview);

    document.querySelectorAll("#dc-priority-pills .dc-seg-btn").forEach(function (b) {
      b.addEventListener("click", function () {
        setPriorityUI(this.getAttribute("data-val"));
        setDirty(true);
      });
    });

    ["dc-subject", "dc-date", "dc-conf", "dc-pur-type", "dc-req-date", "dc-purpose"].forEach(function (id) {
      $(id).addEventListener("input", function () { setDirty(true); renderChecklist(); });
    });

    ["dc-comp", "dc-unit", "dc-loc", "dc-dept", "dc-primary-item"].forEach(function (id) {
      $(id).addEventListener("change", function () {
        setDirty(true);
        scheduleRoutePreview();
        renderChecklist();
      });
    });

    $("dc-currency").addEventListener("change", function () {
      setDirty(true);
      recalcLines();
    });

    $("dc-amount").addEventListener("input", function () {
      $("dc-auto-sum").checked = false;
      setDirty(true);
      updateAmountPill();
      scheduleRoutePreview();
      renderChecklist();
    });

    $("dc-auto-sum").addEventListener("change", function () {
      recalcLines();
      scheduleRoutePreview();
    });

    $("dc-btn-add-line").addEventListener("click", function () {
      S.lines.push({
        purchase_item_id: null,
        item_id: $("dc-primary-item").value ? Number($("dc-primary-item").value) : null,
        description: "",
        qty: 1,
        unit_price: 0,
        total_amount: 0
      });
      setDirty(true);
      renderPurchaseLines();
    });

    // Dropzone & File Input
    var dz = $("dc-dropzone");
    var fi = $("dc-file-input");
    $("dc-btn-browse").addEventListener("click", function (e) { e.stopPropagation(); fi.click(); });
    dz.addEventListener("click", function () { fi.click(); });
    fi.addEventListener("change", function () {
      handleFileUploads(this.files);
      this.value = "";
    });
    dz.addEventListener("dragover", function (e) { e.preventDefault(); dz.classList.add("dragover"); });
    dz.addEventListener("dragleave", function () { dz.classList.remove("dragover"); });
    dz.addEventListener("drop", function (e) {
      e.preventDefault();
      dz.classList.remove("dragover");
      handleFileUploads(e.dataTransfer.files);
    });

    // Drawer search & filter pills
    $("dc-drw-q").addEventListener("input", renderDraftsDrawer);
    document.querySelectorAll("#dc-drw-pills .dc-pill").forEach(function (p) {
      p.addEventListener("click", function () {
        S.drwFilter = this.getAttribute("data-f");
        document.querySelectorAll("#dc-drw-pills .dc-pill").forEach(function (x) {
          x.classList.toggle("active", x === p);
        });
        renderDraftsDrawer();
      });
    });

    bindRteToolbar();
  }

  function init(cfg) {
    S.cfg = cfg || { callbacks: {} };
    var el = $("df-dc-init-data");
    if (!el) return;

    try {
      S.boot = JSON.parse(el.textContent || "{}");
    } catch (e) {
      showAlert("dc-page-alert", "err", "Failed to parse Page 120 bootstrap data.");
      return;
    }

    S.user = S.boot.current_user || null;
    S.types = S.boot.document_types || [];
    S.items = S.boot.items || [];
    S.companies = S.boot.companies || [];
    S.branches = S.boot.branches || [];
    S.departments = S.boot.departments || [];
    S.drafts = S.boot.my_drafts || [];
    S.urls = S.boot.urls || {};
    if (S.boot.max_file_bytes) S.maxFileBytes = Number(S.boot.max_file_bytes);

    populateMasterSelects();
    bindEvents();
    renderDraftsDrawer();

    if (S.boot.document) {
      applyDocument(S.boot.document);
    } else {
      resetToNewDocument();
    }
  }

  return { init: init };
})();
