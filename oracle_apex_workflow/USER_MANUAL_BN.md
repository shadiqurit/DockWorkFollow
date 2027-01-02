# SINA ERP — অনলাইন ডকুমেন্ট ও অ্যাপ্রুভাল ওয়ার্কফ্লো ইউজার ম্যানুয়াল

এই ম্যানুয়ালে **SINA ERP**-এর **Online Documents** মডিউলের **মাস্টার সেটআপ (`DF Master Setups`)** থেকে শুরু করে **ডকুমেন্ট তৈরি (`Document Create`)**, **অ্যাপ্রুভাল (`Approval Work Inbox`)**, **লাইভ ট্র্যাকিং (`Document List & Live Tracking`)** এবং **অফিসিয়াল প্রিন্ট** পর্যন্ত প্রতিটি ধাপ স্ক্রিনশটসহ সহজ ভাষায় দেখানো হয়েছে।

---

## সিস্টেমের সম্পূর্ণ কাজের প্রবাহ (End-to-End Flow)

```mermaid
flowchart LR
    A["১. মাস্টার সেটআপ<br/>(DF Master Setups)"] --> B["২. ডকুমেন্ট তৈরি ও সাবমিট<br/>(Document Create)"]
    B --> C["৩. ইনবক্স ও অ্যাপ্রুভাল<br/>(Approval Work Inbox)"]
    C -->|রিভিউ প্রয়োজন| R["মতামত গ্রহণ<br/>(Review Request)"]
    R --> C
    C -->|সংশোধন প্রয়োজন| B
    C -->|চূড়ান্ত অনুমোদন| D["৪. ডিস্ট্রিবিউশন ও প্রিন্ট<br/>(Detail & Print Sheet)"]
    B -.-> T["লাইভ ট্র্যাকিং<br/>(Document List & Live Tracking)"]
    C -.-> T
    D -.-> T
```

---

## ইউজার রোল ও মেনু অ্যাক্সেস

| ইউজার ধরন | প্রধান কাজ | ব্যবহৃত মেনু |
|---|---|---|
| **সাধারণ কর্মী (Employee / Creator)** | ডকুমেন্ট তৈরি, ড্রাফট সেভ, সাবমিট, রিটার্ন আসা ফাইল সংশোধন, ট্র্যাকিং ও প্রিন্ট | `Online Documents → Document Transaction` |
| **অ্যাপ্রুভার / রিভিউয়ার (Approver / Reviewer)** | পেন্ডিং ফাইল অ্যাপ্রুভ, রিকমেন্ড, ফরওয়ার্ড, রিভিউ চাওয়া/দেওয়া, রিটার্ন ও রিজেক্ট | `Approval Work Inbox`, `Document List & Live Tracking` |
| **ওয়ার্কফ্লো অ্যাডমিন (Workflow Admin)** | ডকুমেন্ট টাইপ, আইটেম ও এক্সপার্ট, রোল, ওয়ার্কফ্লো ও অ্যাপ্রুভাল পলিসি সেটআপ | `Online Documents → DF Master Setups` |
| **সুপার অ্যাডমিন (Super Admin)** | সব ডকুমেন্ট দেখার অনুমতি এবং কোনো ট্রানজ্যাকশন না হওয়া মাস্টার/ড্রাফট রেকর্ড ডিলিট করার ক্ষমতা | সব মেনু |

---

# পর্ব ১: মাস্টার সেটআপ (`Online Documents → DF Master Setups`)

> **গুরুত্বপূর্ণ:** সিস্টেম প্রথমবার চালু করার সময় নিচের **ধাপ ১ থেকে ৬** ক্রমানুসারে সেটআপ করুন।

---

### ধাপ ১: ডকুমেন্ট টাইপ ও নাম্বার ফরম্যাট (`Document Types`)

**মেনু পথ:** `Online Documents → DF Master Setups → Document Types`

![Document Types & Number Formats](manual_screenshots/Document%20Type.png)

