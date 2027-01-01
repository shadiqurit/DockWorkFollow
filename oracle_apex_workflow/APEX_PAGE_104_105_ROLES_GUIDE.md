# Modern Roles & Role Assignments Pages (104 & 105) — Modular Architecture Guide

Target: **Oracle APEX 21.2** on **Oracle Database 19c** (`DF_ROLE`, `DF_ROLE_ASSIGNMENT`, and existing view `V_DF_ROLE_ASSIGNMENT_ADMIN`).

All UI files are kept **compact and well below APEX 21.2's 32,767-byte inline limit**, so they work cleanly whether uploaded as **Static Application Files** (recommended) or pasted **Inline** into Page Designer.

| Layer | File | Where it goes in APEX 21.2 |
|---|---|---|
| **DB View + Pure PL/SQL API** | [`20_role_assignment_api.sql`](20_role_assignment_api.sql) | Run once in SQL Workshop / SQLcl (`V_DF_ROLE_ADMIN`, `PKG_DF_ROLE_API` — uses existing `V_DF_ROLE_ASSIGNMENT_ADMIN`) |
| **Shared CSS** | [`apex_pages_104_105_roles/roles_studio.css`](apex_pages_104_105_roles/roles_studio.css) | Static Application Files (`#APP_FILES#roles_studio.css`) or **CSS → Inline** on Pages 104 & 105 |
| **Page 104 HTML** | [`apex_pages_104_105_roles/p104_roles_html.sql`](apex_pages_104_105_roles/p104_roles_html.sql) | Page 104 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **Page 104 AJAX (3)** | [`apex_pages_104_105_roles/p104_roles_ajax.sql`](apex_pages_104_105_roles/p104_roles_ajax.sql) | Page 104 → Processing → **Ajax Callback** (`LIST_ROLES`, `SAVE_ROLE`, `TOGGLE_ROLE_ACTIVE`) |
| **Page 104 JS** | [`apex_pages_104_105_roles/p104_roles_global.js`](apex_pages_104_105_roles/p104_roles_global.js) / [`p104_roles_init.js`](apex_pages_104_105_roles/p104_roles_init.js) | Global JS (`File URLs` or `Function and Global Variable Declaration`) + Init (`Execute when Page Loads`) |
| **Page 105 HTML** | [`apex_pages_104_105_roles/p105_role_assignments_html.sql`](apex_pages_104_105_roles/p105_role_assignments_html.sql) | Page 105 → Region (`PL/SQL Dynamic Content`, Template: `Blank with Attributes`) |
| **Page 105 AJAX (4)** | [`apex_pages_104_105_roles/p105_role_assignments_ajax.sql`](apex_pages_104_105_roles/p105_role_assignments_ajax.sql) | Page 105 → Processing → **Ajax Callback** (`LIST_ROLE_ASSIGNMENTS`, `SAVE_ROLE_ASSIGNMENT`, `TOGGLE_ASSIGNMENT_ACTIVE`, `SEARCH_EMPLOYEES`) |
| **Page 105 JS** | [`apex_pages_104_105_roles/p105_role_assignments_global.js`](apex_pages_104_105_roles/p105_role_assignments_global.js) / [`p105_role_assignments_init.js`](apex_pages_104_105_roles/p105_role_assignments_init.js) | Global JS (`File URLs` or `Function and Global Variable Declaration`) + Init (`Execute when Page Loads`) |

---

## Step 1 — Install the Database View & API Package

Run [`20_role_assignment_api.sql`](20_role_assignment_api.sql) in **SQL Workshop → SQL Scripts** or SQLcl *(requires `V_DF_ROLE_ASSIGNMENT_ADMIN` from `07_apex_views.sql` / `df_role_assignment.sql`)*:

```sql
@20_role_assignment_api.sql
```

Verify compilation:

```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_ROLE_ADMIN', 'V_DF_ROLE_ASSIGNMENT_ADMIN', 'PKG_DF_ROLE_API')
 order by object_name, object_type;
```

---

## Step 2 — Upload Static Files (Recommended)

In **Shared Components → Static Application Files**, upload:

1. `roles_studio.css`
2. `p104_roles_global.js`
3. `p105_role_assignments_global.js`

