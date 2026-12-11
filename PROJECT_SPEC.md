# Event Installation Progress Tracker: Product Spec (v0.1)

> **Working name:** SiteLog (placeholder)
> **Stack:** Django + DRF + PostgreSQL (backend), Flutter (mobile, Android first)
> **Purpose:** Give event executioners, organizers and clients a live, photo-backed view of on-site installation progress (pavilions, stages, stalls, branding, cutouts, printing) during continuous builds of 24 to 72+ hours.

---

## 0. Core idea in one paragraph

Each **project** is broken down into **master items** (a photo booth, a stage, a stall), and each master item into **sub-items** (wall board, PVC print, carpet, lights). Field staff (BPs) post **photo updates** with remarks against items. Status changes need photo evidence, and a team leader approves completion. Progress rolls up from sub-item to master item to project. Every change goes into an **append-only activity timeline**, so nothing is ever hard-deleted. Around this core sit issues and announcements, reminders, manpower and attendance, payments and expenses, and a project gallery.

---

## 1. Actors and roles

| Role | Who | Can do |
|---|---|---|
| **Tenant Owner / Admin** | Event executioner company owner | Everything in the tenant: users, teams, projects, finance, settings |
| **Team Leader (TL)** | Executioner's site lead | Create and edit projects and items, approve completion, manage manpower, record payments, comment |
| **BP / Field Agent** | On-site staff | Post photo updates, change status (needs approval to complete), log deliveries, raise issues, record expenses from their own wallet |
| **Client** | Stall or brand owner | **View** their project(s). **Write**: comments, suggestions, issues and announcements. Sees no finance or manpower data. |
| **Event Organizer** | Fair or event organizer | **View only**, across all projects assigned to them (possibly many) |

**Design decision:** Users and permissions work through **memberships**, not a fixed role per user.
`User ↔ TenantMembership(role) ↔ ProjectMembership(role)`. A client or organizer can belong to several tenants and projects with one login.

---

## 2. Feature modules (organized)

Each module lists its **Purpose**, its **Key capabilities** and a **Phase** (see §4).

### M1. Tenancy, users and teams (Phase 1)
**Purpose:** Multi-company isolation and role-based access.
- Tenant (executioner company) onboarding
- Invite users by phone or email and assign a role
- Teams: create teams, add members, show active and disabled members
- **One-tap disable** of a user's access (revokes tokens immediately)
- Role-based permissions enforced on the server, not just hidden in the UI

### M2. Central Person Directory (Phase 1)
**Purpose:** One source of truth for every human the business deals with (contacts, staff, labourers, contractors) so they can be tagged anywhere by name.
- `Person` is **not** the same as `User`. A Person may optionally be linked to a login User.
- Quick-add with just a name from any picker, then enrich later on the Person page
- Fields: photo, name, phone(s), WhatsApp, designation, skill type, tools or instruments, notes, documents
- Tap to **call** or **WhatsApp** (`tel:` / `wa.me` deep links)
- Ratings and feedback history across projects

### M3. Organizations and clients (Phase 1)
**Purpose:** Record the client, organizer and vendor companies.
- Organization (type: client / organizer / vendor / contractor)
- One or more contact persons (from M2), tagged to projects

### M4. Projects (Phase 1)
**Purpose:** Container for one contracted job.
- Created **after client agreement**
- Fields: name, client org, contact persons, organizer org, venue name and location (map pin), venue access hours, start and end date/time, expected duration, budget, description
- Status: `Draft → Active → Completed` (consider also `On Hold` and `Cancelled`)
- **Project team card**: executioner team with roles and contacts, always visible to the client and the team
- Project dashboard: overall %, items by status, open issues, latest photos, flagged items