**কীভাবে কাজ করবেন:**
1. উপরের ডান পাশে **`+ New Type`** বাটনে ক্লিক করে নতুন ডকুমেন্টের ধরন যোগ করুন (যেমন: `Procurement Note`, `General Note / Memo`, `Office Order / Memo`, `Notice / Circular`, `Departmental Note`, `Manpower Note`, `Meeting Minutes`)।
2. প্রতিটি টাইপের জন্য ৪টি অনুমতি (Capability Flags) সেট করুন:
   - **Procurement:** পারচেজ আইটেম ও টাকার অঙ্ক থাকলে `Enabled` করুন।
   - **Review:** অ্যাপ্রুভার অন্য কর্মীর মতামত নিতে পারবেন কিনা।
   - **Return:** ভুল হলে সংশোধনের জন্য ফেরত পাঠানো যাবে কিনা।
   - **Distribution:** অ্যাপ্রুভ হওয়ার পর অন্যদের কপি বিতরণ করা যাবে কিনা।
3. **Number Formats & Counters:** নতুন টাইপ তৈরি করলেই সিস্টেম স্বয়ংক্রিয়ভাবে গ্লোবাল ফরম্যাট (`{PREFIX}-{COMP}-{LOC}-{YYYYMM}/{SEQ}`) তৈরি করে দেয়। নির্দিষ্ট কোম্পানি বা লোকেশনের জন্য আলাদা ফরম্যাট দিতে **`+ Add Format`** বা **`# New Format`** ব্যবহার করুন।
4. **নাম্বার টেস্ট করা:** **`Test Number`** বা **`Test No`** বাটনে ক্লিক করে আগে থেকেই দেখে নিন সাবমিট করলে ডকুমেন্ট নাম্বার কেমন আসবে (যেমন: `PUR-COMP-LOC-202701/00001`)।

> **নোট:** কোনো ডকুমেন্ট টাইপে একবার ডকুমেন্ট তৈরি হয়ে গেলে তার `Type Code` এবং `Procurement Mode` নিরাপত্তার কারণে স্বয়ংক্রিয়ভাবে লক হয়ে যায়।

---

### ধাপ ২: পারচেজ আইটেম ও টেকনিক্যাল এক্সপার্ট (`Items & Item Expert`)

**মেনু পথ:** `Online Documents → DF Master Setups → Items & Item Expert`

![Items & Item Experts](manual_screenshots/items%20and%20Experts.png)

**Procurement Note**-এর জন্য ডিপার্টমেন্ট হেডের পর সংশ্লিষ্ট আইটেমের টেকনিক্যাল এক্সপার্ট যাচাই করেন।

#### (ক) নতুন আইটেম তৈরি (`+ New Item`):

![New Procurement Item](manual_screenshots/Itrm%20entry.png)

1. **`+ New Item`** বাটনে ক্লিক করুন।
2. **Item Code \*** (যেমন `COMP`, `CIVIL`, `RM-API`) এবং **Item Name \*** (যেমন `Computer & Accessories`) লিখুন।
3. প্রয়োজনে **Existing Category** এবং **Default Organization Ownership** (Company, Unit/Branch, Owning Department) সিলেক্ট করে **`Save Item`** ক্লিক করুন।

#### (খ) আইটেম এক্সপার্ট অ্যাসাইন করা (`Assign Expert`):

![Assign Item Expert](manual_screenshots/item%20expert%20entry.png)

1. **`Assign Expert`** (অথবা নির্দিষ্ট আইটেমের পাশে **`+ Add Expert`**) বাটনে ক্লিক করুন।
2. **Procurement Item \*** সিলেক্ট করুন এবং **Expert Employee \*** ঘরে নাম, EMP_ID বা ইমেইল লিখে সক্রিয় কর্মী সিলেক্ট করুন।
3. **Expert Tier \*** হিসেবে **`Primary Expert`** অথবা **`Backup Expert`** বেছে নিন এবং **Priority No** ও **Effective From** তারিখ দিন।
4. নির্দিষ্ট কোম্পানি/ইউনিট/লোকেশনের জন্য সীমাবদ্ধ করতে চাইলে নিচে **Scope Applicability** সিলেক্ট করুন; সবার জন্য হলে ফাঁকা রাখুন (`Global 0 / 3`)।
5. **`Save Expert`** ক্লিক করুন। উপরের **`Test Expert Match`** বাটন দিয়ে যাচাই করে নিতে পারবেন।

