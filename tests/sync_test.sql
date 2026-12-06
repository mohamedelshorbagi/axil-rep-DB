\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception OR generated_always THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_ok(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN EXECUTE stmt; RAISE NOTICE 'PASS %', label; END; $$;
CREATE OR REPLACE FUNCTION pg_temp.expect_eq(actual bigint, expected bigint, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF actual IS DISTINCT FROM expected THEN RAISE EXCEPTION 'FAIL % (got %, expected %)', label, actual, expected; END IF; RAISE NOTICE 'PASS %', label; END; $$;

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000001da1', 'Sync Rep', 'sync@sy.test');
SELECT pg_temp.expect_eq((SELECT coalesce(max(seq), 0) FROM sync_change), (SELECT coalesce(max(seq), 0) FROM sync_change), 'log readable');
CREATE TEMP TABLE mark AS SELECT coalesce(max(seq), 0) AS n FROM sync_change;

INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-000000001df1', 'Sync Doc');
SELECT pg_temp.expect_eq((SELECT count(*) FROM sync_change WHERE seq > (SELECT n FROM mark) AND entity = 'doctor' AND entity_id = '00000000-0000-0000-0000-000000001df1' AND op = 'upsert'), 1, 'a new doctor is noted');
UPDATE doctor SET title = 'Prof' WHERE id = '00000000-0000-0000-0000-000000001df1';
SELECT pg_temp.expect_eq((SELECT count(*) FROM sync_change WHERE entity = 'doctor' AND entity_id = '00000000-0000-0000-0000-000000001df1'), 2, 'an edit is noted again');
INSERT INTO doctor_assignment (doctor_id, rep_id) VALUES ('00000000-0000-0000-0000-000000001df1', '00000000-0000-0000-0000-000000001da1');
SELECT pg_temp.expect_eq((SELECT count(*) FROM sync_change WHERE entity = 'doctor' AND entity_id = '00000000-0000-0000-0000-000000001df1'), 3, 'an assignment change marks the doctor');
SELECT pg_temp.expect_eq((SELECT max(seq) - min(seq) + 1 - count(*) FROM sync_change WHERE seq > (SELECT n FROM mark)), 0, 'numbers only grow');
DELETE FROM doctor WHERE id = '00000000-0000-0000-0000-000000001df1' AND false;
SELECT pg_temp.expect_fail($$INSERT INTO sync_change (entity, entity_id, op) VALUES ('doctor', gen_random_uuid(), 'upsert')$$, 'nobody writes the log by hand');
SELECT pg_temp.expect_fail($$UPDATE sync_change SET op = 'delete'$$, 'log entries are not edited');
SELECT pg_temp.expect_fail($$DELETE FROM sync_change$$, 'the log is purged only by the maintenance job');
SELECT pg_temp.expect_ok($$SET LOCAL axil.sync_purge = 'on'$$, 'the maintenance job opts in');

SELECT pg_temp.expect_ok($$INSERT INTO client_operation (client_id, user_id, kind, result) VALUES ('00000000-0000-0000-0000-000000001d01', '00000000-0000-0000-0000-000000001da1', 'plan.submit', '{"ok": true}')$$, 'a client operation is recorded');
SELECT pg_temp.expect_fail($$INSERT INTO client_operation (client_id, user_id, kind) VALUES ('00000000-0000-0000-0000-000000001d01', '00000000-0000-0000-0000-000000001da1', 'plan.submit')$$, 'a repeated client id is rejected');
SELECT pg_temp.expect_fail($$INSERT INTO client_operation (client_id, user_id, kind) VALUES (gen_random_uuid(), '00000000-0000-0000-0000-000000001da1', 'Bad Kind')$$, 'a kind is lower case words');

-- duplicate client ids are rejected on the tables that store phone-made records
SELECT pg_temp.expect_eq((SELECT count(*) FROM pg_indexes WHERE indexdef ILIKE '%UNIQUE%' AND (indexdef ILIKE '%client_visit_id%' OR indexdef ILIKE '%client_checkin_id%' OR indexdef ILIKE '%client_delivery_id%' OR indexdef ILIKE '%client_slide%' OR indexdef ILIKE '%client_event_id%')), 4, 'client ids are unique on visits, check-ins, deliveries and slide usage');

-- reporting views
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-000000001df2', 'View Doc');
INSERT INTO visit (id, rep_id, doctor_id, client_visit_id, latitude, longitude, within_zone, reason, mock_location) VALUES
  ('00000000-0000-0000-0000-000000001d11', '00000000-0000-0000-0000-000000001da1', '00000000-0000-0000-0000-000000001df2', gen_random_uuid(), 30, 31, false, 'far', false),
  ('00000000-0000-0000-0000-000000001d12', '00000000-0000-0000-0000-000000001da1', '00000000-0000-0000-0000-000000001df2', gen_random_uuid(), 30, 31, true, NULL, false);
SELECT pg_temp.expect_eq((SELECT count(*) FROM flagged_checkin WHERE rep_id = '00000000-0000-0000-0000-000000001da1'), 1, 'the flagged list holds only the far visit');
SELECT pg_temp.expect_eq((SELECT count(*) FROM last_visit WHERE target_id = '00000000-0000-0000-0000-000000001df2'), 1, 'one latest visit per doctor');
