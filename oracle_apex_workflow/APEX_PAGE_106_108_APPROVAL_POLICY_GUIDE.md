# Modern Approval Policy Pages (106 & 108) — Modular Architecture Guide

Target: **Oracle APEX 21.2** on **Oracle Database 19c** (`DF_APPROVAL_RULE` + `DF_APPROVAL_RULE_STEP`).

All concerns are cleanly separated for easy maintenance in APEX Page Designer:

| Layer | File | Where it goes in APEX 21.2 |
|---|---|---|
| **DB View + Pure API Package** | [`14_approval_rule_api.sql`](14_approval_rule_api.sql) | Run once in SQL Workshop / SQLcl (`V_DF_APPROVAL_RULE_ADMIN`, `PKG_DF_APPROVAL_RULE_API` — zero HTML/CSS/JS) |
| **Shared CSS** | [`apex_pages_106_108_approval_policy/approval_policy.css`](apex_pages_106_108_approval_policy/approval_policy.css) | Static Application Files (`#APP_FILES#approval_policy.css`) or Page → **CSS → Inline** |
| **Page 106 HTML (Dynamic Content)** | [`apex_pages_106_108_approval_policy/p106_approval_policy_list_html.sql`](apex_pages_106_108_approval_policy/p106_approval_policy_list_html.sql) | Page 106 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **Page 106 AJAX Callbacks** | [`apex_pages_106_108_approval_policy/p106_approval_policy_list_ajax.sql`](apex_pages_106_108_approval_policy/p106_approval_policy_list_ajax.sql) | Page 106 → Processing → **Ajax Callback** (`TOGGLE_RULE_ACTIVE`, `CLONE_RULE`) |
| **Page 106 JavaScript** | [`apex_pages_106_108_approval_policy/p106_approval_policy_list.js`](apex_pages_106_108_approval_policy/p106_approval_policy_list.js) | **File URLs** (`#APP_FILES#p106_approval_policy_list.js`) or **Function and Global Variable Declaration**, then call `DFApprovalPolicyList.init();` in **Execute when Page Loads** |
| **Page 108 HTML (Dynamic Content)** | [`apex_pages_106_108_approval_policy/p108_approval_policy_entry_html.sql`](apex_pages_106_108_approval_policy/p108_approval_policy_entry_html.sql) | Page 108 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **Page 108 AJAX Callbacks** | [`apex_pages_106_108_approval_policy/p108_approval_policy_entry_ajax.sql`](apex_pages_106_108_approval_policy/p108_approval_policy_entry_ajax.sql) | Page 108 → Processing → **Ajax Callback** (`SAVE_POLICY`, `SEARCH_EMPLOYEES`, `GET_WORKFLOW_CONTEXT`) |
| **Page 108 JavaScript** | [`apex_pages_106_108_approval_policy/p108_approval_policy_entry.js`](apex_pages_106_108_approval_policy/p108_approval_policy_entry.js) | **File URLs** (`#APP_FILES#p108_approval_policy_entry.js`) or **Function and Global Variable Declaration**, then call `DFApprovalPolicyEditor.init();` in **Execute when Page Loads** |

---

## Step 1 — Install the Database View & API Package

Run [`14_approval_rule_api.sql`](14_approval_rule_api.sql) in the APEX parsing schema via **SQL Workshop → SQL Scripts** or SQLcl:

```sql
@14_approval_rule_api.sql
```

Verify compilation:

```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_APPROVAL_RULE_ADMIN', 'PKG_DF_APPROVAL_RULE_API')
 order by object_name, object_type;
```

All three objects (`VIEW`, `PACKAGE`, `PACKAGE BODY`) must show `VALID`.

> **Note:** `PKG_DF_APPROVAL_RULE_API` contains **zero HTML, CSS, or JS** — only validation, JSON data providers, formatting helpers, and atomic transactional DML (`SAVEPOINT` + rollback).

---

## Step 2 — Upload Static CSS & JS Files (Recommended)

In **Shared Components → Static Application Files**, upload:

1. `approval_policy.css`
2. `p106_approval_policy_list.js`
3. `p108_approval_policy_entry.js`

*(Alternative: paste `approval_policy.css` into **Page → CSS → Inline**, paste `p106_approval_policy_list.js` / `p108_approval_policy_entry.js` into **Page → JavaScript → Function and Global Variable Declaration**, and call `DFApprovalPolicyList.init();` / `DFApprovalPolicyEditor.init();` in **Execute when Page Loads**.)*