---

### ধাপ ৩: ওয়ার্কফ্লো রোল তৈরি (`DF Roles`)

**মেনু পথ:** `Online Documents → DF Master Setups → DF Roles`

![Workflow Roles](manual_screenshots/Roles.png)

সিস্টেমে ব্যক্তির নামের বদলে **Role** অনুযায়ী ওয়ার্কফ্লো চলে (যেমন: `DEPT_HEAD`, `CONCERNED_ED`, `PURCHASE_HEAD`, `CFO`, `MANAGING_DIRECTOR`)।

1. প্রয়োজনীয় স্ট্যান্ডার্ড রোলগুলো আগে থেকেই তৈরি থাকে। নতুন কোনো রোল দরকার হলে উপরের **`+ New Role`** বাটনে ক্লিক করে রোল কোড ও নাম দিয়ে সেভ করুন।
2. কোন রোলে এখনো কোনো কর্মী অ্যাসাইন করা হয়নি তা উপরের **UNASSIGNED ACTIVE** কার্ডে এক নজরে দেখা যাবে।
3. যেকোনো রোলের পাশে **`Assignees`** বাটনে ক্লিক করলে সরাসরি ওই রোলের **Role Assignments** পেজে চলে যাবে।

---

### ধাপ ৪: রোলের দায়িত্ব বণ্টন (`Role Assignments`)

**মেনু পথ:** `Online Documents → DF Master Setups → Role Assignments`

![Role Assignments](manual_screenshots/role%20assignment.png)

**কীভাবে রোল অ্যাসাইন করবেন:**
1. পেজ ওপেন করে **`+ Assign Role`** বাটনে ক্লিক করলে ডান পাশে **Assign Workflow Role** ড্রয়ার খুলবে।
2. **Workflow Role \*** ড্রপডাউন থেকে রোল বেছে নিন (যেমন `Department Head`, `Finance Director / CFO`, `Concerned Executive Director`)।
3. **Active HR Employee \*** ঘরে নাম বা এমপ্লয়ি কোড লিখে কর্মী সিলেক্ট করুন।
4. **Organizational Scope (Optional):** কর্মীটি কোন `Company`, `Unit / Branch`, `Location` এবং `Department`-এর জন্য দায়িত্বে থাকবেন তা সিলেক্ট করুন। সবগুলোর জন্য হলে ফাঁকা রাখুন (`0/4 Global`)। *(বেশি স্পেসিফিক স্কোপ যেমন `3/4` বা `4/4` আগে প্রাধান্য পায়।)*
5. **Priority**, **Effective From** তারিখ দিয়ে **Active Assignment** টিক চিহ্ন রেখে **`Save Assignment`** ক্লিক করুন।
6. **`Test Role Match`** বাটন দিয়ে চেক করুন যেকোনো কোম্পানি/লোকেশন/ডিপার্টমেন্টের জন্য সঠিক কর্মী ম্যাচ হচ্ছে কিনা।

> **সতর্কতা:** কোনো অ্যাসাইন করা কর্মী HR-এ Inactive হয়ে গেলে **HR INACTIVE ALERTS** কার্ডে দেখাবে—দ্রুত নতুন কর্মী অ্যাসাইন করুন।

---

### ধাপ ৫: ওয়ার্কফ্লো মাস্টার ও ধাপ সেটআপ (`Workfollow` ও `Steps`)

**মেনু পথ:** `Online Documents → DF Master Setups → Workfollow`

![Workflow Master](manual_screenshots/workfollow.png)

এখানে প্রতিটি ডকুমেন্ট টাইপের জন্য ওয়ার্কফ্লো তালিকা দেখা যায়।

#### নতুন ওয়ার্কফ্লো তৈরি (`+ New Workflow`):

