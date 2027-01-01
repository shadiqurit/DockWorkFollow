# Page 120 — Create / Edit Document Studio Setup Guide (Oracle APEX 21.2)

Modern, dynamic HTML/CSS/JS + AJAX document composer for creating, saving drafts, attaching files, previewing the live approval route, and submitting/resubmitting documents.

---

## 1. Database Prerequisite

Upload and run **`22_document_create_api.sql`** in **APEX SQL Workshop → SQL Scripts** (or SQLcl / SQL\*Plus).

Objects created:
- `V_DF_MY_DRAFT_LIST` — Creator's editable `DRAFT` and creator-`RETURNED` documents.
- `PKG_DF_DOCUMENT_CREATE_API` — Bootstrap JSON, atomic draft save (`DF_DOCUMENT` + `DF_PURCHASE` + `DF_PURCHASE_ITEM`), submit/resubmit with staged attachment flush (`APEX_COLLECTIONS` → `DF_DOCUMENT_ATTACHMENT`), live route preview bridge (`PKG_DF_STEP_PREVIEW_API`), cancel, and Super Admin draft delete.

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name in ('V_DF_MY_DRAFT_LIST', 'PKG_DF_DOCUMENT_CREATE_API');
```

---

## 2. Create Page 120 in APEX

1. **Create Page → Blank Page**
   - Page Number: `120`
   - Name: `Create Document`
   - Page Mode: `Normal`
   - Authorization Scheme: `MAPPED_EMPLOYEE`
2. **Create Hidden Page Item**
   - Name: `P120_DOCUMENT_ID`
   - Type: `Hidden`
   - Value Protected: `No` *(allows Page 132 / Returned Documents or My Drafts links to open an existing draft/returned document directly)*

---

## 3. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `Document Composer`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_120_document_create/p120_document_create_html.sql`**

---

## 4. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_120_document_create/p120_document_create.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_120_document_create/p120_document_create_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_120_document_create/p120_document_create_init.js`**

---

## 5. Create the 10 AJAX Callbacks

Under **Processing → Ajax Callback**, create the following 10 processes from **`apex_page_120_document_create/p120_document_create_ajax.sql`** (Authorization Scheme: `MAPPED_EMPLOYEE` on all 10):

1. `LOAD_DOCUMENT`
2. `LIST_MY_DRAFTS`
3. `SAVE_DOCUMENT`
4. `SUBMIT_DOCUMENT`
5. `PREVIEW_ROUTE`
6. `STAGE_ATTACHMENT`
7. `REMOVE_STAGED_ATTACHMENT`
8. `DELETE_COMMITTED_ATTACHMENT` *(Super Admin + unsubmitted DRAFT only)*
9. `CANCEL_DOCUMENT`
10. `DELETE_DRAFT` *(Super Admin + unsubmitted DRAFT only)*

---

## 6. Key Features Included

- **Document Type Cards**: Visual selector; automatically shows/hides Procurement Details & Line Items based on `DF_DOCUMENT_TYPE.IS_PURCHASE_YN`, and locks type on `RETURNED` documents.
- **Auto-Defaulted Org Scope**: Pre-fills Company, Unit/Branch, Location, and Concerned Department from `V_DF_EMPLOYEE` for the logged-in user.
- **Zero-Dependency Rich Text Editor**: Formatting toolbar (Bold, Italic, Underline, Headings, Lists, Table insert, HTML Source toggle, live word count) saved directly to `DF_DOCUMENT.BODY_CLOB`.
- **Procurement Breakdown Lines**: Dynamic add/edit/remove table with live line totals, grand subtotal, and optional auto-sum into `APPROX. TOTAL AMOUNT`.
- **Drag-and-Drop Attachment Staging**: Validates MIME type and 10 MB limit, stages files in `APEX_COLLECTION` (`DF_P120_ATTACHMENTS`), and atomically inserts them into `DF_DOCUMENT_ATTACHMENT` right after `SUBMIT_DOCUMENT` / `RESUBMIT_DOCUMENT` creates the `DF_DOCUMENT_VERSION` snapshot.
- **Live Approval Route & Readiness Panel**: Reuses `PKG_DF_STEP_PREVIEW_API.SIMULATE_ROUTE_JSON` (rollback-safe) on every scope/type/item/amount change to show the predicted Document Number, matched Workflow, matched Cumulative Approval Rule, resolved approvers, delegations, and missing-actor alerts before submission.
- **My Drafts & Returned Drawer**: Switch between any of your `DRAFT` or creator-`RETURNED` documents without leaving Page 120.