*(Alternatively, paste directly into Page **CSS → Inline** and **JavaScript → Function and Global Variable Declaration** — all files are compact and safely under APEX 21.2's 32 KB limit.)*

---

## Step 3 — Configure Page 104 (Workflow Roles Master)

1. **Create / Replace Page 104** (Normal page, Authorization Scheme: `WORKFLOW_ADMIN`; remove any legacy Interactive Grid region + DML process).
2. **CSS → File URLs:** `#APP_FILES#roles_studio.css` *(or paste into **CSS → Inline**)*.
3. **JavaScript → File URLs:** `#APP_FILES#p104_roles_global.js` *(or paste into **Function and Global Variable Declaration**)*.
4. **JavaScript → Execute when Page Loads:** Paste [`p104_roles_init.js`](apex_pages_104_105_roles/p104_roles_init.js).
5. **Content Body Region:** Type `PL/SQL Dynamic Content`, Template `Blank with Attributes`, Source = [`p104_roles_html.sql`](apex_pages_104_105_roles/p104_roles_html.sql).
6. **Processing → Ajax Callbacks** (Authorization: `WORKFLOW_ADMIN`, from [`p104_roles_ajax.sql`](apex_pages_104_105_roles/p104_roles_ajax.sql)):
   - `LIST_ROLES`
   - `SAVE_ROLE`
   - `TOGGLE_ROLE_ACTIVE`

---

## Step 4 — Configure Page 105 (Role Assignments)

1. **Create / Replace Page 105** (Normal page, Authorization Scheme: `WORKFLOW_ADMIN`; remove any legacy Faceted Search / Report region — Page 107 modal is no longer needed because the slide-over drawer lives right on Page 105).
2. **CSS → File URLs:** `#APP_FILES#roles_studio.css` *(or paste into **CSS → Inline**)*.
3. **JavaScript → File URLs:** `#APP_FILES#p105_role_assignments_global.js` *(or paste into **Function and Global Variable Declaration**)*.
4. **JavaScript → Execute when Page Loads:** Paste [`p105_role_assignments_init.js`](apex_pages_104_105_roles/p105_role_assignments_init.js).
5. **Content Body Region:** Type `PL/SQL Dynamic Content`, Template `Blank with Attributes`, Source = [`p105_role_assignments_html.sql`](apex_pages_104_105_roles/p105_role_assignments_html.sql).
6. **Processing → Ajax Callbacks** (Authorization: `WORKFLOW_ADMIN`, from [`p105_role_assignments_ajax.sql`](apex_pages_104_105_roles/p105_role_assignments_ajax.sql)):
   - `LIST_ROLE_ASSIGNMENTS`
   - `SAVE_ROLE_ASSIGNMENT`
   - `TOGGLE_ASSIGNMENT_ACTIVE`
   - `SEARCH_EMPLOYEES`

---

## Step 5 — Key Features & Verification Checklist

- **Page 104 (Roles Master):**
  - Clickable KPI strip (**Total Roles**, **Covered**, **Unassigned Active**, **Active Assignments**).
  - Automatic `ROLE_CODE` protection for system roles (`DEPT_HEAD`, `CONCERNED_ED`) and any role already referenced by assignments, workflow steps, approval ladders, or historical routes.
  - One-click **Assignees** link on every role row opens Page 105 pre-filtered to that role (`#role=<ROLE_ID>`).
- **Page 105 (Role Assignments):**
  - Clickable KPI strip including **Unassigned Roles** (quick-assign pill bar) and **HR Inactive Alerts** (highlights current assignments whose employee is no longer active in `EMPLOYEES`).
  - **Live Role Resolver (`Test Role Match`):** Simulates `PKG_DF_ACTOR.GET_ROLE_EMPLOYEE` (`Specificity 0..4 DESC → Priority ASC → Effective From DESC → Assignment ID`) for any Role, Company, Unit, Location, Department, and date, with a one-click **Assign for This Scope** button when unmatched.
  - **Slide-Over Assignment Drawer:** Debounced active HR employee search (`SEARCH_EMPLOYEES`), one-click **Use Emp Scope** (auto-fills Company/Unit/Location/Department from HR), live `0/4`–`4/4` specificity meter, one-click **Clone**, and server-side guards against duplicate employee assignments and ambiguous same-scope priority ties.
