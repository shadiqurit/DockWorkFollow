# Page 130 — My Work Inbox Setup Guide (Oracle APEX 21.2)

Unified personal daily workspace combining **Pending Approvals**, **Review Requests**, **Returned Documents**, and **Received Approved Documents** with zero-reload AJAX actions and server-signed Page 120/121 links.

---

## 1. Database Prerequisite

Upload and run **`25_my_inbox_api.sql`** in **APEX SQL Workshop → SQL Scripts** (or SQLcl / SQL\*Plus).

Objects created:
- `PKG_DF_MY_INBOX_API` — Bootstrap JSON, 4 personal queues (`V_DF_MY_INBOX`, `V_DF_REVIEW_INBOX`, returned `DF_DOCUMENT`, `V_DF_RECEIVED_DOCUMENTS`), server-signed URLs for Page 120/121, and quick review/acknowledgement actions.

Verify compilation:
```sql
select object_name, object_type, status
  from user_objects
 where object_name = 'PKG_DF_MY_INBOX_API';
```

---

## 2. Create Page 130 in APEX

1. **Create Page → Blank Page**
   - Page Number: `130`
   - Name: `My Work Inbox`
   - Page Mode: `Normal`
   - Authorization Scheme: `MAPPED_EMPLOYEE`

---

## 3. Add Dynamic Content Region

- **Create Region** in Content Body:
  - Title: `My Work Inbox`
  - Type: `PL/SQL Dynamic Content`
  - Appearance → Template: `Blank with Attributes`
  - Source → PL/SQL Code: paste **`apex_page_130_my_inbox/p130_my_inbox_html.sql`**

---

## 4. Add CSS and JavaScript

1. **CSS → Inline** (or Static Application File):
   - Paste **`apex_page_130_my_inbox/p130_my_inbox.css`**
2. **JavaScript → Function and Global Variable Declaration** (or Static Application File):
   - Paste **`apex_page_130_my_inbox/p130_my_inbox_global.js`**
3. **JavaScript → Execute when Page Loads**:
   - Paste **`apex_page_130_my_inbox/p130_my_inbox_init.js`**

---

## 5. Create the 4 AJAX Callbacks

Under **Processing → Ajax Callback**, create these 4 processes from **`apex_page_130_my_inbox/p130_my_inbox_ajax.sql`** (Authorization Scheme: `MAPPED_EMPLOYEE` on all 4):

1. `REFRESH_INBOX`
2. `COMPLETE_REVIEW`
3. `MARK_VIEWED`
4. `ACKNOWLEDGE_RECEIVED`

---

## 6. Key Features Included

- **4 Clickable KPI Cards + 4 Focused Tabs**: Switch instantly between **Pending Approvals**, **Review Requests**, **Returned to Me**, and **Received Documents**.
- **SLA & Priority Visibility**: Urgent/High priority badges and color-coded wait badges (`< 24h` green, `24–72h` amber, `> 72h` red overdue).
- **Quick Inline Actions**: Complete a review right from the inbox modal, or mark/acknowledge received approved documents in one click — or jump straight to Page 121 (Open & Act) / Page 120 (Revise & Resubmit) with full APEX Session State Protection checksums.
