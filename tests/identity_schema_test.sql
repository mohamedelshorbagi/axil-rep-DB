-- Constraint tests for the identity schema (AXILR-41). Each block raises if a rule is NOT enforced.
\set ON_ERROR_STOP on

-- helper: expect a statement to be rejected by a constraint or trigger
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception THEN
        -- only constraint errors and our own raised errors count; a typo must not pass as a rule
        RAISE NOTICE 'PASS %', label;
        RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END;
$$;

-- seed assertions
DO $$ BEGIN
    IF (SELECT count(*) FROM role) <> 11 THEN RAISE EXCEPTION 'FAIL expected 11 roles, got %', (SELECT count(*) FROM role); END IF;
    IF (SELECT count(*) FROM role_permission rp JOIN role r ON r.id = rp.role_id WHERE r.code = 'admin')
       <> (SELECT count(*) FROM permission) THEN RAISE EXCEPTION 'FAIL admin does not hold every permission'; END IF;
    -- the only seeded grants outside admin: the warehouse manager switches product availability (AXILR-51), tele sales review registrations (AXILR-56)
    IF EXISTS (SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
               WHERE r.code <> 'admin' AND NOT (r.code = 'warehouse_manager' AND p.code = 'catalog.availability')
                 AND NOT (r.code = 'tele_sales' AND p.code = 'registrations.review')
                 -- the grants of seed/R__role_permission_grants.sql, checked exactly in role_permission_grants_test.sql (AXILR-164)
                 AND p.code NOT IN ('decks.manage', 'deliveries.perform', 'deliveries.view', 'doctors.manage', 'doctors.view', 'employee_sales.manage', 'expenses.approve', 'expenses.submit', 'field.manage', 'field.rep', 'forecast.manage', 'forecast.view', 'fulfilment.manage', 'inventory.manage', 'inventory.view', 'marketing.manage', 'marketing.request', 'master_data.review', 'master_data.suggest', 'offers.manage', 'orders.desk', 'orders.place_for_pharmacy', 'orders.special_discount.decide', 'pharmacy_stock.record', 'pharmacy_stock.view', 'plans.edit', 'plans.review', 'points.manage', 'reports.view', 'sales_areas.manage', 'sales_areas.view', 'samples.manage', 'targets.manage', 'targets.view')
                 -- the grants of seed/R__role_permission_grants_district.sql, checked exactly in district_samples_missed_test.sql (AXILR-195)
                 AND p.code NOT IN ('district.view', 'joint_visits.manage', 'pharmacies.view', 'pharmacies.manage')) THEN
        RAISE EXCEPTION 'FAIL a non-admin role has an unexpected permission in the seed'; END IF;
    RAISE NOTICE 'PASS seed: 11 roles, admin holds all permissions, only the documented non-admin grants';
END $$;

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000001', 'Test Admin', 'Admin@Example.test');
INSERT INTO app_user (id, full_name, phone) VALUES ('00000000-0000-0000-0000-000000000002', 'Test Pharmacy', '+20000000001');

SELECT pg_temp.expect_fail($$INSERT INTO app_user (full_name) VALUES ('No contact')$$, 'user needs email or phone');
SELECT pg_temp.expect_fail($$INSERT INTO app_user (full_name, email) VALUES ('Dup', 'admin@example.test')$$, 'email unique ignoring case');
SELECT pg_temp.expect_fail($$INSERT INTO app_user (full_name, phone) VALUES ('Dup', '+20000000001')$$, 'phone unique');
SELECT pg_temp.expect_fail($$INSERT INTO app_user (full_name, email, locale) VALUES ('Bad', 'a@b.test', 'fr')$$, 'locale limited to en/ar');
SELECT pg_temp.expect_fail($$UPDATE app_user SET manager_id = id WHERE id = '00000000-0000-0000-0000-000000000001'$$, 'user cannot manage themself');
SELECT pg_temp.expect_fail($$INSERT INTO role (code, name_en, name_ar, hierarchy) VALUES ('x', 'x', 'x', 'bogus')$$, 'role hierarchy limited');

INSERT INTO user_role SELECT '00000000-0000-0000-0000-000000000001', id FROM role WHERE code = 'admin';
SELECT pg_temp.expect_fail($$INSERT INTO user_role SELECT '00000000-0000-0000-0000-000000000001', id FROM role WHERE code = 'admin'$$, 'duplicate user role rejected');

