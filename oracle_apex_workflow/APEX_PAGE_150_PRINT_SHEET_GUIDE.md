# Page 150 — Official Printable Document & Approval Sheet Guide (Oracle APEX 21.2)

Clean, executive A4 corporate letterhead print sheet designed to match official company notices, circulars, memos, and procurement approvals — with repeating letterhead and system footer on every printed page, a 4-column **Action taken by** table (`Name`, `Designation`, `Remarks`, `Action`), and a one-click toggle between **Modern Clean** and **Classic Official** styles.

---

## 1. Database Prerequisite

Upload and run **`27_document_print_api.sql`** in **APEX SQL Workshop → SQL Scripts** (and ensure **`24_document_detail_api.sql`** is compiled so Page 121's Print button generates a signed link to Page 150).

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name = 'PKG_DF_PRINT_API';
```

---

## 2. Upload Your Company Logo (Optional)

1. Go to **Shared Components → Static Application Files → Upload File** and upload your company logo (for example, `company_logo.png`).
2. In **`p150_print_sheet_init.js`**, set:
   ```javascript
   logoUrl: "#APP_FILES#company_logo.png"
   ```
   *(If left empty or if the image is not uploaded yet, a clean corporate monogram badge is rendered automatically.)*

---

## 3. Create Page 150 in APEX

1. **Create Page → Blank Page**
   - Page Number: `150`
   - Name: `Official Document Print`
   - Page Mode: `Normal`
   - Authorization Scheme: `MAPPED_EMPLOYEE` *(document-level `CAN_VIEW_DOCUMENT` / Super Admin check is enforced inside `PKG_DF_PRINT_API`)*
2. **Create Hidden Page Items**
   - `P150_DOCUMENT_ID` — Type: `Hidden`, Value Protected: `No`
   - `P150_VERSION_NO` — Type: `Hidden`, Value Protected: `No` *(optional)*

---

## 4. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `Printable Approval Sheet`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_150_print_sheet/p150_print_sheet_html.sql`**

---

## 5. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_150_print_sheet/p150_print_sheet.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_150_print_sheet/p150_print_sheet_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_150_print_sheet/p150_print_sheet_init.js`**

---

## 6. Create the AJAX Callback

Under **Processing → Ajax Callback**, create 1 process from **`apex_page_150_print_sheet/p150_print_sheet_ajax.sql`** (Authorization Scheme: `MAPPED_EMPLOYEE`):

1. `LOAD_VERSION`

---

## 7. Key Features Included

- **Repeating Corporate Letterhead & Footer on Every Page**: Uses a semantic `<thead>` / `<tfoot>` print frame so the company logo, name, address, department, and `"This is a system generated report and does not require any signature."` footer automatically appear on every printed page (Page 1, Page 2, etc.).
- **Dual Print Styles**: Switch instantly in the toolbar between **Modern Clean** (executive navy/crimson accent bar, subtle tinted subject banner, color-coded action badges) and **Classic Official** (traditional serif letterhead & bordered table matching the classic PDF layout).
- **PDF-Style Reference Bar & Action Trail**: Displays `Document No` (left), underlined `Document Type` (center), and `Date : DD Month YYYY` (right), followed by the clean `Subject`, rich-text body, optional procurement breakdown, and the 4-column **Action taken by** table (`Name`, `Designation` + `Department`, `Remarks`, `Action` + 12-hour timestamp).
- **Flexible Print Controls**: Toggle **Extended Meta**, **Attachments**, **Signature Cards**, **Action on New Page** (starts the Action Taken By table cleanly on Page 2), and **Compact** density before clicking **Print / Save PDF**.
