# Schema — axil-rep-DB

Plain SQL, lower_snake_case, forward-only Flyway migrations in `migrations/`, repeatable reference data in `seed/`. Every table below is created by the task named next to it.

## Identity (AXILR-41, `migrations/V001__identity_schema.sql`)
| Table | Purpose |
|---|---|
| `role` | The 11 roles: bu_manager, area_manager, district_manager, medical_rep, sales_manager, sales_supervisor, sales_rep, tele_sales, warehouse_manager, admin, pharmacy. `hierarchy` is medical, sales, warehouse, pharmacy or admin; the medical and sales hierarchies are separate and admin sees everything. |
| `permission`, `role_permission` | Permission catalogue and grants. The seed grants every permission to admin only; later tasks add their own permissions and grants in their own repeatable seed files. |
| `app_user` | Staff sign in by email, pharmacies by phone; at least one is required. Email is unique ignoring case, phone is unique. `manager_id` records who a user reports to. Stores only a password hash. |
| `user_role` | A user can hold several roles (the field app switches between medical and sales). |
| `user_scope` | Data scope per user: global, business_unit, area, district, territory, warehouse or pharmacy. `scope_ref` has no foreign key yet because the target tables arrive in later tasks. |
| `refresh_session` | Rotating refresh tokens (hash only) grouped by `family_id`, so reuse of an old token can revoke the family. |
| `password_token` | Single-use set/reset password links (hash only). Validity comes from per-company configuration in the BE (default 24 hours). |
| `audit_log` | Append only: update, delete and truncate are rejected by triggers. `on_behalf_of_user_id` records "done by manager for rep". |
| `notification` | In-app inbox (V002): bilingual title/body, optional `ref_type`+`ref_id` deep link, `read_at`. Deleted with the user. |
| `device_token` | Push tokens per user (android, ios, web); a token is unique. |
| `sms_messages` | Separate SMS log: one row per outgoing SMS with provider, status (queued, sent, delivered, failed), attempts and timestamps. Kept when the user is deleted. `pharmacy_id` has no foreign key until AXILR-55. Per-pharmacy SMS switches come with AXILR-148. |
| `product_line` | Product lines (bilingual, active, sort order). Starts empty: each company loads its own lines. |
| `product` | Unique `code`, line, bilingual name/description/use/how-to/storage, dose, pack, pharmacy and public price (EGP, non-negative), product discount percent (0-100), `availability_override` (auto, available, unavailable). Stock-based availability comes from the inventory schema (AXILR-71). |
| `pricing_rule` | Editable pricing and loyalty numbers: cash discount 2 %, special-discount threshold EGP 5,000, EGP 0.10 per point, 1 point per EGP 10, points expire after 12 months. Seed never overwrites edits. |
| `area`, `specialty`, `customer_class`, `expense_type` | Master data, bilingual, with `active` flag. `area` can nest (`parent_id`). `customer_class` has `kind` doctor or pharmacy. Tables start empty: each company supplies its own values. Product lines are in the catalog schema. |
| `company_setting` | Key/value settings per deployment (branding, locale, auth, GPS zones, validation, retention). Keys are `group.name`. Assumed values (200 m medical zone, 10-char rejection reason, server-wins offline rule) are marked ASSUMED in the seed description. |
| `app_module` | Module on/off flags shown in the web menu and the admin module screen. Seed: `seed/R__company_defaults.sql` inserts missing rows only and never overwrites edits. |
| (seed) `sms.view`, `sms.resend` | Permissions for the SMS report and resend endpoints of the BE (AXILR-94); `seed/R__sms_permissions.sql`, held by admin only. |
| (seed) `pricing.manage`, `master_data.manage` | Permissions for the pricing-rule and master-data admin APIs of the BE (AXILR-53); `seed/R__pricing_permissions.sql`, held by admin only. |
| (seed) `catalog.manage`, `catalog.availability` | Permissions for the product catalog API of the BE (AXILR-51); `seed/R__product_permissions.sql`. `catalog.manage` is admin only; `catalog.availability` goes to admin and warehouse manager. |
| (seed) `registrations.review` | Permission to view, accept and reject pharmacy registration requests (AXILR-56); `seed/R__registration_permissions.sql`, held by admin and tele sales. |
| `pharmacy` | One row per pharmacy with a unique `system_code`, owner, phone, license, commercial register, tax number, area, address, coordinates (both or neither), class, `app_registered` and its own sign-in account `app_user_id` (one account per pharmacy). |
| `registration_request` | Pending, approved or rejected request. Links to an existing pharmacy code (`pharmacy_id`) or carries the details of a new pharmacy. A rejection needs a reason, a decision needs `reviewed_at`, and only one pending request is allowed per existing pharmacy. |
| `pharmacy_document` | License, commercial register, tax card or other file references (`storage_ref`) for a pharmacy or a request. File metadata and retention come with AXILR-124. |

