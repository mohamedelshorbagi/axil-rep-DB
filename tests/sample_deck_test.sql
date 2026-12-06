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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000008a1', 'Sample Rep', 'samplerep@s.test'), ('00000000-0000-0000-0000-0000000008a2', 'Sample Mgr', 'samplemgr@s.test');
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-0000000008f1', 'Sample Doc');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000008b1', 'SL1', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('00000000-0000-0000-0000-0000000008c1', 'SP1', '00000000-0000-0000-0000-0000000008b1', 'Drug', 'دواء', 10, 12);
INSERT INTO visit (id, rep_id, doctor_id, client_visit_id, latitude, longitude, within_zone) VALUES ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008f1', gen_random_uuid(), 30, 31, true);
INSERT INTO visit_sample (id, visit_id, product_id, units) VALUES ('00000000-0000-0000-0000-000000000811', '00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-0000000008c1', 4);
INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES
  ('00000000-0000-0000-0000-0000000008d1', 'deck_version', gen_random_uuid(), 'sd/1.pdf', 'application/pdf', 100), ('00000000-0000-0000-0000-0000000008d2', 'deck_version', gen_random_uuid(), 'sd/2.pdf', 'application/pdf', 100);

-- ---- sample stock ----------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units, visit_sample_id) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'visit', -4, '00000000-0000-0000-0000-000000000811')$$, 'a rep with no samples cannot hand any out');
SELECT pg_temp.expect_ok($$INSERT INTO sample_movement (rep_id, product_id, type, units, user_id) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'allocation', 10, '00000000-0000-0000-0000-0000000008a2')$$, 'the manager allocates samples');
SELECT pg_temp.expect_eq((SELECT units FROM sample_balance WHERE rep_id = '00000000-0000-0000-0000-0000000008a1'), 10, 'the balance follows the allocation');
SELECT pg_temp.expect_ok($$INSERT INTO sample_movement (rep_id, product_id, type, units, visit_sample_id) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'visit', -4, '00000000-0000-0000-0000-000000000811')$$, 'samples handed out on a visit');
SELECT pg_temp.expect_eq((SELECT units FROM sample_balance WHERE rep_id = '00000000-0000-0000-0000-0000000008a1'), 6, 'the balance went down');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units, visit_sample_id) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'visit', -4, '00000000-0000-0000-0000-000000000811')$$, 'a sample line is handed out once');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'return', -7)$$, 'a return above the balance is refused');
SELECT pg_temp.expect_eq((SELECT units FROM sample_balance WHERE rep_id = '00000000-0000-0000-0000-0000000008a1'), 6, 'a refused movement leaves the balance');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'adjustment', 1)$$, 'an adjustment needs a note');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'allocation', -1)$$, 'an allocation adds');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units) VALUES ('00000000-0000-0000-0000-0000000008a1', '00000000-0000-0000-0000-0000000008c1', 'visit', -1)$$, 'a visit movement names its sample line');
SELECT pg_temp.expect_fail($$UPDATE sample_balance SET units = 99$$, 'nobody edits a balance by hand');
SELECT pg_temp.expect_fail($$INSERT INTO sample_balance (rep_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000008a2', '00000000-0000-0000-0000-0000000008c1', 5)$$, 'nobody creates a balance by hand');
SELECT pg_temp.expect_fail($$UPDATE sample_movement SET units = 99$$, 'the movement log is append-only');
SELECT pg_temp.expect_fail($$DELETE FROM sample_movement$$, 'movements cannot be deleted');
SELECT pg_temp.expect_fail($$TRUNCATE sample_movement$$, 'the log cannot be truncated');

-- ---- decks -----------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO deck (id, title) VALUES ('00000000-0000-0000-0000-000000000821', 'New launch')$$, 'a deck');
SELECT pg_temp.expect_fail($$INSERT INTO deck (title) VALUES ('  ')$$, 'a deck needs a title');
SELECT pg_temp.expect_ok($$INSERT INTO deck_version (id, deck_id, version_no, kind, file_id, slide_count) VALUES ('00000000-0000-0000-0000-000000000831', '00000000-0000-0000-0000-000000000821', 1, 'pdf', '00000000-0000-0000-0000-0000000008d1', 5)$$, 'a draft version');
SELECT pg_temp.expect_fail($$INSERT INTO deck_version (deck_id, version_no, kind, file_id) VALUES ('00000000-0000-0000-0000-000000000821', 1, 'pdf', '00000000-0000-0000-0000-0000000008d2')$$, 'a version number is used once per deck');
SELECT pg_temp.expect_fail($$INSERT INTO deck_version (deck_id, version_no, kind, file_id) VALUES ('00000000-0000-0000-0000-000000000821', 2, 'exe', '00000000-0000-0000-0000-0000000008d2')$$, 'an unknown file kind rejected');
SELECT pg_temp.expect_fail($$INSERT INTO slide_usage_event (visit_id, deck_version_id, slide_no, seconds, client_event_id) VALUES ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000831', 1, 30, gen_random_uuid())$$, 'a draft version is not presented');
SELECT pg_temp.expect_fail($$UPDATE deck_version SET status = 'published' WHERE id = '00000000-0000-0000-0000-000000000831'$$, 'publishing records the time');
SELECT pg_temp.expect_ok($$UPDATE deck_version SET status = 'published', published_at = now() WHERE id = '00000000-0000-0000-0000-000000000831'$$, 'a version is published');
SELECT pg_temp.expect_fail($$UPDATE deck_version SET slide_count = 9 WHERE id = '00000000-0000-0000-0000-000000000831'$$, 'a published version is locked');
SELECT pg_temp.expect_fail($$DELETE FROM deck_version WHERE id = '00000000-0000-0000-0000-000000000831'$$, 'a published version cannot be deleted');
SELECT pg_temp.expect_ok($$INSERT INTO deck_version (id, deck_id, version_no, kind, file_id) VALUES ('00000000-0000-0000-0000-000000000832', '00000000-0000-0000-0000-000000000821', 2, 'pdf', '00000000-0000-0000-0000-0000000008d2')$$, 'a change is a new version');
SELECT pg_temp.expect_ok($$DELETE FROM deck_version WHERE id = '00000000-0000-0000-0000-000000000832'$$, 'a draft can be deleted');

-- ---- slide usage -----------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO slide_usage_event (id, visit_id, deck_version_id, slide_no, seconds, client_event_id) VALUES ('00000000-0000-0000-0000-000000000841', '00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000831', 2, 45, '00000000-0000-0000-0000-000000008401')$$, 'time on a slide is recorded');
SELECT pg_temp.expect_fail($$INSERT INTO slide_usage_event (visit_id, deck_version_id, slide_no, seconds, client_event_id) VALUES ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000831', 2, 45, '00000000-0000-0000-0000-000000008401')$$, 'a retry is not stored twice');
SELECT pg_temp.expect_fail($$INSERT INTO slide_usage_event (visit_id, deck_version_id, slide_no, seconds, client_event_id) VALUES ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000831', 6, 10, gen_random_uuid())$$, 'a slide beyond the deck rejected');
SELECT pg_temp.expect_fail($$INSERT INTO slide_usage_event (visit_id, deck_version_id, slide_no, seconds, client_event_id) VALUES ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000831', 0, 10, gen_random_uuid())$$, 'slides count from 1');
SELECT pg_temp.expect_fail($$INSERT INTO slide_usage_event (visit_id, deck_version_id, slide_no, seconds, client_event_id) VALUES ('00000000-0000-0000-0000-000000000801', '00000000-0000-0000-0000-000000000831', 1, -1, gen_random_uuid())$$, 'seconds cannot be negative');
SELECT pg_temp.expect_fail($$UPDATE slide_usage_event SET seconds = 1$$, 'usage records are not edited');
