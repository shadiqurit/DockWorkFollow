# Page 121 — Document Detail & Approval Action Bar Setup Guide (Oracle APEX 21.2)

Modern, dynamic HTML/CSS/JS + AJAX document detail workspace with a task-driven Approval Action Bar (Forward, Recommend, Approve/Final Approve, Send for Review, Complete Review, Return, Reject), Post-Approval Distribution, Secure Attachment Downloads, Version Snapshots, and Print Support.

---

## 1. Database Prerequisite

Make sure **`23_document_tracking_api.sql`** is installed first (for `V_DF_TRACKING_LIST`), then upload and run **`24_document_detail_api.sql`** in **APEX SQL Workshop → SQL Scripts**.

Objects created:
- `PKG_DF_DOCUMENT_DETAIL_API` — Security-checked document detail JSON, task-based permission resolution (`HAS_PENDING_WORKFLOW_TASK`, `HAS_PENDING_REVIEW`), workflow actions, return, review request/completion, post-approval distribution, acknowledgement, employee autocomplete, and secure BLOB attachment downloads.

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name = 'PKG_DF_DOCUMENT_DETAIL_API';
```

---

## 2. Create Page 121 in APEX

1. **Create Page → Blank Page**
   - Page Number: `121`
   - Name: `Document Detail`
   - Page Mode: `Normal`
   - Authorization Scheme: `MAPPED_EMPLOYEE` *(document-level `CAN_VIEW_DOCUMENT` / Super Admin check is enforced inside `PKG_DF_DOCUMENT_DETAIL_API`)*
2. **Create Hidden Page Item**
   - Name: `P121_DOCUMENT_ID`
   - Type: `Hidden`
   - Value Protected: `No` *(allows Page 120 post-submit redirect and Page 133 Tracking links to open the document)*

---

## 3. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `Document Detail`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_121_document_detail/p121_document_detail_html.sql`**

---

## 4. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_121_document_detail/p121_document_detail.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_121_document_detail/p121_document_detail_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_121_document_detail/p121_document_detail_init.js`**

---

## 5. Create the 9 AJAX Callbacks

Under **Processing → Ajax Callback**, create the following 9 processes from **`apex_page_121_document_detail/p121_document_detail_ajax.sql`** (Authorization Scheme: `MAPPED_EMPLOYEE` on all 9):

1. `GET_DETAIL`
2. `WORKFLOW_ACTION`
3. `RETURN_DOCUMENT`
4. `REQUEST_REVIEW`
5. `COMPLETE_REVIEW`
6. `DISTRIBUTE_DOCUMENT`
7. `ACKNOWLEDGE_DISTRIBUTION`
8. `SEARCH_EMPLOYEES`
9. `DOWNLOAD_ATTACHMENT`

---

## 6. Key Features Included

- **Strictly Task-Based Action Bar**:
  - Approver with pending `WORKFLOW` task sees the exact required primary CTA (**Forward**, **Recommend**, or **Approve / Final Approve**) plus **Send for Review**, **Return** (`CREATOR` / `PREVIOUS` / `SPECIFIC` earlier step), and **Reject** based on `DF_DOCUMENT_ROUTE` flags.
  - Reviewer with pending `REVIEW` task sees the requester's instruction and one **Complete Review** button (nested review is blocked).
  - Direct Employee distribution recipient sees **Acknowledge Receipt**.
- **6 Rich Tabs**: Document Details (with Procurement header & line items), Approval Route stepper, Immutable Audit Timeline, Attachments (with secure download), Version Snapshots, and Post-Approval Internal Distribution (Employee autocomplete or Department).
- **Print-Ready**: Click **Print** for a clean formatted printout (`@media print` hides navigation/action controls and prints all tabs).