---

## Step 3 — Configure Page 106 (Approval Policies List)

1. **Create Page → Blank Page**:
   - **Page Number:** `106`
   - **Name:** `Approval Policies`
   - **Page Mode:** `Normal`
   - **Navigation Menu:** `Administration → Approval Policy` (icon `fa-shield`)
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#approval_policy.css`
   - **JavaScript → File URLs:** `#APP_FILES#p106_approval_policy_list.js` *(or paste file into **Function and Global Variable Declaration**)*
   - **JavaScript → Execute when Page Loads:** `DFApprovalPolicyList.init();`
3. **Content Body Region:**
   - **Title:** `Approval Policies`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste [`apex_pages_106_108_approval_policy/p106_approval_policy_list_html.sql`](apex_pages_106_108_approval_policy/p106_approval_policy_list_html.sql)
4. **Processing → Ajax Callbacks** (copy each block from [`apex_pages_106_108_approval_policy/p106_approval_policy_list_ajax.sql`](apex_pages_106_108_approval_policy/p106_approval_policy_list_ajax.sql)):
   - `TOGGLE_RULE_ACTIVE` (Authorization: `WORKFLOW_ADMIN`)
   - `CLONE_RULE` (Authorization: `WORKFLOW_ADMIN`)

---

## Step 4 — Configure Page 108 (Approval Policy Studio / Entry)

1. **Create Page → Blank Page**:
   - **Page Number:** `108`
   - **Name:** `Approval Policy Editor`
   - **Page Mode:** `Normal` (not Modal — ladder builder + route simulator need horizontal space)
   - **Navigation Menu:** None (reached via Page 106 Create / Edit / Clone)
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#approval_policy.css`
   - **JavaScript → File URLs:** `#APP_FILES#p108_approval_policy_entry.js` *(or paste file into **Function and Global Variable Declaration**)*
   - **JavaScript → Execute when Page Loads:** `DFApprovalPolicyEditor.init();`
3. **Content Body Region:**
   - **Title:** `Approval Policy Studio`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste [`apex_pages_106_108_approval_policy/p108_approval_policy_entry_html.sql`](apex_pages_106_108_approval_policy/p108_approval_policy_entry_html.sql)
4. **Page Item (inside the region):**
   - **Name:** `P108_RULE_ID`
   - **Type:** `Hidden`
   - **Value Protected:** `Yes`
   - **Security → Session State Protection:** `Checksum Required - Session Level`
5. **Processing → Ajax Callbacks** (copy each block from [`apex_pages_106_108_approval_policy/p108_approval_policy_entry_ajax.sql`](apex_pages_106_108_approval_policy/p108_approval_policy_entry_ajax.sql)):
   - `SAVE_POLICY` (Authorization: `WORKFLOW_ADMIN`)
   - `SEARCH_EMPLOYEES` (Authorization: `WORKFLOW_ADMIN`)
   - `GET_WORKFLOW_CONTEXT` (Authorization: `WORKFLOW_ADMIN`)

---

## Step 5 — Optional: Hook Up Real Organization Master Tables

In `PKG_DF_APPROVAL_RULE_API.GET_EDITOR_BOOTSTRAP_JSON`, the `companies`, `units`, and `locations` JSON arrays default to distinct numeric IDs from `V_DF_EMPLOYEE`. If your schema has dedicated company/branch/location master tables, update only those three short loops in [`14_approval_rule_api.sql`](14_approval_rule_api.sql) — no HTML, CSS, or JS changes are needed.

---

## Step 6 — Verification Checklist

- **Page 106:** KPI strip, instant search, Document Type dropdown, Status pills (`All`, `Current`, `Inactive`, `Future`, `Expired`), Cards/Table toggle, Clone, and Activate/Deactivate all work cleanly.
- **Page 108:** Editing the seeded `Default Procurement Cumulative Authority` loads Document Type, Workflow, Fixed Steps (`10`, `20`, `30`), and the 5-tier ladder (`40`–`80`).
- **Live Simulator:** Test `10000`, `10001`, `30000`, `45000`, `50001`, `100000`, `150000` and verify cumulative cutoff behavior before saving.
- **Server Validations:** Decreasing ceilings, middle Unlimited rows, step-number collisions with fixed workflow steps, active empty ladders, and overlapping active rules with identical scopes are rejected cleanly with rollback.
- **Security:** Non-admin users cannot access Page 106, Page 108, or any AJAX callback directly.
