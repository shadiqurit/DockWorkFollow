# Modern Document Types & Number Formats Page (Page 101) — Modular Architecture Guide

Target: **Oracle APEX 21.2** on **Oracle Database 19c** (`DF_DOCUMENT_TYPE` + `DF_NUMBER_FORMAT`, upgrading the legacy Page 101 Interactive Grid into a combined Split Studio + All Number Formats Directory + Live Document Number Simulator).

All layers are strictly separated so each concern can be maintained independently inside APEX Page Designer:

| Layer | File | Where it goes in APEX 21.2 |
|---|---|---|
| **DB Views + Pure PL/SQL API** | [`19_document_type_api.sql`](19_document_type_api.sql) | Run once in SQL Workshop / SQLcl (`V_DF_DOCUMENT_TYPE_ADMIN`, `V_DF_NUMBER_FORMAT_ADMIN`, `PKG_DF_DOCUMENT_TYPE_API` — zero HTML/CSS/JS) |
| **CSS Stylesheet** | [`apex_page_101_document_types/p101_document_types.css`](apex_page_101_document_types/p101_document_types.css) | Static Application Files (`#APP_FILES#p101_document_types.css`) or Page 101 → **CSS → Inline** |
| **HTML (PL/SQL Dynamic Content)** | [`apex_page_101_document_types/p101_document_types_html.sql`](apex_page_101_document_types/p101_document_types_html.sql) | Page 101 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **AJAX Callbacks (PL/SQL)** | [`apex_page_101_document_types/p101_document_types_ajax.sql`](apex_page_101_document_types/p101_document_types_ajax.sql) | Page 101 → Processing → **Ajax Callback** (6 callbacks below) |
| **JS Global Declaration** | [`apex_page_101_document_types/p101_document_types_global.js`](apex_page_101_document_types/p101_document_types_global.js) | **File URLs** (`#APP_FILES#p101_document_types_global.js`) or Page 101 → **JavaScript → Function and Global Variable Declaration** |
| **JS Page Load Init** | [`apex_page_101_document_types/p101_document_types_init.js`](apex_page_101_document_types/p101_document_types_init.js) | Page 101 → **JavaScript → Execute when Page Loads** |

---

## Step 1 — Install the Database Views & API Package

Run [`19_document_type_api.sql`](19_document_type_api.sql) in the APEX parsing schema via **SQL Workshop → SQL Scripts** or SQLcl:

```sql
@19_document_type_api.sql
```

Verify compilation:

```sql
select object_name, object_type, status
  from user_objects
 where object_name in (
     'V_DF_DOCUMENT_TYPE_ADMIN',
     'V_DF_NUMBER_FORMAT_ADMIN',
     'PKG_DF_DOCUMENT_TYPE_API'
 )
 order by object_name, object_type;
```

All four objects (`V_DF_DOCUMENT_TYPE_ADMIN`, `V_DF_NUMBER_FORMAT_ADMIN`, `PKG_DF_DOCUMENT_TYPE_API` spec + body) must show `VALID`.

> **Note:** `PKG_DF_DOCUMENT_TYPE_API` contains **zero HTML, CSS, or JS** — only server-side validation, number-format preview, JSON providers, and atomic transactional DML (`SAVEPOINT` + rollback).

---

## Step 2 — Upload Static CSS & JS Files (Recommended)

In **Shared Components → Static Application Files**, upload:

1. `p101_document_types.css`
2. `p101_document_types_global.js`

