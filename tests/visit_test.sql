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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000007a1', 'Visit Rep', 'visitrep@v.test');
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-0000000007f1', 'Visit Doc');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000007e1', 'VT-PH1', 'Visit Pharmacy');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000007b1', 'VL1', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('00000000-0000-0000-0000-0000000007c1', 'VP1', '00000000-0000-0000-0000-0000000007b1', 'Sample drug', 'دواء', 10, 12);
INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES
  ('00000000-0000-0000-0000-0000000007d1', 'visit_voice_note', '00000000-0000-0000-0000-000000000701', 'vt/a.m4a', 'audio/mp4', 100),
  ('00000000-0000-0000-0000-0000000007d2', 'visit_signature', '00000000-0000-0000-0000-000000000701', 'vt/sig.png', 'image/png', 100),
  ('00000000-0000-0000-0000-0000000007d3', 'visit_voice_note', '00000000-0000-0000-0000-000000000701', 'vt/b.m4a', 'audio/mp4', 100);

-- ---- check-in --------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO visit (id, rep_id, doctor_id, client_visit_id, latitude, longitude, distance_m, within_zone) VALUES
  ('00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', '00000000-0000-0000-0000-000000007001', 30.04, 31.23, 50, true)$$, 'a rep checks in at a doctor');
SELECT pg_temp.expect_eq((SELECT count(*) FROM visit WHERE status = 'checked_in' AND rep_id = '00000000-0000-0000-0000-0000000007a1'), 1, 'a visit starts checked in');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id, latitude, longitude, within_zone) VALUES ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', '00000000-0000-0000-0000-000000007001', 30, 31, true)$$, 'the same client id is not stored twice');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, client_visit_id, latitude, longitude, within_zone) VALUES ('00000000-0000-0000-0000-0000000007a1', gen_random_uuid(), 30, 31, true)$$, 'a visit needs a doctor or a pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, pharmacy_id, client_visit_id, latitude, longitude, within_zone) VALUES ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', '00000000-0000-0000-0000-0000000007e1', gen_random_uuid(), 30, 31, true)$$, 'not both a doctor and a pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', gen_random_uuid(), 30, 31, 900, false)$$, 'a check-in outside the zone needs a reason');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id, latitude, longitude, distance_m, within_zone, reason) VALUES ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', gen_random_uuid(), 30, 31, 900, false, '   ')$$, 'a blank reason does not count');
SELECT pg_temp.expect_ok($$INSERT INTO visit (id, rep_id, pharmacy_id, client_visit_id, latitude, longitude, distance_m, within_zone, reason, mock_location) VALUES
  ('00000000-0000-0000-0000-000000000702', '00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007e1', gen_random_uuid(), 30.1, 31.3, 900, false, 'Clinic moved', true)$$, 'a far, mocked check-in with a reason is kept');
SELECT pg_temp.expect_eq((SELECT count(*) FROM visit WHERE (NOT within_zone OR mock_location) AND rep_id = '00000000-0000-0000-0000-0000000007a1'), 1, 'the supervisor list finds the flagged visit');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id, latitude, longitude, within_zone) VALUES ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', gen_random_uuid(), 91, 31, true)$$, 'latitude out of range rejected');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id, latitude, longitude, within_zone, status) VALUES ('00000000-0000-0000-0000-0000000007a1', '00000000-0000-0000-0000-0000000007f1', gen_random_uuid(), 30, 31, true, 'completed')$$, 'completed needs its completion time');
SELECT pg_temp.expect_fail($$UPDATE visit SET latitude = 31 WHERE id = '00000000-0000-0000-0000-000000000701'$$, 'the check-in position cannot be changed');
SELECT pg_temp.expect_fail($$UPDATE visit SET within_zone = false, reason = 'x' WHERE id = '00000000-0000-0000-0000-000000000701'$$, 'the zone result cannot be changed');
SELECT pg_temp.expect_fail($$UPDATE visit SET mock_location = true WHERE id = '00000000-0000-0000-0000-000000000701'$$, 'the mock flag cannot be cleared or set later');
SELECT pg_temp.expect_fail($$DELETE FROM visit WHERE id = '00000000-0000-0000-0000-000000000702'$$, 'a visit cannot be deleted');

-- ---- report, samples, voice notes ------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO visit_report (visit_id, notes, next_visit_date) VALUES ('00000000-0000-0000-0000-000000000701', 'Discussed the new line', '2026-12-20')$$, 'a call report');
SELECT pg_temp.expect_fail($$INSERT INTO visit_report (visit_id, notes) VALUES ('00000000-0000-0000-0000-000000000701', 'second')$$, 'one report per visit');
SELECT pg_temp.expect_ok($$INSERT INTO visit_sample (visit_id, product_id, units) VALUES ('00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007c1', 3)$$, 'a sample handed over');
SELECT pg_temp.expect_fail($$INSERT INTO visit_sample (visit_id, product_id, units) VALUES ('00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007c1', 1)$$, 'one line per product per visit');
SELECT pg_temp.expect_fail($$INSERT INTO visit_sample (visit_id, product_id, units) VALUES ('00000000-0000-0000-0000-000000000702', '00000000-0000-0000-0000-0000000007c1', 0)$$, 'sample units must be positive');
SELECT pg_temp.expect_ok($$INSERT INTO visit_voice_note (id, visit_id, file_id, duration_s, client_note_id) VALUES ('00000000-0000-0000-0000-000000000711', '00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007d1', 20, '00000000-0000-0000-0000-000000007101')$$, 'a voice note');
SELECT pg_temp.expect_fail($$INSERT INTO visit_voice_note (visit_id, file_id) VALUES ('00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007d1')$$, 'a file is one voice note only');
SELECT pg_temp.expect_fail($$INSERT INTO visit_voice_note (visit_id, file_id, client_note_id) VALUES ('00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007d3', '00000000-0000-0000-0000-000000007101')$$, 'a voice note retry is not stored twice');

-- ---- completing locks the visit --------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$UPDATE visit SET status = 'completed', completed_at = now(), signature_file_id = '00000000-0000-0000-0000-0000000007d2' WHERE id = '00000000-0000-0000-0000-000000000701'$$, 'a visit is completed with the signature');
SELECT pg_temp.expect_fail($$UPDATE visit SET status = 'checked_in', completed_at = NULL WHERE id = '00000000-0000-0000-0000-000000000701'$$, 'a completed visit is locked');
SELECT pg_temp.expect_fail($$UPDATE visit_report SET notes = 'changed' WHERE visit_id = '00000000-0000-0000-0000-000000000701'$$, 'a completed visit report is locked');
SELECT pg_temp.expect_fail($$DELETE FROM visit_sample WHERE visit_id = '00000000-0000-0000-0000-000000000701'$$, 'samples of a completed visit are locked');
SELECT pg_temp.expect_ok($$UPDATE visit_voice_note SET transcript = 'text' WHERE id = '00000000-0000-0000-0000-000000000711'$$, 'a transcript can be filled in later');
SELECT pg_temp.expect_ok($$INSERT INTO visit_voice_note (visit_id, file_id) VALUES ('00000000-0000-0000-0000-000000000701', '00000000-0000-0000-0000-0000000007d3')$$, 'a voice note can sync after completion');
SELECT pg_temp.expect_fail($$DELETE FROM visit_voice_note WHERE id = '00000000-0000-0000-0000-000000000711'$$, 'a voice note of a completed visit is not deleted');
SELECT pg_temp.expect_fail($$DELETE FROM doctor WHERE id = '00000000-0000-0000-0000-0000000007f1'$$, 'a doctor with visits cannot be deleted');
