# Modern Workflow Master Page (Page 109) — Modular Architecture Guide

Target: **Oracle APEX 21.2** on **Oracle Database 19c** (`DF_WORKFLOW`, with read-only step & policy visibility from `DF_WORKFLOW_STEP` and `DF_APPROVAL_RULE`).

All layers are strictly separated so each concern can be maintained independently inside APEX Page Designer:

| Layer | File | Where it goes in APEX 21.2 |
|---|---|---|
| **DB View + Pure PL/SQL API** | [`15_workflow_api.sql`](15_workflow_api.sql) | Run once in SQL Workshop / SQLcl (`V_DF_WORKFLOW_ADMIN`, `PKG_DF_WORKFLOW_API` — zero HTML/CSS/JS) |
| **CSS Stylesheet** | [`apex_page_109_workflow/p109_workflow.css`](apex_page_109_workflow/p109_workflow.css) | Static Application Files (`#APP_FILES#p109_workflow.css`) or Page 109 → **CSS → Inline** |
| **HTML (PL/SQL Dynamic Content)** | [`apex_page_109_workflow/p109_workflow_html.sql`](apex_page_109_workflow/p109_workflow_html.sql) | Page 109 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **AJAX Callbacks (PL/SQL)** | [`apex_page_109_workflow/p109_workflow_ajax.sql`](apex_page_109_workflow/p109_workflow_ajax.sql) | Page 109 → Processing → **Ajax Callback** (`LIST_WORKFLOWS`, `GET_WORKFLOW`, `SAVE_WORKFLOW`, `TOGGLE_WORKFLOW_ACTIVE`, `CREATE_NEW_VERSION`) |
| **JS Global Declaration** | [`apex_page_109_workflow/p109_workflow_global.js`](apex_page_109_workflow/p109_workflow_global.js) | **File URLs** (`#APP_FILES#p109_workflow_global.js`) or Page 109 → **JavaScript → Function and Global Variable Declaration** |
| **JS Page Load Init** | [`apex_page_109_workflow/p109_workflow_init.js`](apex_page_109_workflow/p109_workflow_init.js) | Page 109 → **JavaScript → Execute when Page Loads** |

---

## Step 1 — Install the Database View & API Package

Run [`15_workflow_api.sql`](15_workflow_api.sql) in the APEX parsing schema via **SQL Workshop → SQL Scripts** or SQLcl:

```sql
@15_workflow_api.sql
```

Verify compilation:

```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_WORKFLOW_ADMIN', 'PKG_DF_WORKFLOW_API')
 order by object_name, object_type;
```

All three objects (`VIEW`, `PACKAGE`, `PACKAGE BODY`) must show `VALID`.

> **Note:** `PKG_DF_WORKFLOW_API` contains **zero HTML, CSS, or JS** — only validation, JSON data providers, formatting helpers, and atomic transactional DML (`SAVEPOINT` + rollback).

---

## Step 2 — Upload Static CSS & JS Files (Recommended)

In **Shared Components → Static Application Files**, upload:

1. `p109_workflow.css`
2. `p109_workflow_global.js`

*(Alternative without Static Files: paste `p109_workflow.css` into **Page 109 → CSS → Inline** and paste `p109_workflow_global.js` into **Page 109 → JavaScript → Function and Global Variable Declaration**.)*

---

## Step 3 — Configure Page 109 (Workflow Master)

1. **Create Page → Blank Page**:
   - **Page Number:** `109`
   - **Name:** `Workflow Master`
   - **Page Mode:** `Normal`
   - **Navigation Menu:** `Administration → Workflows` (icon `fa-sitemap`)
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#p109_workflow.css` *(or paste into **CSS → Inline**)*
   - **JavaScript → File URLs:** `#APP_FILES#p109_workflow_global.js` *(or paste into **Function and Global Variable Declaration**)*
   - **JavaScript → Execute when Page Loads:** Paste [`apex_page_109_workflow/p109_workflow_init.js`](apex_page_109_workflow/p109_workflow_init.js)
3. **Content Body Region:**
   - **Title:** `Workflow Master`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste [`apex_page_109_workflow/p109_workflow_html.sql`](apex_page_109_workflow/p109_workflow_html.sql)
4. **Processing → Ajax Callbacks** (copy each block from [`apex_page_109_workflow/p109_workflow_ajax.sql`](apex_page_109_workflow/p109_workflow_ajax.sql) and apply Authorization Scheme `WORKFLOW_ADMIN` to all five):
   - `LIST_WORKFLOWS`
   - `GET_WORKFLOW`
   - `SAVE_WORKFLOW`
   - `TOGGLE_WORKFLOW_ACTIVE`
   - `CREATE_NEW_VERSION`

---

## Step 4 — Optional: Connect Dedicated Organization Master Tables

In `PKG_DF_WORKFLOW_API.GET_PAGE_BOOTSTRAP_JSON` inside [`15_workflow_api.sql`](15_workflow_api.sql), the `companies`, `units`, `locations`, and `departments` JSON arrays default to distinct numeric IDs from `V_DF_EMPLOYEE` unioned with existing `DF_WORKFLOW` values. If your schema has dedicated company/branch/location/department master tables, update only those four loops in `15_workflow_api.sql` — no HTML, CSS, or JS changes are required.

---

## Step 5 — Key Features & Verification Checklist

- **KPI Summary Strip:** Live counts for Total Workflows, Current Active, Inactive / Draft, and Document Types Covered.
- **Instant Filtering & Views:** Search by code/name/type/scope/steps, filter by Document Type, Scope (`All`, `Global Only`, `Scoped Only`), Status (`All`, `Current`, `Inactive`, `Future`, `Expired`), and switch between **Cards** and **Table** views.
- **Slide-Over Drawer Editor:** Create and edit `DF_WORKFLOW` records without leaving Page 109, complete with live `0/4`–`4/4` specificity meter, auto-uppercased `WORKFLOW_CODE`, automatic next-version suggestion, and read-only preview of linked `DF_WORKFLOW_STEP` and `DF_APPROVAL_RULE` records.
- **Live Match Simulator:** Click **Test Match** to simulate `PKG_DF_RULE.FIND_WORKFLOW` (Specificity → Priority → Version) for any Document Type, organization scope, and date, highlighting the winning workflow card/row.
- **Safe Versioning & Integrity:**
  - **New Version** clones `DF_WORKFLOW` as `max(version_no) + 1` in inactive draft status along with all `DF_WORKFLOW_STEP` and `DF_WORKFLOW_CONDITION` rows atomically.
  - Once historical documents exist in `DF_DOCUMENT` for a workflow, its Code, Document Type, and Version Number are protected in both the UI and `PKG_DF_WORKFLOW_API`.
  - Overlapping active versions of the same `WORKFLOW_CODE` or ambiguous active workflows with identical Document Type, exact scope, priority, and overlapping dates are rejected cleanly with rollback.