*(Alternative without Static Files: all Page 101 CSS, HTML, and JS files are kept well under APEX 21.2's 32,767-byte inline buffer limit, so you can safely paste `p101_document_types.css` into **Page 101 → CSS → Inline** and `p101_document_types_global.js` into **Page 101 → JavaScript → Function and Global Variable Declaration** without triggering `ORA-06502`.)*

---

## Step 3 — Replace the Existing Interactive Grid on Page 101

Because Page 101 currently uses an Interactive Grid, either clean up the existing Page 101 or recreate it as a Blank Page:

1. **Remove Legacy Interactive Grid Objects on Page 101:**
   - Delete the old **Interactive Grid** region on `DF_DOCUMENT_TYPE` (or set its **Server-side Condition → Type** to `Never` if you want to keep it temporarily as backup).
   - Delete its old **Interactive Grid - Automatic Row Processing (DML)** process under **Processing → Processes**.
   - Keep **Page Number:** `101`, **Name:** `Document Types & Number Formats`, **Page Mode:** `Normal`, and Navigation Menu entry `Administration → Document Types`.
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#p101_document_types.css` *(or paste into **CSS → Inline**)*
   - **JavaScript → File URLs:** `#APP_FILES#p101_document_types_global.js` *(or paste into **Function and Global Variable Declaration**)*
   - **JavaScript → Execute when Page Loads:** Paste [`apex_page_101_document_types/p101_document_types_init.js`](apex_page_101_document_types/p101_document_types_init.js)
3. **Content Body Region:**
   - **Title:** `Document Types and Number Formats`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste [`apex_page_101_document_types/p101_document_types_html.sql`](apex_page_101_document_types/p101_document_types_html.sql)
4. **Processing → Ajax Callbacks** (copy each block from [`apex_page_101_document_types/p101_document_types_ajax.sql`](apex_page_101_document_types/p101_document_types_ajax.sql) and apply Authorization Scheme `WORKFLOW_ADMIN` to all six):
   - `LIST_DOC_TYPES`
   - `SAVE_DOC_TYPE`
   - `TOGGLE_DOC_TYPE_ACTIVE`
   - `SAVE_NUMBER_FORMAT`
   - `TOGGLE_NUMBER_FORMAT_ACTIVE`
   - `PROVISION_DEFAULT_FORMAT`

---

## Step 4 — HR / Organization Master Table Integration

Page 101 automatically loads Companies and Locations from the HRMS reference views defined in [`07_apex_views.sql`](07_apex_views.sql):

- **Companies:** `V_DF_COMPANY` → `COMPANY` (`ID`, `CODE`, `NAME`)
- **Locations / Branches / Depots:** `V_DF_BRANCH_DEPO` → `BRANCH_DEPO` (`ID`, `CODE`, `NAME`, `IS_DEPO`)

When saving a scoped number format, `PKG_DF_DOCUMENT_TYPE_API.SAVE_NUMBER_FORMAT_JSON` resolves canonical `COMPANY_CODE` and `LOCATION_CODE` values automatically so `{COMP}` and `{LOC}` tokens stay consistent with `PKG_DF_DOCUMENT.GENERATE_DOCUMENT_NO`.

---

## Step 5 — Key Features & Verification Checklist

- **Clickable KPI Strip:** Instant counts for **Document Types**, **Procurement Types**, **Active Number Formats**, and **Needs Setup Attention** (click to immediately filter active document types missing either an active Workflow or an active Number Format).
- **Combined Two-Mode Workspace:**
  - **Document Types Studio (Split View):** Searchable catalog (`All`, `Active`, `Procurement`, `Needs Setup`, `Inactive`) paired with a rich detail panel displaying workflow capability tiles (`IS_PURCHASE_YN`, `ALLOW_REVIEW_YN`, `ALLOW_RETURN_YN`, `ALLOW_DISTRIBUTION_YN`), usage counters, readiness alerts, and all `DF_NUMBER_FORMAT` templates & counters for the selected type.
  - **All Number Formats Directory (Cross-Type Table):** Filter every global template and Company/Location serial counter across all document types by search text, type, company, reset cycle (`MONTHLY` / `YEARLY` / `NEVER`), and scope.
- **Auto-Provisioned Number Formats (Fixes the Interactive Grid Gap):**
  - Creating a new Document Type automatically provisions its Global Default Template in `DF_NUMBER_FORMAT` with live preview (`{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}`), so documents of the new type will never fail with `ORA-20019` on submission.
  - Any existing document type missing a global template shows a one-click **Auto-Create Global Template** action.
- **Live Document Number Simulator:**
  - Click **Test Number Format** to simulate `PKG_DF_DOCUMENT.GENERATE_DOCUMENT_NO` for any Document Type, Company, Location, and Submission Date.
  - Shows whether an exact active counter matches or whether the engine will auto-provision a new independent `(Company, Location)` counter from the closest template, with a one-click **Create Explicit Override** button.
- **Data Integrity Guardrails (Enforced Server-Side in PL/SQL):**
  - **Code & Mode Protection:** Once at least one row exists in `DF_DOCUMENT` for a type, `TYPE_CODE` and `IS_PURCHASE_YN` are automatically locked in both UI and `PKG_DF_DOCUMENT_TYPE_API`.
  - **Counter Scope Protection:** Once a `DF_NUMBER_FORMAT` row has issued serial numbers (`LAST_NUMBER > 0`), its `(TYPE_ID, COMPANY_ID, LOCATION_ID)` scope is locked while safe properties remain editable.
  - **Mask Validation:** Every mask must contain `{SEQ}`, and scoped Company/Location overrides must include `{COMP}` or `{LOC}` to guarantee uniqueness on `DF_DOCUMENT_U1`.
  - **No Physical Deletes:** Document types and number formats are deactivated (`ACTIVE_YN = 'N'`) rather than deleted, preserving historical audit integrity.
