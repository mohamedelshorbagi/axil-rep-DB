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

## Conventions
- Primary keys are `uuid` (`gen_random_uuid()`), except `audit_log` which uses an identity `bigint`.
- Timestamps are `timestamptz`. `updated_at` is maintained by the `set_updated_at()` trigger function.
- Seed files are idempotent (`ON CONFLICT`) and contain no company data.