### M5. Items: master and sub-items (Phase 1, the heart of the system)
**Purpose:** The unit of work and the unit of tracking.
- Master item fields: name, scope, design/reference image(s), estimated time, placement/location (zone, stall no., or position on a floor plan), short description, quantity + **unit of measure** (pcs, sqft, rft, set, lot…), cost (optional), direction notes
- Sub-items: same shape, nested **one level deep only** (see review §5)
- Can be added at any time. A new item affects progress once it is **Active**.
- **Never hard-deleted**: `Active / Inactive`. Disabling requires a **reason** and records who, when and the cost impact (client-requested, design change, damaged…).
- **Item templates** (e.g. "Standard Photo Booth" with its 5 sub-items) for quick setup
- **Bulk import** from Excel/BOQ (strongly recommended, since 100s of items won't be typed on a phone)

### M6. Progress tracking and approval (Phase 1)
**Purpose:** Turn photos into measurable progress.
- **Work status:** `Not Started → In Progress → Submitted for Approval → Completed (Approved)` and `Rejected → In Progress`
- Completion needs **photo + remark**. It counts as 100% only after **TL approval**.
- Status can be reversed (Completed → In Progress) with a remark
- **Progress formula** (on active items only):
  - Master with no sub-items: 0% until approved complete, then 100%
  - Master with sub-items: `Σ(weight × done) / Σ(weight)`, where weight defaults to 1 (equal split) and can be overridden
  - Project %: same formula over master items, with optional weights
- Show **two numbers**: *Reported %* (submitted) and *Approved %*. This avoids a stale view while approvals pile up.
- **Batch approve** for TLs

### M7. Photo updates and timeline (Phase 1)
**Purpose:** Hour-by-hour visual proof of progress.
- In-app camera capture (timestamp + optional GPS stamped), with multiple photos per update, a remark and an optional status change
- Gallery picks are allowed but **flagged as "uploaded, not captured"**
- **Per-item timeline** (master item → expandable sub-item timelines) and **project timeline**
- Timeline shows photos, status changes, approvals, comments, item added/disabled, delivery events and flags
- Photo comparison: "first vs latest" for an item

### M8. Comments and suggestions (Phase 1)
**Purpose:** Feedback loop between client, TL and field.
- Comment threads on any timeline entry or item
- Types: comment / suggestion / direction / approval note
- **Visibility: `Internal` vs `Shared with client`** (required; see review)
- @mention a person, which sends a notification

### M9. Flags and highlights (Phase 1)
**Purpose:** Draw attention.
- Flags: `Warning`, `Danger`, `High Priority` (plus a legend), with a short text
- Filter and sort by flag. Flagged items surface on the dashboard.

### M10. Logistics and delivery status (Phase 2)
**Purpose:** Know where every physical thing is.
- Separate from work status: `In Production`, `At Client End`, `On Route`, `Received`, `Partially Received`, `Missing`, `Damaged`
- Receive with photo, quantity received vs expected, and receiver
- Shows on the item card and timeline. Filter "everything not yet received".

### M11. Issues and rolling events/announcements (Phase 2)
**Purpose:** Problems, accidents and broadcast information.
- **Issue:** title, description, photos, urgency (Low / Medium / High / Critical), linked item (optional), assignee, status (Open / In Progress / Resolved / Closed), comments
- **Announcement / Rolling event:** short broadcast ("Lunch break 1:00–1:45", "Power cut zone B", "Venue closes 2am") with an optional start and end time, pinned to the project feed and sent as a push
- Created by TL, BP or client

### M12. Reminders (Phase 2)
**Purpose:** Keep updates flowing during long builds.
- Per master item: on/off, interval (30 / 60 min / custom) or fixed times, recipients (BP / TL)
- **Smart rule:** fire only if *no update was posted since the last interval* (prevents spam)
- **Digest:** one notification listing all due items, not 100 separate pushes
- Pause/resume per item and per project. Quiet hours.
- Reminder history (fired, acknowledged, update posted Y/N)

### M13. Manpower and attendance (Phase 3)
**Purpose:** Who worked, when, and what they're owed.
- Assign people (from M2) to a project with skill and role
- Check-in / check-out with photo evidence (and optional GPS)
- **Shift configuration** (per tenant, overridable per project): name, duration, start/end time, unit price
- Shift count is calculated from attendance and can be **manually adjusted up or down with a reason**
- Release ("retire") a person from the project with a star rating and feedback

### M14. Payments and wallets (Phase 4)
**Purpose:** Track money flow simply. Not a full accounting system.
- **Wallet/ledger per money holder** (owner, TL, BP): pocket money disbursed in, expenses out, with a running balance
- **Labour payment:** pick project → payee (worker *or* labour leader/contractor) → amount → evidence (photo/audio) → **allocate** to which workers and shifts it covers
- Payable vs paid per person per project
- **General expenses:** vendor / transport / food / misc, with category, amount, receipt photo, and which wallet paid
- Project budget vs actual spend
- Entries are **immutable**: corrections happen by reversal entry, never by edit or delete

### M15. Project gallery (Phase 2 for images/video, Phase 5 for 3D)
**Purpose:** Design references and renders.
- Upload images, video and PDFs (2D designs). 3D files (`.glb`) viewable later.
- Albums: Design / Render / Reference / Final handover

### M16. Notifications (cross-cutting, Phase 1 and up)
- FCM push, an in-app notification centre, per-user preferences

### M17. Reports and handover (Phase 3, high value)
- **Daily/shift progress report PDF** for client and organizer (shareable link or WhatsApp)
- Final handover report with client sign-off
- Manpower and expense summaries

---

## 3. Recommended architecture

**Backend (Django)**
- Django 5 + DRF, PostgreSQL, Redis, Celery + Celery Beat (reminders, thumbnails, reports)
- Multi-tenancy: **shared schema with a `tenant_id` on every row**, enforced in a base queryset/manager and permission layer. Avoid schema-per-tenant (`django-tenants`), because clients and organizers span tenants.
- Auth: JWT (SimpleJWT) with short-lived access and refresh tokens. Token revocation on user disable.
- Files: S3-compatible storage (AWS S3 / Cloudflare R2 / MinIO) with **direct presigned uploads** from the phone, thumbnails generated async, served through a CDN
- **ActivityLog** (single append-only table, generic FK to subject) powers *every* timeline
- Soft delete everywhere (`is_active`, `disabled_reason`, `disabled_by`, `disabled_at`)
- Push: `firebase-admin` (FCM)
- Admin: Django Admin for super-admin and support

**Mobile (Flutter)**
- State: Riverpod. Networking: Dio. Local DB: **Drift (SQLite)** for offline-first.
- Camera: `camera` + `image` compression (target ~200–400 KB per photo)
- **Background upload queue** (`workmanager` / `background_downloader`) with retry
- Client-generated UUIDs + idempotency keys, so offline posts never duplicate
- `firebase_messaging`, `url_launcher` (call/WhatsApp), `google_maps_flutter` or `flutter_map`
- Later: `model_viewer_plus` for 3D

**Optional web view:** Clients and organizers often prefer a link to an app install. Consider a read-only web dashboard (Flutter Web or a light Django template site) in Phase 3.

---

## 4. Development timeline

Assumed team: **1 senior backend, 1–2 Flutter devs, 1 part-time UI/UX designer, part-time QA**. The timeline is in weeks. Adjust it to your team size.

| Phase | Weeks | Scope | Outcome |
|---|---|---|---|
| **0. Discovery and design** | 1–2 | Finalize this spec, data model, wireframes for 15–20 key screens, clickable prototype, API contract | Signed-off design |
| **1. MVP core tracking** | 3–10 | M1–M9, M16 (basic): auth, tenants, teams, person directory, projects, items/sub-items, photo updates (offline queue), approval, progress roll-up, timelines, comments with visibility, flags, push notifications | **Pilot on 1 real event** |
| **Pilot and stabilize** | 11–12 | Field test on a live build, fix offline/upload/battery issues, UX fixes | Production-ready core |
| **2. Field operations** | 13–17 | M10 logistics, M11 issues/announcements, M12 reminders (smart + digest), M15 gallery (images/video), templates + Excel import | Full site operations |
| **3. Manpower and reporting** | 18–22 | M13 attendance and shifts, M17 PDF reports and handover, optional web read-only view | Client-facing reports |
| **4. Finance** | 23–27 | M14 wallets, labour payments with allocation, expenses, budget vs actual | Money tracking |
| **5. Polish and extras** | 28–30+ | 3D viewer, analytics, localization, performance hardening, Play Store/App Store release | v1.0 |

**MVP in ~10 weeks, v1.0 in ~7 months.** Do not build Phases 3–5 before the pilot. Real field feedback will change them.

---

## 5. Senior engineering review

### What's strong
- **Photo-as-evidence plus approval gate** is the right core. It is cheap for the field and trustworthy for stakeholders.
- **Never hard-delete, disable with reason** is a mature call. It also makes variation and cost tracking possible.
- **Sub-item roll-up to master to project** gives real numbers instead of vibes.
- The **central person table** is the right normalization.
- You limited the scope ("hourly updated images is enough to start"). Keep that discipline.

### Blockers (solve these or the product fails in the field)
1. **Connectivity at venues.** Exhibition halls during a build are often dead zones, and 4G gets saturated. The app **must be offline-first**: capture, queue, retry and sync with no lost photos. This is the hardest engineering piece, so budget for it in the MVP. It is not optional.
2. **Upload volume and battery.** Estimate: 150 items × 1–2 photos/hr × 72 h is about **10–20k photos per project**, or 3–6 GB even after compression. You need client-side compression, thumbnails, a CDN and storage-cost planning. Phones will die over 72 h, so keep background work lean.
3. **Approval bottleneck.** One TL approving hundreds of items at 3 a.m. will become the bottleneck, and progress will look stuck. You need batch approval, delegated approvers, and the **Reported vs Approved %** split.
4. **Client sees internal data.** Without an `internal / shared` visibility flag on comments, photos and issues, a client will read TL remarks about cost, delays or their own team. Also hard-block finance and manpower from client and organizer roles at the API level.
5. **Data entry burden.** Typing 100+ items with sub-items on a phone won't happen. **Templates + Excel/BOQ import** are effectively MVP-critical.

### Loopholes and ambiguities to resolve
- **Status is overloaded.** You describe four independent dimensions: *work status*, *logistics status*, *flags* and *active/inactive*. Model them as **separate fields**. Merging them causes bugs, e.g. an item that is "Damaged" *and* "In Progress".
- **Equal-split sub-item %** misleads: "3 lights" would weigh the same as "build 10×10 wall". Add an optional weight (default equal).
- **Unit of measure vs progress.** Is "100 chairs" a single checkbox or 0–100 counts? Decide **status-only for MVP**, and add quantity-based progress later.
- **What does a disabled item do to cost?** You said disabling increases cost. You need a **Change/Variation log** (what changed, who requested, cost impact, client acknowledged). This is billable evidence, so treat it as a feature, not a side effect.
- **Does a reversed completion need re-approval?** Define who can reverse (TL only?) and whether it notifies the client.
- **Organizer cross-tenant visibility.** An organizer oversees stalls built by *different* executioners. Each executioner tenant must explicitly grant access per project. Organizers can't browse tenants.
- **Photo authenticity.** Without in-app capture enforcement, old photos can be re-posted. Stamp server receive time and device capture time, and flag gallery uploads.
- **Labour data privacy.** Storing photos, ages and phone numbers of daily labourers is personal data. Collect the minimum (age is rarely needed), get consent, and restrict access to TL/Admin.
- **Money integrity.** If wallet entries are editable, the balance can't be trusted. Use an **immutable ledger with reversals**, and store amounts as `Decimal` with a currency.
- **Payment to contractor for many workers.** A payment needs an allocation table (payment → person/shift lines), or per-person "paid" figures will never reconcile.
- **Time zones and multi-day shifts.** Shifts crossing midnight and multi-day timelines need all timestamps in UTC, displayed in venue local time.
- **Concurrency.** Two BPs updating the same item offline will conflict. Updates are append-only events, so status uses "last approved wins" plus a conflict notice.

### Overdoing (defer or cut)
- **3D object viewer**: defer to Phase 5. Store the files, and preview later.
- **Full finance module**: valuable, but it's a second product. Ship tracking first and keep finance a "simple ledger", not accounting.
- **Hourly reminders per item**: 100 items × hourly is notification spam. Use smart reminders + digest only.
- **Audio evidence for payments**: fine as a generic attachment, so don't build special flows.
- **Star ratings for labour**: keep it trivial (1–5 + text). Don't build a performance-review system.
- **Real-time websockets**: not needed for MVP. Push + pull-to-refresh is enough, with Django Channels later if clients ask for "live".

### Missing features you'll want
- **Daily progress report PDF/link** for clients (often the #1 thing clients actually look at)
- **Floor plan / zone map** with item pins (great for placement)
- **Client sign-off / handover** at completion
- **Search and filters** (by zone, status, flag, assignee)
- **Localization** (local language UI for field staff) and **currency configuration**
- **Audit log** for admin actions (user disabled, payment reversed)
- **Data export** (Excel) of items, attendance and expenses

### Success metrics for the pilot
- % of master items with an update in the last 2 h during build
- Photo upload success rate under bad network (target >99% eventual delivery)
- Time from "submitted" to "approved"
- Client opens per day / comments posted

---

## 6. Next steps
1. Confirm the open decisions in §5 (status model, weights, UoM progress, visibility rules).
2. Data model / ERD design session (next segment).
3. Wireframes for: Project dashboard, Item list, Item detail + timeline, Photo update capture, Approval queue, Issue feed.
4. Set up repos: `backend/` (Django) and `mobile/` (Flutter), CI, staging environment.
