# Modern Items & Item Experts Page (Page 103) — Modular Architecture Guide

Target: **Oracle APEX 21.2** on **Oracle Database 19c** (`DF_ITEM` + `DF_ITEM_EXPERT`, replacing separate legacy Pages 102 and 103 with a single combined Split Studio + Cross-Item Directory on **Page 103**, matching Page 113's direct fix link).

All layers are strictly separated so each concern can be maintained independently inside APEX Page Designer:

| Layer | File | Where it goes in APEX 21.2 |
|---|---|---|
| **DB Views + Pure PL/SQL API** | [`18_item_expert_api.sql`](18_item_expert_api.sql) | Run once in SQL Workshop / SQLcl (`V_DF_ITEM_ADMIN`, `V_DF_ITEM_EXPERT_ADMIN`, `PKG_DF_ITEM_EXPERT_API` — zero HTML/CSS/JS) |
| **CSS Stylesheet** | [`apex_page_103_items_experts/p103_items_experts.css`](apex_page_103_items_experts/p103_items_experts.css) | Static Application Files (`#APP_FILES#p103_items_experts.css`) or Page 103 → **CSS → Inline** |
| **HTML (PL/SQL Dynamic Content)** | [`apex_page_103_items_experts/p103_items_experts_html.sql`](apex_page_103_items_experts/p103_items_experts_html.sql) | Page 103 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **AJAX Callbacks (PL/SQL)** | [`apex_page_103_items_experts/p103_items_experts_ajax.sql`](apex_page_103_items_experts/p103_items_experts_ajax.sql) | Page 103 → Processing → **Ajax Callback** (7 callbacks below) |
| **JS Global Declaration** | [`apex_page_103_items_experts/p103_items_experts_global.js`](apex_page_103_items_experts/p103_items_experts_global.js) | **File URLs** (`#APP_FILES#p103_items_experts_global.js`) or Page 103 → **JavaScript → Function and Global Variable Declaration** |
| **JS Page Load Init** | [`apex_page_103_items_experts/p103_items_experts_init.js`](apex_page_103_items_experts/p103_items_experts_init.js) | Page 103 → **JavaScript → Execute when Page Loads** |

---

## Step 1 — Install the Database Views & API Package

Run [`18_item_expert_api.sql`](18_item_expert_api.sql) in the APEX parsing schema via **SQL Workshop → SQL Scripts** or SQLcl:

```sql
@18_item_expert_api.sql
```

Verify compilation:

```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_ITEM_ADMIN', 'V_DF_ITEM_EXPERT_ADMIN', 'PKG_DF_ITEM_EXPERT_API')
 order by object_name, object_type;
```

All four objects (`V_DF_ITEM_ADMIN`, `V_DF_ITEM_EXPERT_ADMIN`, `PKG_DF_ITEM_EXPERT_API` spec + body) must show `VALID`.

> **Note:** `PKG_DF_ITEM_EXPERT_API` contains **zero HTML, CSS, or JS** — only fast single-pass LOVs, server-side validation, JSON providers, and atomic transactional DML (`SAVEPOINT` + rollback).

---

## Step 2 — Upload Static CSS & JS Files (Recommended)

In **Shared Components → Static Application Files**, upload:

1. `p103_items_experts.css`
2. `p103_items_experts_global.js`

*(Alternative without Static Files: paste `p103_items_experts.css` into **Page 103 → CSS → Inline** and paste `p103_items_experts_global.js` into **Page 103 → JavaScript → Function and Global Variable Declaration**.)*

---

## Step 3 — Configure Page 103 (Items & Item Experts)

1. **Create Page → Blank Page** *(or replace existing Page 103)*:
   - **Page Number:** `103`
   - **Name:** `Items & Item Experts`
   - **Page Mode:** `Normal`
   - **Navigation Menu:** `Administration → Items and Experts` (icon `fa-cubes`)
2. **Page-Level Settings:**
   - **Security → Authorization Scheme:** `WORKFLOW_ADMIN`
   - **CSS → File URLs:** `#APP_FILES#p103_items_experts.css` *(or paste into **CSS → Inline**)*
   - **JavaScript → File URLs:** `#APP_FILES#p103_items_experts_global.js` *(or paste into **Function and Global Variable Declaration**)*
   - **JavaScript → Execute when Page Loads:** Paste [`apex_page_103_items_experts/p103_items_experts_init.js`](apex_page_103_items_experts/p103_items_experts_init.js)
3. **Content Body Region:**
   - **Title:** `Items and Item Experts`
   - **Type:** `PL/SQL Dynamic Content`
   - **Template:** `Blank with Attributes`
   - **PL/SQL Code:** Paste [`apex_page_103_items_experts/p103_items_experts_html.sql`](apex_page_103_items_experts/p103_items_experts_html.sql)
4. **Processing → Ajax Callbacks** (copy each block from [`apex_page_103_items_experts/p103_items_experts_ajax.sql`](apex_page_103_items_experts/p103_items_experts_ajax.sql) and apply Authorization Scheme `WORKFLOW_ADMIN` to all seven):
   - `LIST_ITEMS_EXPERTS`
   - `SAVE_ITEM`
   - `TOGGLE_ITEM_ACTIVE`
   - `SAVE_ITEM_EXPERT`
   - `TOGGLE_EXPERT_ACTIVE`
   - `PROMOTE_EXPERT_PRIMARY`
   - `SEARCH_EMPLOYEES`

---

## Step 4 — HR / Organization Master Table Integration

Page 103 automatically reads real organization names, codes, and employee designations directly from the HRMS reference views defined in [`07_apex_views.sql`](07_apex_views.sql):

- **Companies:** `V_DF_COMPANY` → `COMPANY` (`ID`, `CODE`, `NAME`)
- **Units / Branches & Locations / Depots:** `V_DF_BRANCH_DEPO` → `BRANCH_DEPO` (`ID`, `CODE`, `NAME`, `IS_DEPO`)
- **Departments:** `V_DF_DEPARTMENT` → `DEPARTMENTS` (`ID`, `DEPT_NAME`, `COM_ID`)
- **Employee Designations:** `DESIGNATIONS` (`ID`, `CODE`, `DESIGNATION`) joined in `V_DF_ITEM_EXPERT_ADMIN` and `SEARCH_EMPLOYEES`

---

## Step 5 — Key Features & Verification Checklist

- **Clickable KPI Strip:** Instant counts for **Procurement Items**, **Active Experts**, **Uncovered Active Items** (click to immediately filter active items missing an expert), and **Inactive / Scheduled / Expired** assignments.
- **Combined Two-Mode Workspace:**
  - **Items & Experts Studio (Split View):** Left searchable item catalog (`All`, `Active`, `No Expert`, `Inactive`, Category filter, searches across item fields *and* assigned expert names/IDs) paired with a right detail panel showing ranked Primary & Backup experts in exact runtime order.
  - **All Experts Directory (Cross-Item Table):** Filter every assignment across all items by employee, item, location, Primary/Backup tier, and status — ideal when reassigning an employee who changes roles or leaves.
- **Live Item Expert Resolution Simulator:** Click **Test Expert Match** to simulate `PKG_DF_ACTOR.GET_ITEM_EXPERT` (`Specificity 0..3 → Primary Y/N → Priority ASC → Effective From DESC → ID`) for any Item, Company, Unit, Location, and date. If no expert matches, click **Assign Expert for This Scope** to prefill Drawer B directly.
- **Slide-Over Drawers with Guardrails:**
  - **Item Drawer (`DF_ITEM`):** Auto-uppercases `ITEM_CODE`, protects `ITEM_CODE` once procurement records reference the item, and syncs category/org code labels automatically.
  - **Expert Drawer (`DF_ITEM_EXPERT`):** Debounced active HR employee search (`SEARCH_EMPLOYEES`), one-click **Use Employee Scope**, live `0/3`–`3/3` specificity meter, one-click **Clone** and **Set Primary** (atomically demoting a conflicting same-scope primary), and server-side prevention of duplicate or ambiguous ties.
