# Page 114 — Authority Delegations Setup Guide (Oracle APEX 21.2)

Modern, dynamic HTML/CSS/JS + AJAX management console for **`DF_DELEGATION`** — configures temporary acting delegates during leave or travel, integrated directly with `PKG_DF_ACTOR.APPLY_DELEGATION`.

---

## 1. Database Prerequisite

Upload and run **`26_delegation_api.sql`** in **APEX SQL Workshop → SQL Scripts** (or SQLcl / SQL\*Plus).

Objects created:
- `V_DF_DELEGATION_ADMIN` — Enriched delegation view with From/To employee details, role scope, effective status (`CURRENT` / `UPCOMING` / `EXPIRED` / `INACTIVE`), route usage count, and `can_delete_yn`.
- `PKG_DF_DELEGATION_API` — Validation (active employees, no self-delegation, no overlapping active delegations for the same employee + role scope, no circular `A → B` & `B → A` overlap), JSON providers, atomic save, toggle active, and Super Admin physical delete.

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_DELEGATION_ADMIN', 'PKG_DF_DELEGATION_API');
```

---

## 2. Create Page 114 in APEX

1. **Create Page → Blank Page**
   - Page Number: `114`
   - Name: `Authority Delegations`
   - Page Mode: `Normal`
   - Authorization Scheme: `WORKFLOW_ADMIN`

---

## 3. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `Authority Delegations`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_114_delegations/p114_delegations_html.sql`**

---

## 4. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_114_delegations/p114_delegations.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_114_delegations/p114_delegations_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_114_delegations/p114_delegations_init.js`**

---

## 5. Create the 5 AJAX Callbacks

Under **Processing → Ajax Callback**, create these 5 processes from **`apex_page_114_delegations/p114_delegations_ajax.sql`** (Authorization Scheme: `WORKFLOW_ADMIN` on all 5):

1. `LIST_DELEGATIONS`
2. `SAVE_DELEGATION`
3. `TOGGLE_DELEGATION_ACTIVE`
4. `DELETE_DELEGATION` *(Super Admin + zero delegated route transactions only)*
5. `SEARCH_EMPLOYEES`

---

## 6. Key Features Included

- **4 Clickable KPI Cards**: Total Delegations, Active Today, Upcoming, and Expired/Inactive.
- **Instant Employee Autocomplete**: Both **Delegator (From)** and **Acting Delegate (To)** pickers show active employees on focus and filter live as you type.
- **Quick Duration Presets**: One-click `3d`, `7d`, `14d`, `30d` end-date helpers.
- **Overlap & Circularity Protection**: Blocks overlapping active delegations for the same employee + role scope and prevents circular `A ↔ B` delegation loops.
- **Super Admin Delete Guard**: Only Super Admin (`USER_GRP = 1`) sees the delete icon, and only when zero `DF_DOCUMENT_ROUTE` rows were delegated through it.
