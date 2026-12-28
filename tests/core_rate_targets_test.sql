\set ON_ERROR_STOP on
-- AXILR-200: Core Rate daily targets.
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

INSERT INTO app_user (id, full_name, email) VALUES
  ('00000000-0000-0000-0000-00000000c0a1', 'CR Manager', 'crmgr@cr.test'),
  ('00000000-0000-0000-0000-00000000c0a2', 'CR Rep', 'crrep@cr.test');

SELECT pg_temp.expect_ok($$INSERT INTO core_rate_target_default (user_id, effective_from, visits_per_day, set_by) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-01-01', 8, '00000000-0000-0000-0000-00000000c0a1')$$, 'a default daily target');
SELECT pg_temp.expect_ok($$INSERT INTO core_rate_target_default (user_id, effective_from, visits_per_day) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-02-01', 10)$$, 'a later default keeps the earlier one');
SELECT pg_temp.expect_fail($$INSERT INTO core_rate_target_default (user_id, effective_from, visits_per_day) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-01-01', 9)$$, 'one default per employee and start date');
SELECT pg_temp.expect_fail($$INSERT INTO core_rate_target_default (user_id, effective_from, visits_per_day) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-03-01', -1)$$, 'a default cannot be negative');
SELECT pg_temp.expect_ok($$INSERT INTO core_rate_target_day (user_id, day, visits, set_by) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-01-05', 0, '00000000-0000-0000-0000-00000000c0a1')$$, 'zero is a valid override');
SELECT pg_temp.expect_fail($$INSERT INTO core_rate_target_day (user_id, day, visits) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-01-05', 4)$$, 'one override per employee and date');
SELECT pg_temp.expect_fail($$INSERT INTO core_rate_target_day (user_id, day, visits) VALUES ('00000000-0000-0000-0000-00000000c0a2', '2027-01-06', -1)$$, 'an override cannot be negative');
SELECT pg_temp.expect_fail($$INSERT INTO core_rate_target_day (user_id, day, visits) VALUES (gen_random_uuid(), '2027-01-06', 4)$$, 'the employee must exist');
SELECT pg_temp.expect_fail($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-00000000c0a2'$$, 'an employee with targets is not deleted');