![Create Workflow](manual_screenshots/workfollow%20entry.png)

1. **`+ New Workflow`** বাটনে ক্লিক করুন।
2. **Workflow Code \***, **Document Type \*** এবং **Workflow Name \*** দিন।
3. **Version No**, **Priority No** এবং **Effective From** দিন। প্রয়োজন হলে নিচে **Organizational Scope** (Company / Unit / Location / Department) সিলেক্ট করে **`Save Workflow`** ক্লিক করুন।
4. সেভ করার পর টেবিলে ওই ওয়ার্কফ্লোর পাশে **`Steps`** বাটনে (অথবা উপরে **`Steps (111)`**) ক্লিক করে ধাপগুলো সাজিয়ে নিন (যেমন: `Step 10: Department Review` → `Step 20: Item Expert Review` → `Step 30: Final Approval`)।
5. চালু ওয়ার্কফ্লোতে বড় পরিবর্তন করতে **`+Ver`** বাটনে ক্লিক করে নতুন ভার্সন তৈরি করুন। **`Test Match`** ও **`Preview (113)`** দিয়ে সম্পূর্ণ রুট আগেই পরীক্ষা করতে পারবেন।

---

### ধাপ ৬: টাকার সীমা অনুযায়ী অ্যাপ্রুভাল পলিসি (`Approval Policy`)

**মেনু পথ:** `Online Documents → DF Master Setups → Approval Policy`

![Approval Policies](manual_screenshots/approval%20policy.png)

**Procurement Note**-এর আনুমানিক টাকার অঙ্ক (Approx. Amount) অনুযায়ী কার পর্যন্ত ফাইল অনুমোদনের জন্য যাবে তা এখানে **Cumulative Engine** দিয়ে নির্ধারণ করা হয়:

- **০ – ১০,০০০ টাকা:** Head of Purchase Dept. (`HPD`)
- **১০,০০১ – ৫০,০০০ টাকা:** Concerned ED
- **৫০,০০১ – ২,০০,০০০ টাকা:** Finance Director (`FD`)
- **২,০০,০০১+ টাকা (Unlimited):** Managing Director (`MD`)

**কীভাবে কাজ করবেন:**
1. নতুন পলিসি তৈরি করতে **`+ New Approval Policy`** অথবা বিদ্যমান পলিসি বদলাতে কার্ডের নিচে **`Edit`** বা **`Clone`** ক্লিক করুন।
2. পলিসি এডিটরে ধাপ অনুযায়ী টাকার সীমা (Ceiling) ও রোল সেট করুন এবং লাইভ সিমুলেটরে বিভিন্ন অ্যামাউন্ট বসিয়ে যাচাই করে সেভ করুন।
3. উপরে থাকা **`Preview (113)`** বাটনে ক্লিক করে রিয়েল ডকুমেন্ট সাবমিটের আগেই পুরো রুট সিমুলেট করে দেখতে পারবেন।

---

# পর্ব ২: ডকুমেন্ট তৈরি ও সাবমিট (`Document Transaction → Document Create`)

**মেনু পথ:** `Online Documents → Document Transaction → Document Create`

![Create Document](manual_screenshots/document%20create.png)

**ধাপে ধাপে ডকুমেন্ট তৈরির নিয়ম:**

1. **Section 1 — Document Type:** উপরের কার্ডগুলো থেকে ডকুমেন্টের ধরন সিলেক্ট করুন (যেমন `Procurement Note`, `Departmental Note`, `General Note / Memo`, `Manpower Note`, `Meeting Minutes`, `Notice / Circular`, `Office Order / Memo`)।
   - *লক্ষ্য করুন:* `Procurement Note` সিলেক্ট করলে নিচে পারচেজ আইটেম ও টাকার টেবিল যুক্ত হবে।
