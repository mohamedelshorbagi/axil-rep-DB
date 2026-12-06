# Progress — axil-rep-DB

- Last updated: 2026-12-03
- Repository: axil-rep-DB (https://github.com/mohamedelshorbagi/axil-rep-DB)
- Source of truth for tasks: Plane project `axil-rep` (identifier `AXILR`)
- Status terms (identical in all five repos): Backlog, Ready for Development, In Progress, In Review, Changes Requested, Ready to Merge, Done, Blocked. A task is Completed only when its PR is merged into `dev`.

## Repository state
Repository has `dev` with the workflow and stack documentation. The first schema task (AXILR-41) is in progress on its branch. No CI yet. GitHub blocks force-push and deletion on `dev` only; PR-only is a team rule.

## Completed tasks
None.

## In progress
- AXILR-41 Identity schema (branch `feature/AXILR-41-identity-schema`): migration `V001__identity_schema.sql`, idempotent role/permission seed, `tests/run_tests.sh`, `docs/SCHEMA.md`, `flyway.conf`. Checks run: all migrations applied to an empty PostgreSQL 16.15, seed applied twice with identical counts (11 roles, 4 permissions, 4 grants), 21 constraint tests passed. Not run: PostgreSQL 18, Flyway (neither installed on the machine).

## Waiting for review
- AXILR-53 follow-up: seed `pricing.manage` and `master_data.manage` permissions for the BE pricing and master-data APIs (`seed/R__pricing_permissions.sql`, admin only) with a constraint test. Checks: see PR.
- AXILR-51 follow-up: seed `catalog.manage` (admin) and `catalog.availability` (admin, warehouse manager) permissions for the BE product catalog API (`seed/R__product_permissions.sql`) with a constraint test. Checks: see PR.
- AXILR-56 follow-up: seed `registrations.review` (admin, tele sales) for the BE registration review API (`seed/R__registration_permissions.sql`) with a constraint test; the identity seed test now allows this grant. Checks: see PR.
- AXILR-55 Pharmacy schema: system codes, registration requests, documents (PR to dev). See PR for checks.
- AXILR-59 Orders schema (V007): `customer_order` with readable number, nine statuses and a lifecycle trigger, totals and discount snapshot, split pre-order parent; `order_line` with requested and accepted quantity and price snapshot; `order_status_history`; `saved_cart` and `saved_cart_line`. 55 constraint checks in `tests/orders_test.sql`; whole suite passes on PostgreSQL 16 (18 not run).
- AXILR-104 Special discount request schema (V008): `special_discount_request` with one request per order (unique `order_id`), an optional note (up to 500 characters), status pending, approved or rejected, and the decision (percent up to 100, or an EGP value, always above zero) or a written rejection reason. A trigger makes a request start as pending, never move to another order, and never change once decided. Deleting an order removes its request; deleting a user keeps it. The BE copies an approved decision onto the order (`special_discount_*` columns from V007). 31 constraint checks in `tests/special_discount_request_test.sql`; whole suite passes on PostgreSQL 16 (18 not run).
- AXILR-124 File metadata and retention (V009): `stored_file` records every stored file (owner type and id, unique storage key, content type, size, uploader, created, expiry, purge mark); the bytes stay in file storage. When no expiry is given, a trigger sets it from the company setting `retention.files_years` (2 years if the setting is missing, not a number or not above zero); changing the setting later does not move expiries already set. A stored file never changes except being kept longer (expiry) or marked purged by the retention job, and a purged file is final. Indexes for one owner's files and for the retention job (expired, not yet purged). Deleting the uploader keeps the file. 41 constraint checks in `tests/stored_file_test.sql`; whole suite passes on PostgreSQL 16 (18 not run). No permissions needed.
- AXILR-106 Delivery and check-in schema (V010): `delivery_assignment` (an accepted, preparing or on-the-way order is assigned to a sales rep; one active assignment per order, a cancelled one can be replaced; statuses assigned, checked_in, delivered, cancelled; delivered and cancelled are final; a phone-generated delivery id makes marking delivered idempotent), `checkin` (position, server-measured distance, within-zone flag, a written reason required outside the zone, mock-location flag, phone check-in id for retries; append-only, only on an assigned or checked-in assignment; index for the supervisor report of far or mocked check-ins), `pod_photo` (links an assignment to a `stored_file`, one photo per file, no photo on a cancelled assignment). No cash-collected table. The 50 m radius is the existing setting `gps.sales_checkin_radius_m` (the BE does the distance and zone decision). Requiring at least one photo before delivered is left to the BE. 52 constraint checks in `tests/delivery_checkin_test.sql`; whole suite passes on PostgreSQL 16 (18 not run).
- AXILR-71 Inventory schema (V011): `stock_batch` (product, batch number unique per product, expiry date; starts empty), `stock_movement` (append-only log: receipt, issue, adjustment, return_in, write_off; signed units with the sign fixed by type, adjustments need a note, optional reference such as an order), `stock_min_level` (one per product) and `stock_reservation` (stock held for an open order; one active row per order line; active, released or fulfilled, closed ones are final). Stock changes only through movements: a movement updates its batch, a batch can never go below zero (the movement is refused and nothing changes), and the on-hand number cannot be edited directly. A reservation cannot hold more than what is on hand and not already held (two orders take turns on the same product). The log cannot be edited, deleted or truncated; deleting a user only clears who made the movement. View `product_stock` gives on hand, reserved, available and minimum per product. Left to the BE: choosing the batch (earliest expiry first), releasing reservations when an order is cancelled, and refusing an issue that would cut into other orders' reservations. 72 constraint checks in `tests/inventory_test.sql`; whole suite passes on PostgreSQL 16 (18 not run). No permissions needed here.
- AXILR-76 Doctors schema (V012): `doctor` (optional unique code, name, title, specialty, doctor class, area, contact and position, patients per week, prescriber flag, visit weekdays 1-7 and a time window that must run forward), `doctor_pharmacy` (many-to-many link, each pair once), `doctor_assignment` (one open assignment per doctor; moving a doctor ends it and opens another, history cannot be edited or deleted, a rep with assignments cannot be deleted), `rep_area` (a medical rep's areas, open or ended) and view `rep_linked_pharmacy` (distinct rep and pharmacy pairs from the rep's current active doctors, so a pharmacy linked to several of the rep's doctors counts once). A doctor's class must be of kind doctor. No bulk import (decision 2026-12-03). Left to the BE: scope checks, audit of assignment changes, change suggestions and approval. Permissions come with AXILR-77. 42 checks in `tests/doctors_test.sql`; whole suite passes on PostgreSQL 16 (18 not run).
- AXILR-108 Weekly plan schema (V013): `plan_day_type` (field, office, meeting, training, leave, holiday; only field work takes visits; a company can add types), `weekly_plan` (one per rep and week; draft, submitted, approved, rejected; draft to submitted, submitted to approved or rejected, rejected back to draft or submitted; approved is final and locks the plan; a rejection needs a reason; only a draft with no history can be deleted), `plan_day` (inside the plan's week), `plan_item` (a doctor or a linked pharmacy on a day at a time; the doctor must be assigned to the rep and the pharmacy linked to the rep's doctors when the visit is planned; each only once per day; a visit outside the doctor's usual hours keeps a reason), `plan_event` (submitted, edited, approved, rejected, reopened; append-only, changes made by the manager go in `details`). Left to the BE: the minimum reason length, week start day, writing the events, notifying the rep, unplanned visits (they belong to the visit schema, AXILR-110). 61 checks in `tests/weekly_plan_test.sql`; whole suite passes on PostgreSQL 16 (18 not run).
- AXILR-110 Visit schema (V014): `visit` (doctor XOR pharmacy, optional `plan_item_id` - empty means unplanned, GPS check-in with server-measured distance, `within_zone`, reason required outside the zone, `mock_location`, `client_visit_id` unique for idempotent sync, completion time and a signature file reference), `visit_report` (notes, next action, next visit date; assumed content, prototype not re-checked), `visit_sample` (product, units > 0, one line per product), `visit_voice_note` (stored_file reference, duration, transcript filled later, client note id). Check-in facts never change, visits are never deleted, a completed visit locks its report and samples (a voice note may still sync late). Zone radius (default 200 m) is a company setting for the BE. Sample stock/issue rules are not here. Checks run: `tests/run_tests.sh` on PG16, all passed (31 visit checks); PG18 not run.
- AXILR-111 Samples and decks (V015): `sample_balance` per rep and product (never below zero, changes only through a movement) and append-only `sample_movement` (allocation, visit hand-out linked to a `visit_sample` line once, return, adjustment with a note); `deck`, `deck_version` (draft then published and locked, file in stored_file, kind pdf/pptx/docx/image/video, slide count) and `slide_usage_event` (seconds per slide per visit, client id unique, only published versions, slide within the deck). Table names differ from the task text (`sample_allocation` is the `allocation` movement type). Who may allocate and the signature rule are BE decisions. Checks run: `tests/run_tests.sh` on PG16 all passed (34 new checks, visit test made independent of other tests); PG18 not run.
- AXILR-113 Marketing schema (V016): `marketing_request` (rep, doctor, activity, requested amount; pending to approved/rejected/cancelled, rejection needs a reason, decided requests are final), `marketing_spend` (only on an approved request, receipt as stored_file, records never edited), `linked_pharmacy_sales` (one row per pharmacy and first-of-month). ROI maths and the 'pharmacy counts once' rule are for the BE. Activity types are free text (assumption; prototype list not re-checked). Checks run: `tests/run_tests.sh` on PG16 all passed (22 new checks); PG18 not run.
- AXILR-114 Targets and expenses (V017): `target_period`, `target` (value / visits / coverage per rep and period, unique, coverage at most 100), `expense_claim` (type from expense_type, amount, date, receipt required as stored_file, submitted to approved/rejected, final once decided, facts frozen after sending). Payment is outside the system; no target alerts in V1. Checks run: `tests/run_tests.sh` on PG16 all passed (20 new checks); PG18 not run.
- AXILR-116 Returns schema (V018): `return_request` (number, pharmacy, optional source order; submitted to approved/rejected, approved to received; rejection needs a reason; replacement order link; final once rejected or received) and `return_line` (product, quantity, expiry, batch; replacement product/quantity set only when deciding; condition sellable/damaged and received quantity set only against an approved return; what was returned never changes). Stock movements and the replacement order are written by the BE. Decision is stored on the request (no separate decision table). Checks run: `tests/run_tests.sh` on PG16 all passed (26 new checks); PG18 not run.
- AXILR-118 Points, supplier invoices, offers (V019): `points_ledger` (append-only; earn needs a source and an expiry and happens once per order or invoice, redeem once per order, expire names the earned entry and happens once, adjust needs a note) with `points_balance` that never goes below zero and changes only through the ledger; `supplier_invoice` (receipt file, approve/reject, final once decided, points awarded; a repeated invoice number is indexed for a warning, not blocked); `offer` (EN/AR, time window, push or push+SMS with SMS estimate, optional area, draft to sent or cancelled, sent content frozen). Points maths, expiry job and who may approve are BE decisions. Checks run: `tests/run_tests.sh` on PG16 all passed (37 new checks); PG18 not run.
- AXILR-126 Sales areas and pharmacy assignment (V020): `sales_area` (company grouping, separate from the master-data area list), `pharmacy_sales_area` (one sales area per pharmacy), `pharmacy_assignment` (role tele_sales or sales_rep, one open per pharmacy and role, ended rows kept as history and frozen). Checks run: `tests/run_tests.sh` on PG16 all passed (18 new checks); PG18 not run.
- AXILR-50 Catalog schema: product lines and products (PR to dev). See PR for checks.
- AXILR-102 Pricing/loyalty rules and master data schema with defaults (PR to dev). See PR for checks.
- AXILR-101 Per-company settings and module flags schema (PR to dev). See PR for checks.
- AXILR-120 notification, device_token, sms_messages (V002, branch feature/AXILR-120-notifications-sms). Checks run: all migrations on empty PostgreSQL 16.15, seed twice, 33 constraint tests passed. Not run: PostgreSQL 18, Flyway.

## Blocked
None recorded. All tasks are blocked in practice until the repository has `dev` and the stack is approved.

## Merged PRs
None.

## Known issues
- Stack decisions D1-D7 approved on 2026-12-02; package versions are pinned by the scaffold task. Items marked proposed in STACK.md still need confirmation.
- BRD/SRS not yet reconciled with the Plane backlog.
- Assumed items to confirm: medical rep GPS zone 200 m; offline conflict rule.
- GitHub CI is deferred by the owner; no automatic checks run yet.

## Pending tasks (all Backlog)
| Plane ID | Task | Story | Status |
|---|---|---|---|
| AXILR-41 | Identity schema | S1.1 | Done (merged PR #4) |
| AXILR-101 | Per-company configuration schema and seed data | S1.3 | Backlog |
| AXILR-50 | Catalog schema | S2.1 | In Review |
| AXILR-102 | Pricing/loyalty rules and master data schema with defaults | S2.2 | Backlog |
| AXILR-101 | Per-company configuration schema and seed data | S1.3 | In Review |
| AXILR-50 | Catalog schema | S2.1 | Backlog |
| AXILR-102 | Pricing/loyalty rules and master data schema with defaults | S2.2 | In Review |
| AXILR-55 | Pharmacy schema: system codes, registrations, documents, areas | S3.1 | In Review |
| AXILR-59 | Orders schema | S3.2 | In Review |
| AXILR-104 | Special discount request schema | S4.2 | In Review |
| AXILR-106 | Delivery and check-in schema | S4.3 | In Review |
| AXILR-71 | Inventory schema: batches, movements, minimum levels, reservations | S5.1 | Done |
| AXILR-76 | Doctors, specialties, territories and rep assignment schema | S6.1 | Done |
| AXILR-108 | Weekly plan schema | S6.2 | Done (V013) |
| AXILR-110 | Visit schema | S7.1 | Done (V014) |
| AXILR-111 | Sample allocation and e-detailing deck/usage schema | S7.2 | Done (V015) |
| AXILR-113 | Marketing activity, spend and linked-pharmacy sales schema | S8.1 | Done (V016) |
| AXILR-114 | Targets and expenses schema | S8.2 | Done (V017) |
| AXILR-116 | Returns schema | S9.1 | Done (V018) |
| AXILR-118 | Points ledger, supplier invoices and offers schema | S9.2 | Done (V019) |
| AXILR-120 | Notifications, device tokens and SMS delivery log schema | S10.1 | In Review |
| AXILR-123 | Sync support: change tracking, client ids, reporting views/indexes | S10.2 | Backlog |

## Next recommended tasks
Foundation first, after the scaffold/stack approval and `dev` exist: the tasks of story S1.1 for this repo (AXILR-41 Identity schema: users, roles, permissions, scopes, sessions, audit log), then the rest in story order. Respect dependencies: a DB schema task precedes its BE task, which precedes its client tasks.