INSERT INTO user_scope (user_id, scope_type) VALUES ('00000000-0000-0000-0000-000000000001', 'global');
SELECT pg_temp.expect_fail($$INSERT INTO user_scope (user_id, scope_type) VALUES ('00000000-0000-0000-0000-000000000001', 'global')$$, 'one global scope per user');
SELECT pg_temp.expect_fail($$INSERT INTO user_scope (user_id, scope_type, scope_ref) VALUES ('00000000-0000-0000-0000-000000000001', 'global', gen_random_uuid())$$, 'global scope has no ref');
SELECT pg_temp.expect_fail($$INSERT INTO user_scope (user_id, scope_type) VALUES ('00000000-0000-0000-0000-000000000002', 'district')$$, 'district scope needs a ref');
INSERT INTO user_scope (user_id, scope_type, scope_ref) VALUES ('00000000-0000-0000-0000-000000000002', 'district', '11111111-1111-1111-1111-111111111111');
SELECT pg_temp.expect_fail($$INSERT INTO user_scope (user_id, scope_type, scope_ref) VALUES ('00000000-0000-0000-0000-000000000002', 'district', '11111111-1111-1111-1111-111111111111')$$, 'duplicate scope rejected');

INSERT INTO refresh_session (user_id, family_id, token_hash, expires_at)
VALUES ('00000000-0000-0000-0000-000000000001', gen_random_uuid(), 'hash-a', now() + interval '7 days');
SELECT pg_temp.expect_fail($$INSERT INTO refresh_session (user_id, family_id, token_hash, expires_at) VALUES ('00000000-0000-0000-0000-000000000001', gen_random_uuid(), 'hash-a', now() + interval '1 day')$$, 'refresh token hash unique');
SELECT pg_temp.expect_fail($$INSERT INTO refresh_session (user_id, family_id, token_hash, issued_at, expires_at) VALUES ('00000000-0000-0000-0000-000000000001', gen_random_uuid(), 'hash-b', now(), now() - interval '1 day')$$, 'refresh expiry after issue');

INSERT INTO password_token (user_id, purpose, token_hash, expires_at)
VALUES ('00000000-0000-0000-0000-000000000002', 'set_password', 'pt-a', now() + interval '24 hours');
SELECT pg_temp.expect_fail($$INSERT INTO password_token (user_id, purpose, token_hash, expires_at) VALUES ('00000000-0000-0000-0000-000000000002', 'other', 'pt-b', now() + interval '1 hour')$$, 'password token purpose limited');
SELECT pg_temp.expect_fail($$INSERT INTO password_token (user_id, purpose, token_hash, expires_at) VALUES ('00000000-0000-0000-0000-000000000002', 'reset_password', 'pt-a', now() + interval '1 hour')$$, 'password token hash unique');

INSERT INTO audit_log (actor_user_id, on_behalf_of_user_id, action, entity_type, entity_id, after_data)
VALUES ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 'order.create', 'order', '1', '{"k":1}');
SELECT pg_temp.expect_fail($$UPDATE audit_log SET action = 'x'$$, 'audit log rejects update');
SELECT pg_temp.expect_fail($$DELETE FROM audit_log$$, 'audit log rejects delete');
SELECT pg_temp.expect_fail($$TRUNCATE audit_log$$, 'audit log rejects truncate');

-- updated_at moves on update
DO $$
DECLARE before_ts timestamptz; after_ts timestamptz;
BEGIN
    SELECT updated_at INTO before_ts FROM app_user WHERE id = '00000000-0000-0000-0000-000000000001';
    PERFORM pg_sleep(0.05);
    UPDATE app_user SET full_name = 'Test Admin 2' WHERE id = '00000000-0000-0000-0000-000000000001';
    SELECT updated_at INTO after_ts FROM app_user WHERE id = '00000000-0000-0000-0000-000000000001';
    IF after_ts <= before_ts THEN RAISE EXCEPTION 'FAIL updated_at did not move'; END IF;
    RAISE NOTICE 'PASS updated_at moves on update';
END $$;

-- deleting a user removes its sessions, scopes, roles and tokens but keeps the audit row link blocked
SELECT pg_temp.expect_fail($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-000000000001'$$, 'user referenced by audit log cannot be deleted');