2. **Section 2 — Basic Information & Organization Scope:**
   - **Document Subject \***: স্পষ্ট বিষয় লিখুন।
   - **Document Date \***: তারিখ যাচাই করুন।
   - **Priority** (`Low / Normal / High / Urgent`) ও **Confidentiality** সিলেক্ট করুন।
   - **Company**, **Unit / Branch**, **Location** ও **Concerned Department** সিলেক্ট করুন (আপনার HR প্রোফাইল থেকে স্বয়ংক্রিয়ভাবে ডিফল্ট মান বসে যাবে)।
3. **Section 3 — Document Body / Narrative:** রিচ-টেক্সট এডিটরের Bold, Italic, Underline, Heading, List ও Table টুল দিয়ে বিস্তারিত নোট লিখুন।
4. **Procurement Items ও Attachments (নিচে স্ক্রল করে):**
   - পারচেজ ডকুমেন্ট হলে **Primary Item** ও লাইন আইটেম (Qty, Unit Price) যোগ করুন—মোট টাকা অটো হিসাব হবে।
   - কোটেশন বা সংযুক্ত ফাইল ড্র্যাগ-অ্যান্ড-ড্রপ করে আপলোড করুন (সর্বোচ্চ **10 MB** প্রতি ফাইল)।
5. **ডান পাশের Live Approval Route ও Submission Readiness চেক করুন:**
   - **Live Approval Route:** সাবমিটের আগেই দেখতে পাবেন **Predicted Doc No** (যেমন `PUR-API-L1-202701/00001`), কোন ওয়ার্কফ্লো ম্যাচ হয়েছে এবং প্রতিটি ধাপে কোন কর্মকর্তার কাছে ফাইল যাবে।
   - কোনো ধাপে লাল রঙে **`Missing Actor`** দেখালে (যেমন আইটেম সিলেক্ট না করা বা এক্সপার্ট সেট না থাকা) সেটি ঠিক করে নিন।
   - **Submission Readiness:** সবগুলো চেকলিস্ট সবুজ টিক চিহ্ন হলে বুঝবেন ডকুমেন্ট সাবমিটের জন্য প্রস্তুত।
6. **সেভ বা সাবমিট:**
   - পরে কাজ শেষ করতে চাইলে উপরের **`Save Draft`** ক্লিক করুন (পরে **`My Drafts`** বাটন থেকে ওপেন করা যাবে)।
   - সব ঠিক থাকলে নীল রঙের **`Submit for Approval`** বাটনে ক্লিক করুন—ডকুমেন্ট নাম্বার তৈরি হয়ে প্রথম অ্যাপ্রুভারের ইনবক্সে চলে যাবে।

---

# পর্ব ৩: অ্যাপ্রুভাল ও ইনবক্স (`Document Transaction → Approval Work Inbox`)

**মেনু পথ:** `Online Documents → Document Transaction → Approval Work Inbox`

![My Work Inbox](manual_screenshots/approval%20Inbox.png)

প্রতিদিন লগইন করে আপনার করণীয় কাজ দেখতে **Approval Work Inbox** ওপেন করুন। এখানে ৪টি কার্ড ও ট্যাব রয়েছে:

1. **Pending Approvals:** যেসব ফাইল এখন আপনার অনুমোদন / সুপারিশ / ফরওয়ার্ডের অপেক্ষায় আছে।
2. **Review Requests:** কোনো অ্যাপ্রুভার আপনার বিশেষ মতামত চেয়ে যেসব ফাইল পাঠিয়েছেন।
3. **Returned to Me:** আপনার তৈরি যেসব ফাইল সংশোধনের জন্য ফেরত এসেছে (`Revise & Resubmit` করে আবার পাঠাতে পারবেন)।
4. **Received Documents:** অনুমোদিত হওয়ার পর আপনার কাছে কপি হিসেবে (Distribution) আসা ডকুমেন্ট।

### ডকুমেন্ট ডিটেইল, অ্যাটাচমেন্ট প্রিভিউ ও অ্যাকশন (Document Detail — Page 121)

ইনবক্স বা ট্র্যাকিং পেজ থেকে যেকোনো ফাইল **`Open`** করলে **Document Detail** পেজ খুলবে:

![Document Detail Page](manual_screenshots/document%20details.png)

