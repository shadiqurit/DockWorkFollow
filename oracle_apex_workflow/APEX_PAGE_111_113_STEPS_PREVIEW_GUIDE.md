# Workflow Steps & Conditions (Page 111) + Route Preview & Live Simulator (Page 113)

Target: **Oracle APEX 21.2** on **Oracle Database 19c** (`DF_WORKFLOW_STEP`, `DF_WORKFLOW_CONDITION`, `PKG_DF_RULE`, `PKG_DF_ACTOR`).

All layers are modularly separated for clean maintenance in APEX Page Designer:

| Layer | File | Where it goes in APEX 21.2 |
|---|---|---|
| **DB View + Pure PL/SQL API** | [`16_workflow_steps_preview_api.sql`](16_workflow_steps_preview_api.sql) | Run once in SQL Workshop (`V_DF_WORKFLOW_STEP_ADMIN`, `PKG_DF_STEP_PREVIEW_API` — zero HTML/CSS/JS; also bundled inside `17_deploy_engine_v2.sql`) |
| **Page 111 CSS** | [`apex_page_111_workflow_steps/p111_workflow_steps.css`](apex_page_111_workflow_steps/p111_workflow_steps.css) | Static Application Files (`#APP_FILES#p111_workflow_steps.css`) or Page 111 → **CSS → Inline** |
| **Page 111 HTML** | [`apex_page_111_workflow_steps/p111_workflow_steps_html.sql`](apex_page_111_workflow_steps/p111_workflow_steps_html.sql) | Page 111 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **Page 111 AJAX Callbacks** | [`apex_page_111_workflow_steps/p111_workflow_steps_ajax.sql`](apex_page_111_workflow_steps/p111_workflow_steps_ajax.sql) | Page 111 → Processing → **Ajax Callback** (`GET_WORKFLOW_STEPS`, `SAVE_WORKFLOW_STEPS`, `SEARCH_EMPLOYEES`) |
| **Page 111 JS Global + Init** | `p111_workflow_steps_global.js` + `p111_workflow_steps_init.js` | Static File / **Function and Global Variable Declaration** + **Execute when Page Loads** |
| **Page 113 CSS** | [`apex_page_113_route_preview/p113_route_preview.css`](apex_page_113_route_preview/p113_route_preview.css) | Static Application Files (`#APP_FILES#p113_route_preview.css`) or Page 113 → **CSS → Inline** |
| **Page 113 HTML** | [`apex_page_113_route_preview/p113_route_preview_html.sql`](apex_page_113_route_preview/p113_route_preview_html.sql) | Page 113 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **Page 113 AJAX Callbacks** | [`apex_page_113_route_preview/p113_route_preview_ajax.sql`](apex_page_113_route_preview/p113_route_preview_ajax.sql) | Page 113 → Processing → **Ajax Callback** (`SIMULATE_ROUTE`, `SEARCH_EMPLOYEES`) |
| **Page 113 JS Global + Init** | `p113_route_preview_global.js` + `p113_route_preview_init.js` | Static File / **Function and Global Variable Declaration** + **Execute when Page Loads** |

---

## Step 1 — Install the Database API

Run [`16_workflow_steps_preview_api.sql`](16_workflow_steps_preview_api.sql) in **SQL Workshop → SQL Scripts** (or re-run [`17_deploy_engine_v2.sql`](17_deploy_engine_v2.sql)).

Verify compilation:

```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_WORKFLOW_STEP_ADMIN', 'PKG_DF_STEP_PREVIEW_API')
 order by object_name, object_type;
```

---

## Step 2 — Upload Static Files (Recommended)

In **Shared Components → Static Application Files**, upload:

1. `p111_workflow_steps.css`
2. `p111_workflow_steps_global.js`
3. `p113_route_preview.css`
4. `p113_route_preview_global.js`

---

## Step 3 — Create Page 111 (Workflow Steps & Conditions)

1. **Create Page → Blank Page**:
   - **Page Number:** `111`
   - **Name:** `Workflow Steps & Conditions`
   - **Page Mode:** `Normal`
   - **Navigation Menu:** `Administration → Workflow Steps` (icon `fa-list-ol`)
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#p111_workflow_steps.css`
   - **JavaScript → File URLs:** `#APP_FILES#p111_workflow_steps_global.js`
   - **JavaScript → Execute when Page Loads:** Paste `p111_workflow_steps_init.js`
3. **Content Body Region:**
   - **Title:** `Workflow Steps and Conditions`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste `p111_workflow_steps_html.sql`
4. **Optional Page Item (inside the region):**
   - **Name:** `P111_WORKFLOW_ID` (`Hidden`, Value Protected: `Yes`) — lets Page 109 link directly to a specific workflow.
5. **Processing → Ajax Callbacks** (copy from `p111_workflow_steps_ajax.sql`, Authorization: `WORKFLOW_ADMIN`):
   - `GET_WORKFLOW_STEPS`
   - `SAVE_WORKFLOW_STEPS`
   - `SEARCH_EMPLOYEES`

---

## Step 4 — Create Page 113 (Route Preview & Live Simulator)

1. **Create Page → Blank Page**:
   - **Page Number:** `113`
   - **Name:** `Route Preview & Simulator`
   - **Page Mode:** `Normal`
   - **Navigation Menu:** `Administration → Route Preview` (icon `fa-play-circle`)
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#p113_route_preview.css`
   - **JavaScript → File URLs:** `#APP_FILES#p113_route_preview_global.js`
   - **JavaScript → Execute when Page Loads:** Paste `p113_route_preview_init.js`
3. **Content Body Region:**
   - **Title:** `Route Preview and Live Simulator`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste `p113_route_preview_html.sql`
4. **Processing → Ajax Callbacks** (copy from `p113_route_preview_ajax.sql`, Authorization: `WORKFLOW_ADMIN`):
   - `SIMULATE_ROUTE`
   - `SEARCH_EMPLOYEES`

---

## Step 5 — Quick Verification Checklist

- **Page 111:**
  - Switch between Head Office, Factory, and Global workflows from the top dropdown.
  - Add/reorder steps (`10, 20, 30...`), attach whitelisted conditions (`LOCATION_ID = ...`, `TOTAL_AMOUNT > ...`, `DEPARTMENT_ID IN ...`), and save atomically.
  - Verify step-number collision warning if a fixed step tries to reuse a reserved Approval Policy tier number (`40, 50, 60, 70`).
- **Page 113:**
  - In **What-If Scenario**, pick **Procurement Note**, choose any applicant, toggle **Location** between Head Office and Factory, select a Primary Item, and click the preset amounts (`8,000`, `35,000`, `150,000`, `350,000`, `750,000`).
  - Confirm matched workflow, matched approval policy, resolved employee names, delegation badges, preview Document Number (`{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}`), skipped reasons, and direct **Fix on Page 105 / 103** buttons for any missing setup.
  - Switch to **Saved Draft** mode to inspect any real saved draft before submission.
