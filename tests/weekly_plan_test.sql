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

INSERT INTO app_user (id, full_name, email) VALUES
  ('00000000-0000-0000-0000-0000000006a1', 'Plan Rep', 'planrep@wp.test'), ('00000000-0000-0000-0000-0000000006a2', 'Other Rep', 'otherrep@wp.test'),
  ('00000000-0000-0000-0000-0000000006a3', 'Plan Manager', 'planmgr@wp.test');
INSERT INTO doctor (id, full_name) VALUES
  ('00000000-0000-0000-0000-0000000006f1', 'Plan Doc 1'), ('00000000-0000-0000-0000-0000000006f2', 'Plan Doc 2'), ('00000000-0000-0000-0000-0000000006f3', 'Unassigned Doc');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000006e1', 'WP-PH1', 'Linked'), ('00000000-0000-0000-0000-0000000006e2', 'WP-PH2', 'Not linked');
INSERT INTO doctor_assignment (doctor_id, rep_id) VALUES
  ('00000000-0000-0000-0000-0000000006f1', '00000000-0000-0000-0000-0000000006a1'), ('00000000-0000-0000-0000-0000000006f2', '00000000-0000-0000-0000-0000000006a1');
INSERT INTO doctor_pharmacy (doctor_id, pharmacy_id) VALUES ('00000000-0000-0000-0000-0000000006f1', '00000000-0000-0000-0000-0000000006e1');

-- ---- day types -------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_eq((SELECT count(*) FROM plan_day_type WHERE allows_visits), 1, 'only field work takes visits');
SELECT pg_temp.expect_ok($$INSERT INTO plan_day_type (code, name_en, name_ar, allows_visits) VALUES ('conference', 'Conference', 'مؤتمر', false)$$, 'a company can add a day type');
SELECT pg_temp.expect_fail($$INSERT INTO plan_day_type (code, name_en, name_ar, allows_visits) VALUES ('Bad Code', 'x', 'x', false)$$, 'a day type code is lower case words');

-- ---- plans -----------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO weekly_plan (id, rep_id, week_start) VALUES ('00000000-0000-0000-0000-000000000601', '00000000-0000-0000-0000-0000000006a1', '2026-12-06')$$, 'a rep starts a plan for a week');
SELECT pg_temp.expect_eq((SELECT count(*) FROM weekly_plan WHERE status = 'draft'), 1, 'a plan starts as a draft');
SELECT pg_temp.expect_fail($$INSERT INTO weekly_plan (rep_id, week_start) VALUES ('00000000-0000-0000-0000-0000000006a1', '2026-12-06')$$, 'one plan per rep and week');
SELECT pg_temp.expect_ok($$INSERT INTO weekly_plan (rep_id, week_start) VALUES ('00000000-0000-0000-0000-0000000006a1', '2026-12-13'), ('00000000-0000-0000-0000-0000000006a2', '2026-12-06')$$, 'another week and another rep are separate plans');
SELECT pg_temp.expect_fail($$INSERT INTO weekly_plan (rep_id, week_start, status) VALUES ('00000000-0000-0000-0000-0000000006a2', '2026-12-20', 'done')$$, 'an unknown status rejected');
SELECT pg_temp.expect_fail($$INSERT INTO weekly_plan (rep_id, week_start, status) VALUES ('00000000-0000-0000-0000-0000000006a2', '2026-12-20', 'submitted')$$, 'a submitted plan needs its submit time');
SELECT pg_temp.expect_fail($$INSERT INTO weekly_plan (rep_id, week_start, status, submitted_at, decided_at, reject_reason) VALUES ('00000000-0000-0000-0000-0000000006a2', '2026-12-20', 'rejected', now(), now(), '  ')$$, 'a rejection needs a reason');

-- ---- days and visits -------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO plan_day (plan_id, day, day_type) VALUES
  ('00000000-0000-0000-0000-000000000601', '2026-12-06', 'field'), ('00000000-0000-0000-0000-000000000601', '2026-12-07', 'field'), ('00000000-0000-0000-0000-000000000601', '2026-12-08', 'leave')$$, 'days with a type');