## Orders (AXILR-59, `migrations/V007__orders.sql`)
| Table | Purpose |
|---|---|
| `customer_order` | One order. `order_no` is the readable number (identity, never reused). `status` is one of preorder, requested, awaiting, accepted, preparing, ontheway, delivered, cancelled, rejected. `payment_method` is cash or credit. `parent_order_id` links the pre-order part of a split order to the order it came from (same pharmacy, one level only). Totals snapshot: gross, product discount, cash discount (cash only), special discount (kind percent or egp, value, amount, who and when), points used and their value, net. A rejected order needs a reason. `placed_by_rep` marks an order a sales rep placed on the pharmacy's behalf. |
| `order_line` | One row per product in an order: quantity requested and quantity accepted (tele sales may lower it, 0 removes the line from fulfilment), and the price snapshot (list price, product discount percent, net unit price) so later price changes never touch an old order. |
| `order_status_history` | Every status change with who made it and why. Written by the BE. |
| `saved_cart`, `saved_cart_line` | A cart a pharmacy keeps for later or reorder; names are unique per pharmacy ignoring case and spaces. The live cart stays on the device. |

Lifecycle, enforced by a trigger on `customer_order`: a new order starts as requested or preorder. preorder goes to requested (stock arrived) or cancelled. requested goes to awaiting (special discount asked), accepted, rejected or cancelled. awaiting goes back to requested once the sales manager decides, or to rejected or cancelled. accepted goes to preparing, then ontheway, then delivered. Cancel is not possible after accepted. delivered, cancelled and rejected are final. Stock reservation, the delivery record and points are separate tasks (AXILR-71, 106, 118).

## District manager, samples and missed visits (AXILR-195, `migrations/V027__district_samples_missed_visits.sql`)
| Table or object | Purpose |
|---|---|
| `app_user_manager_loop` trigger | Nobody can be managed by someone who reports to them. Approvals go to the direct manager and anyone above can step in, so the tree must have no loop. |
| `app_user.last_sync_at` | When the rep's phone last synced (district dashboard). |
| `sample_allocation` | Units of a product planned for a rep in a month (first of month, 0 or more). Handing them over is still a `sample_movement`. |
| `sample_request` | A rep asks for more units: pending, then approved or rejected (reason required). The first decision is final; only a pending request can be withdrawn. `client_request_id` makes a retry safe. |
| `sample_movement.sample_request_id` | The allocation movement that fills an approved request: once per request, same rep, product and units. |
| `joint_visit.requested_for`, `proposed_for` | The time the rep asked for and another time the manager offers. Both change only while the request is open. The web app's "pending" is `requested` and "confirmed" is `accepted`. |
| `product_line_target` | Sales value per rep, product line and target period, next to the overall `target` (whose key is unchanged). |
| `plan_item_missed`, `mark_missed_visits(day)` | A planned visit of an approved plan with no visit is marked missed by the morning job (repeatable, returns how many were new). The rep adds a reason; a visit on the same plan item that arrives later, for example offline, clears the mark. Rows are never deleted. |

Settings added: `locale.time_zone` (default Africa/Cairo) and `visits.missed_mark_hour` (default 6), read by the backend job that calls `mark_missed_visits` for the previous local day.

## Joined visits (AXILR-199, `migrations/V029__joined_visits.sql`)
- `joint_visit` is the participant list. The owner (plan or visit `rep_id`) is not listed; rows that are `accepted` or `done` took part, so type = 1 + participants (view `visit_participant`). `source` is `rep_request` or `manager_join`; `left` is new.
- At most two participants, nobody twice, only managers above the owner, no change once the visit is completed, no two visits of a manager at the same start time (checked when joining and when a manager plans their own).
- `plan_item` can be moved (`change_reason`) or cancelled (`cancelled_at`, `cancel_reason`), also in an approved plan; not once made or marked missed. A move stays inside the plan's week.
- A District or Area Manager may plan doctors of the reps below them and records that visit with `visit.check_in_method = 'manual'` (no position).
- Removing a planned visit from a draft or sent plan releases its participants; the backend re-adds them when it rewrites a plan.
- Rows that existed before are not re-checked; accepted and done ones count as participants.

## Core Rate targets (AXILR-200, `migrations/V030__core_rate_targets.sql`)
- `core_rate_target_default` (`user_id`, `effective_from`, `visits_per_day`): the daily target from a date onward.
- `core_rate_target_day` (`user_id`, `day`, `visits`): the target of one date. Both allow zero.
- A day's target (backend rule): the override; else 0 on a day planned as other than field work; else the latest default that has started; else 0.

## Conventions
- Primary keys are `uuid` (`gen_random_uuid()`), except `audit_log` which uses an identity `bigint`.
- Timestamps are `timestamptz`. `updated_at` is maintained by the `set_updated_at()` trigger function.
- Seed files are idempotent (`ON CONFLICT`) and contain no company data.
