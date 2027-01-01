# Page 133 — Document List & Live Tracking Studio Setup Guide (Oracle APEX 21.2)

Modern, dynamic HTML/CSS/JS + AJAX document list and live tracking workspace showing every document's current status, where it is pending/waiting, who holds it, waiting duration, route progress, and full activity timeline.

---

## 1. Database Prerequisite

Upload and run **`23_document_tracking_api.sql`** in **APEX SQL Workshop → SQL Scripts** (or SQLcl / SQL\*Plus).

Objects created:
- `V_DF_TRACKING_LIST` — Security-scoped view of documents visible to the logged-in user (creator, past/present task assignee, distributed recipient, or all documents for Super Admin), enriched with current step, holder, active reviewer, step progress, and waiting hours.
- `PKG_DF_TRACKING_API` — Bootstrap JSON, filtered AJAX list refresh, and single-document deep tracking (route steps, timeline, purchase info, attachments, body preview).

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_TRACKING_LIST', 'PKG_DF_TRACKING_API');
```

---

## 2. Create Page 133 in APEX

1. **Create Page → Blank Page**
   - Page Number: `133`
   - Name: `Document List & Tracking`
   - Page Mode: `Normal`
   - Authorization Scheme: `MAPPED_EMPLOYEE`

---

## 3. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `Document Tracking Studio`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_133_document_tracking/p133_document_tracking_html.sql`**

---

## 4. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_133_document_tracking/p133_document_tracking.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_133_document_tracking/p133_document_tracking_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_133_document_tracking/p133_document_tracking_init.js`**

---

## 5. Create the 2 AJAX Callbacks

Under **Processing → Ajax Callback**, create the following 2 processes from **`apex_page_133_document_tracking/p133_document_tracking_ajax.sql`** (Authorization Scheme: `MAPPED_EMPLOYEE` on both):

1. `LIST_TRACKING`
2. `GET_DOCUMENT_TRACKING`

---

## 6. Key Features Included

- **3 Scope Views**: `My Documents` (created by you), `Action Needed` (pending your workflow action, review, or revision), and `All Accessible` (all documents you can view — or all org documents for Super Admin).
- **Live Pending & Waiting Columns**: Shows the exact current step, current holder's name/code/designation, active reviewer (if `UNDER_REVIEW`), visual step progress bar (`completed / total steps`), and color-coded wait duration (`< 24h` green, `24–72h` amber, `> 72h` red).
- **Zero-Reload Slide-Over Tracking Drawer**: Click any row or **Track** to inspect:
  1. **Approval Route** (`COMPLETED`, `WAITING HERE` active highlight, `RETURNED`, and upcoming `WAITING` steps).
  2. **Activity Timeline** (chronological history with actor, recipient, and remarks).
  3. **Document Info** (metadata, purchase summary, attachments, and formatted content).
- **Direct Navigation**: **+ New Document** and **Edit / Revise** link to Page 120; **Open** links to Page 121.