**এই পেজে যা যা দেখতে পাবেন:**
- **উপরের হেডার:** ডকুমেন্ট নাম্বার, ধরন, বর্তমান স্ট্যাটাস, ভার্সন এবং ডান পাশে **`Refresh`** ও **`Print`** বাটন।
- **৪টি লাইভ কার্ড:** `CURRENT ROUTE STEP`, `CURRENT HOLDER`, `ROUTE PROGRESS` এবং `WAITING DURATION`।
- **ট্যাবসমূহ:** `Document Details` (মূল লেখা ও অর্গানাইজেশন তথ্য), `Approval Route` (ধাপসমূহ), `Timeline` (অডিট ইতিহাস), `Attachments` (সংযুক্ত ফাইল) এবং `Versions` (আগের ভার্সনসমূহ)।

#### সংযুক্ত ফাইল দেখা ও ডাউনলোড (`Attachments` ট্যাব):

![Attachment Preview Modal](manual_screenshots/attachment%20preview.png)

- **`Attachments`** ট্যাবে গিয়ে যেকোনো ফাইলের পাশে **`Preview`** ক্লিক করলে ফাইল ডাউনলোড না করেই সরাসরি ব্রাউজার মডালে PDF/ছবি দেখতে পারবেন। প্রয়োজনে নিচের **`Open in New Tab`** অথবা **`Download`** বাটন ব্যবহার করুন।

#### অ্যাকশন বারের বাটন ও কাজ (অ্যাপ্রুভার ও রিভিউয়ারদের জন্য):
আপনার কাছে পেন্ডিং কাজ থাকলে উপরের অ্যাকশন বারে আপনার দায়িত্ব অনুযায়ী নিচের বাটনগুলো দেখাবে:

| বাটন | কাজ |
|---|---|
| **Forward / Recommend / Approve (Final Approve)** | রিমার্কস লিখে পরবর্তী ধাপে পাঠানো অথবা শেষ ধাপে চূড়ান্ত অনুমোদন (`APPROVED`) দেওয়া। |
| **Send for Review** | সিদ্ধান্ত নেওয়ার আগে যেকোনো সক্রিয় কর্মীর মতামত চাওয়া। তিনি মতামত দিলে ফাইল আবার আপনার কাছেই ফিরে আসবে। |
| **Complete Review** | কারও পাঠানো Review Request-এ আপনার মতামত লিখে ফেরত পাঠানো। |
| **Return** | ভুল বা তথ্যের ঘাটতি থাকলে `Creator`, `Previous Step` বা নির্দিষ্ট পূর্ববর্তী ধাপে রিমার্কসসহ ফেরত পাঠানো। |
| **Reject** | কারণ উল্লেখ করে ডকুমেন্টটি সম্পূর্ণ বাতিল (`REJECTED`) করা। |
| **Distribute / Acknowledge** | `APPROVED` হওয়া ফাইল অন্য কর্মী বা ডিপার্টমেন্টে কপি পাঠানো এবং প্রাপকের প্রাপ্তি স্বীকার করা। |

---

# পর্ব ৪: লাইভ ট্র্যাকিং ও অফিসিয়াল প্রিন্ট (`Document List & Live Tracking`)

**মেনু পথ:** `Online Documents → Document Transaction → Document List & Live Tracking`

![Document List & Live Tracking](manual_screenshots/document%20Tracking.png)

আপনার সাবমিট করা বা অনুমোদন করা ফাইলগুলো এখন কী অবস্থায় আছে তা রিয়েল-টাইমে দেখতে এই পেজ ব্যবহার করুন।

**মূল সুবিধাসমূহ:**
- **৩টি স্কোপ ট্যাব:**
  - `My Documents`: আপনার তৈরি সব ডকুমেন্ট।
  - `Action Needed`: যেগুলোতে আপনার অ্যাকশন বাকি।
  - `All Accessible`: আপনার দেখার অনুমতি আছে এমন সব ডকুমেন্ট।