SELECT pg_temp.expect_fail($$INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-13')$$, 'a day outside the week rejected');
SELECT pg_temp.expect_fail($$INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-05')$$, 'a day before the week rejected');
SELECT pg_temp.expect_fail($$INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-06')$$, 'a day is planned once');
SELECT pg_temp.expect_fail($$INSERT INTO plan_day (plan_id, day, day_type) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-09', 'nothing')$$, 'an unknown day type rejected');
SELECT pg_temp.expect_fail($$DELETE FROM plan_day_type WHERE code = 'leave'$$, 'a day type in use cannot be deleted');

SELECT pg_temp.expect_ok($$INSERT INTO plan_item (id, plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000611', '00000000-0000-0000-0000-000000000601', '2026-12-06', '10:00', '00000000-0000-0000-0000-0000000006f1')$$, 'a visit to an assigned doctor');
SELECT pg_temp.expect_ok($$INSERT INTO plan_item (plan_id, day, visit_time, pharmacy_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-06', '12:00', '00000000-0000-0000-0000-0000000006e1')$$, 'a visit to a linked pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-06', '11:00', '00000000-0000-0000-0000-0000000006f3')$$, 'a doctor nobody assigned to the rep cannot be planned');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, pharmacy_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-07', '11:00', '00000000-0000-0000-0000-0000000006e2')$$, 'a pharmacy not linked to the rep cannot be planned');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-06', '11:00')$$, 'a visit needs a doctor or a pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id, pharmacy_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-06', '11:00', '00000000-0000-0000-0000-0000000006f2', '00000000-0000-0000-0000-0000000006e1')$$, 'a visit cannot be both');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-06', '15:00', '00000000-0000-0000-0000-0000000006f1')$$, 'the same doctor twice on a day rejected');
SELECT pg_temp.expect_ok($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-07', '15:00', '00000000-0000-0000-0000-0000000006f1')$$, 'the same doctor on another day');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-08', '10:00', '00000000-0000-0000-0000-0000000006f2')$$, 'no visits on a leave day');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-09', '10:00', '00000000-0000-0000-0000-0000000006f2')$$, 'no visit on a day that is not in the plan');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id, outside_hours) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-07', '22:00', '00000000-0000-0000-0000-0000000006f2', true)$$, 'outside the usual hours needs a reason');
SELECT pg_temp.expect_ok($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id, outside_hours, outside_reason) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-07', '22:00', '00000000-0000-0000-0000-0000000006f2', true, 'Doctor asked for the evening')$$, 'outside the usual hours with a reason');
SELECT pg_temp.expect_ok($$UPDATE plan_item SET visit_time = '10:30' WHERE id = '00000000-0000-0000-0000-000000000611'$$, 'a visit time can change while the plan is open');
SELECT pg_temp.expect_ok($$DELETE FROM plan_item WHERE plan_id = '00000000-0000-0000-0000-000000000601' AND day = '2026-12-07' AND visit_time = '15:00'$$, 'a visit can be removed while the plan is open');

-- ---- approval flow and locking ---------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$UPDATE weekly_plan SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000006a3', decided_at = now() WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a draft cannot be approved without being submitted');
SELECT pg_temp.expect_ok($$UPDATE weekly_plan SET status = 'submitted', submitted_at = now() WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a draft is submitted');
SELECT pg_temp.expect_ok($$INSERT INTO plan_event (plan_id, event, actor_id) VALUES ('00000000-0000-0000-0000-000000000601', 'submitted', '00000000-0000-0000-0000-0000000006a1')$$, 'the submission is recorded');
SELECT pg_temp.expect_ok($$UPDATE plan_item SET visit_time = '11:00' WHERE id = '00000000-0000-0000-0000-000000000611'$$, 'the manager can edit a submitted plan');
SELECT pg_temp.expect_fail($$UPDATE weekly_plan SET week_start = '2026-12-13' WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a plan cannot move to another week');
SELECT pg_temp.expect_fail($$UPDATE weekly_plan SET status = 'rejected', decided_by = '00000000-0000-0000-0000-0000000006a3', decided_at = now() WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a rejection without a reason refused');
SELECT pg_temp.expect_ok($$UPDATE weekly_plan SET status = 'rejected', decided_by = '00000000-0000-0000-0000-0000000006a3', decided_at = now(), reject_reason = 'Too few visits to class A doctors' WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a manager rejects with a reason');
SELECT pg_temp.expect_ok($$INSERT INTO plan_event (plan_id, event, actor_id, reason) VALUES ('00000000-0000-0000-0000-000000000601', 'rejected', '00000000-0000-0000-0000-0000000006a3', 'Too few visits to class A doctors')$$, 'the rejection is recorded');
SELECT pg_temp.expect_fail($$INSERT INTO plan_event (plan_id, event, actor_id) VALUES ('00000000-0000-0000-0000-000000000601', 'rejected', '00000000-0000-0000-0000-0000000006a3')$$, 'a rejection event needs a reason');
SELECT pg_temp.expect_fail($$INSERT INTO plan_event (plan_id, event) VALUES ('00000000-0000-0000-0000-000000000601', 'vanished')$$, 'an unknown event rejected');
SELECT pg_temp.expect_ok($$UPDATE plan_item SET visit_time = '10:00' WHERE id = '00000000-0000-0000-0000-000000000611'$$, 'the rep edits a rejected plan');
SELECT pg_temp.expect_ok($$UPDATE weekly_plan SET status = 'submitted', submitted_at = now(), decided_by = NULL, decided_at = NULL, reject_reason = NULL WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a rejected plan is sent again');
SELECT pg_temp.expect_ok($$UPDATE weekly_plan SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000006a3', decided_at = now() WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'a manager approves');
SELECT pg_temp.expect_ok($$INSERT INTO plan_event (plan_id, event, actor_id, details) VALUES ('00000000-0000-0000-0000-000000000601', 'approved', '00000000-0000-0000-0000-0000000006a3', '{"changes": 1}')$$, 'the approval is recorded with its changes');

SELECT pg_temp.expect_fail($$UPDATE plan_item SET visit_time = '09:00' WHERE id = '00000000-0000-0000-0000-000000000611'$$, 'an approved plan: visit time locked');
SELECT pg_temp.expect_fail($$DELETE FROM plan_item WHERE id = '00000000-0000-0000-0000-000000000611'$$, 'an approved plan: visits cannot be removed');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-000000000601', '2026-12-07', '09:00', '00000000-0000-0000-0000-0000000006f1')$$, 'an approved plan: no new visits');
SELECT pg_temp.expect_fail($$UPDATE plan_day SET day_type = 'office' WHERE plan_id = '00000000-0000-0000-0000-000000000601' AND day = '2026-12-06'$$, 'an approved plan: day type locked');
SELECT pg_temp.expect_fail($$DELETE FROM plan_day WHERE plan_id = '00000000-0000-0000-0000-000000000601' AND day = '2026-12-08'$$, 'an approved plan: days cannot be removed');
SELECT pg_temp.expect_fail($$UPDATE weekly_plan SET status = 'draft' WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'an approved plan cannot go back');
SELECT pg_temp.expect_fail($$UPDATE weekly_plan SET reject_reason = 'late note' WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'an approved plan: nothing changes');
SELECT pg_temp.expect_fail($$DELETE FROM weekly_plan WHERE id = '00000000-0000-0000-0000-000000000601'$$, 'an approved plan cannot be deleted');

-- ---- history is kept -------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_eq((SELECT count(*) FROM plan_event WHERE plan_id = '00000000-0000-0000-0000-000000000601'), 3, 'three events kept');
SELECT pg_temp.expect_fail($$UPDATE plan_event SET reason = 'edited' WHERE plan_id = '00000000-0000-0000-0000-000000000601'$$, 'history cannot be edited');
SELECT pg_temp.expect_fail($$DELETE FROM plan_event WHERE plan_id = '00000000-0000-0000-0000-000000000601'$$, 'history cannot be deleted');
SELECT pg_temp.expect_fail($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-0000000006a1'$$, 'a rep with plans cannot be deleted');
SELECT pg_temp.expect_fail($$DELETE FROM doctor WHERE id = '00000000-0000-0000-0000-0000000006f1'$$, 'a planned doctor cannot be deleted');

-- ---- a plain draft can be thrown away; one with history cannot -------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO plan_day (plan_id, day) SELECT id, '2026-12-13' FROM weekly_plan WHERE rep_id = '00000000-0000-0000-0000-0000000006a1' AND week_start = '2026-12-13'$$, 'a day in the next draft');
SELECT pg_temp.expect_ok($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) SELECT id, '2026-12-13', '10:00', '00000000-0000-0000-0000-0000000006f2' FROM weekly_plan WHERE rep_id = '00000000-0000-0000-0000-0000000006a1' AND week_start = '2026-12-13'$$, 'a visit in the next draft');
SELECT pg_temp.expect_ok($$DELETE FROM weekly_plan WHERE rep_id = '00000000-0000-0000-0000-0000000006a1' AND week_start = '2026-12-13'$$, 'a draft goes with its days and visits');
SELECT pg_temp.expect_eq((SELECT count(*) FROM plan_item WHERE day = '2026-12-13'), 0, 'its visits are gone');
