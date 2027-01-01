# Page 150 — Official Printable Approval Sheet Setup Guide (Oracle APEX 21.2)

Formal A4 corporate letterhead approval sheet for printing or saving as PDF, pulling versioned content from `DF_DOCUMENT_VERSION`, route authority signatures from `DF_DOCUMENT_ROUTE`, and the complete chronological remarks trail from `DF_ACTION_HISTORY` (replacing all legacy L0–L12 `UNION ALL` queries).

---

## 1. Database Prerequisite

Upload and run **`27_document_print_api.sql`** in **APEX SQL Workshop → SQL Scripts** (and re-run **`24_document_detail_api.sql`** so Page 121's Print button generates a signed link to Page 150).

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name = 'PKG_DF_PRINT_API';
```

---

## 2. Create Page 150 in APEX

1. **Create Page → Blank Page**
   - Page Number: `150`
   - Name: `Official Approval Sheet`
   - Page Mode: `Normal`
   - Authorization Scheme: `MAPPED_EMPLOYEE` *(document-level `CAN_VIEW_DOCUMENT` / Super Admin check is enforced inside `PKG_DF_PRINT_API`)*
2. **Create Hidden Page Items**
   - `P150_DOCUMENT_ID` — Type: `Hidden`, Value Protected: `No`
   - `P150_VERSION_NO` — Type: `Hidden`, Value Protected: `No` *(optional)*

---

## 3. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `Printable Approval Sheet`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_150_print_sheet/p150_print_sheet_html.sql`**

---

## 4. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_150_print_sheet/p150_print_sheet.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_150_print_sheet/p150_print_sheet_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_150_print_sheet/p150_print_sheet_init.js`**

---

## 5. Create the AJAX Callback

Under **Processing → Ajax Callback**, create 1 process from **`apex_page_150_print_sheet/p150_print_sheet_ajax.sql`** (Authorization Scheme: `MAPPED_EMPLOYEE`):

1. `LOAD_VERSION`

---

## 6. Key Features Included

- **True A4 Print / Save as PDF**: `@page { size: A4 portrait; }` + `@media print` automatically hides the APEX navigation chrome and toolbar, outputting a clean executive approval sheet.
- **Version Switcher**: Switch between `v1`, `v2`, etc. via AJAX to print historical snapshots before/after resubmissions.
- **Formal Signature Matrix + Chronological Remarks Log**: Shows every approver box with name, code, designation, acting-for delegation note, and timestamp, followed by the full chronological action/remarks table.
- **Page 121 Integration**: Clicking **Print** on Page 121 opens Page 150 in a new tab with a server-signed APEX checksum.