- **স্ট্যাটাস ফিল্টার:** `All Statuses`, `Pending / Waiting`, `In Process`, `Under Review`, `Returned`, `Draft`, `Approved`, `Rejected`, `Cancelled` দিয়ে সহজেই ফিল্টার করুন।
- **লাইভ তথ্য:** প্রতিটি ফাইলের পাশে দেখবেন:
  - **Currently Pending At (Step & Holder):** ফাইলটি এখন কোন ধাপে এবং কোন কর্মকর্তার টেবিলে আছে (নাম, EMP_ID ও পদবিসহ)।
  - **Route Progress:** কতটি ধাপের মধ্যে কতটি সম্পন্ন হয়েছে (যেমন `0 / 3 steps (0%)` বা `3 / 3 steps (100%)`)।
  - **Waiting Time:** বর্তমান ধাপে কত ঘণ্টা ধরে অপেক্ষা করছে (যেমন `21.8h`)।
- **ডান পাশের Actions বাটন:**
  - **`Track`:** পেজ রিলোড না করেই স্লাইড-ওভার ড্রয়ারে পুরো অ্যাপ্রুভাল রুট ও টাইমলাইন দেখা।
  - **`Open`:** ডকুমেন্ট ডিটেইল পেজ ওপেন করে বিস্তারিত দেখা বা অ্যাকশন নেওয়া।
  - **`Print`:** অফিসিয়াল কর্পোরেট লেটারহেড ও **"Action taken by"** টেবিলসহ প্রিন্ট বা **Save as PDF** করা (Modern Clean ও Classic Official স্টাইল সমর্থিত)।

---

# পর্ব ৫: ডকুমেন্ট স্ট্যাটাস ও সাধারণ সমস্যার সমাধান

### স্ট্যাটাসের অর্থ
| স্ট্যাটাস | অর্থ |
|---|---|
| `Draft` | এখনো সাবমিট করা হয়নি; আবেদনকারী এডিট করতে পারবেন। |
| `In Process` | সাবমিট হয়েছে এবং অ্যাপ্রুভাল প্রক্রিয়ায় চলমান। |
| `Under Review` | কোনো অ্যাপ্রুভার অন্য কর্মীর মতামত চেয়েছেন। |
| `Returned` | সংশোধনের জন্য ফেরত পাঠানো হয়েছে। |
| `Approved` | সব ধাপ শেষে চূড়ান্তভাবে অনুমোদিত। |
| `Rejected` | অনুমোদনকারী কর্তৃক বাতিল। |
| `Cancelled` | আবেদনকারী নিজে ড্রাফট/রিটার্ন অবস্থায় বাতিল করেছেন। |

### সাধারণ সমস্যা ও সমাধান
- **সমস্যা:** Document Create পেজে ডান পাশে লাল রঙে **`Missing Actor`** দেখাচ্ছে।
  - **সমাধান:** Procurement Note হলে আগে **Primary Item** সিলেক্ট করুন। তবুও Missing Actor দেখালে অ্যাডমিনকে **Role Assignments** বা **Items & Item Expert** পেজ থেকে ওই স্কোপে কর্মী অ্যাসাইন করে দিতে বলুন।
- **সমস্যা:** কোনো অ্যাপ্রুভার ছুটিতে থাকায় ফাইল আটকে আছে।
  - **সমাধান:** অ্যাডমিন **Authority Delegations (Page 114)** থেকে ওই কর্মকর্তার বিপরীতে নির্দিষ্ট তারিখের জন্য ভারপ্রাপ্ত কর্মকর্তা (Acting Delegate) সেট করে দিন।
- **সমস্যা:** পুরনো বা ব্যবহৃত রেকর্ড ডিলিট করা যাচ্ছে না।
  - **সমাধান:** অডিট নিরাপত্তার কারণে একবার ট্রানজ্যাকশন হয়ে গেলে রেকর্ড ডিলিট করা যায় না—প্রয়োজনে **Deactivate / Disable** করে রাখুন। শুধুমাত্র Super Admin কোনো ট্রানজ্যাকশন না হওয়া রেকর্ড ডিলিট করতে পারবেন।
