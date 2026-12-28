\set ON_ERROR_STOP on
-- AXILR-199: participants, move and cancel, a manager's own visit.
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

-- people: area (a1) > district (a2) > rep (a3); another district manager (a4) outside the team
INSERT INTO app_user (id, full_name, email) VALUES
  ('00000000-0000-0000-0000-00000000e0a1', 'JV Area', 'jvarea@jv.test'),
  ('00000000-0000-0000-0000-00000000e0a2', 'JV District', 'jvdist@jv.test'),
  ('00000000-0000-0000-0000-00000000e0a3', 'JV Rep', 'jvrep@jv.test'),
  ('00000000-0000-0000-0000-00000000e0a4', 'JV Other', 'jvother@jv.test');
UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000e0a1' WHERE id = '00000000-0000-0000-0000-00000000e0a2';
UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000e0a2' WHERE id = '00000000-0000-0000-0000-00000000e0a3';
INSERT INTO user_role (user_id, role_id)
SELECT u.id, r.id FROM (VALUES ('00000000-0000-0000-0000-00000000e0a1'::uuid, 'area_manager'), ('00000000-0000-0000-0000-00000000e0a2', 'district_manager'),
                               ('00000000-0000-0000-0000-00000000e0a3', 'medical_rep'), ('00000000-0000-0000-0000-00000000e0a4', 'district_manager')) AS u (id, code)
JOIN role r ON r.code = u.code;
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-00000000e0f1', 'JV Doc 1'), ('00000000-0000-0000-0000-00000000e0f2', 'JV Doc 2');
INSERT INTO doctor_assignment (doctor_id, rep_id) VALUES
  ('00000000-0000-0000-0000-00000000e0f1', '00000000-0000-0000-0000-00000000e0a3'), ('00000000-0000-0000-0000-00000000e0f2', '00000000-0000-0000-0000-00000000e0a3');

-- the rep's plan of the week starting 2027-01-03: two visits
INSERT INTO weekly_plan (id, rep_id, week_start) VALUES ('00000000-0000-0000-0000-00000000e001', '00000000-0000-0000-0000-00000000e0a3', '2027-01-03');
INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-00000000e001', '2027-01-03');
INSERT INTO plan_item (id, plan_id, day, visit_time, doctor_id) VALUES
  ('00000000-0000-0000-0000-00000000e011', '00000000-0000-0000-0000-00000000e001', '2027-01-03', '10:00', '00000000-0000-0000-0000-00000000e0f1'),
  ('00000000-0000-0000-0000-00000000e012', '00000000-0000-0000-0000-00000000e001', '2027-01-03', '12:00', '00000000-0000-0000-0000-00000000e0f2');

SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e0a2', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e011', 'accepted', now(), 'manager_join')$$, 'a draft plan cannot be joined');
UPDATE weekly_plan SET status = 'submitted', submitted_at = now() WHERE id = '00000000-0000-0000-0000-00000000e001';

-- ---- joining -----------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO joint_visit (id, manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e021', '00000000-0000-0000-0000-00000000e0a2', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e011', 'accepted', now(), 'manager_join')$$, 'the district manager joins: Double');
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e0a2', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e011', 'accepted', now(), 'manager_join')$$, 'the same person cannot be added twice');
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e0a4', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e011', 'accepted', now(), 'manager_join')$$, 'a manager outside the team cannot join');
SELECT pg_temp.expect_ok($$INSERT INTO joint_visit (id, manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e022', '00000000-0000-0000-0000-00000000e0a1', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e011', 'accepted', now(), 'manager_join')$$, 'the area manager joins: Triple');
SELECT pg_temp.expect_eq((SELECT count(*) FROM visit_participant WHERE plan_item_id = '00000000-0000-0000-0000-00000000e011'), 2, 'two participants besides the owner');
UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000e0a1' WHERE id = '00000000-0000-0000-0000-00000000e0a4';
UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000e0a4' WHERE id = '00000000-0000-0000-0000-00000000e0a2';
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e0a4', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e011', 'accepted', now(), 'manager_join')$$, 'at most three participants');
UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000e0a1' WHERE id = '00000000-0000-0000-0000-00000000e0a2';
SELECT pg_temp.expect_ok($$UPDATE joint_visit SET status = 'left' WHERE id = '00000000-0000-0000-0000-00000000e022'$$, 'a participant leaves: back to Double');
SELECT pg_temp.expect_eq((SELECT count(*) FROM visit_participant WHERE plan_item_id = '00000000-0000-0000-0000-00000000e011'), 1, 'one participant left');

-- ---- a manager's own visits and time clashes ------------------------------------------------------------------------------------------------
INSERT INTO weekly_plan (id, rep_id, week_start) VALUES ('00000000-0000-0000-0000-00000000e002', '00000000-0000-0000-0000-00000000e0a2', '2027-01-03');
INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-00000000e002', '2027-01-03');
SELECT pg_temp.expect_fail($$INSERT INTO plan_item (plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-00000000e002', '2027-01-03', '10:00', '00000000-0000-0000-0000-00000000e0f2')$$, 'no own visit at the time of a joined one');
SELECT pg_temp.expect_ok($$INSERT INTO plan_item (id, plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-00000000e013', '00000000-0000-0000-0000-00000000e002', '2027-01-03', '12:00', '00000000-0000-0000-0000-00000000e0f1')$$, 'a manager plans a doctor of a rep below them');
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e0a2', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e012', 'accepted', now(), 'manager_join')$$, 'no joining at the time of an own visit');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id, check_in_method) VALUES ('00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e0f2', gen_random_uuid(), 'manual')$$, 'a rep cannot record without GPS');
SELECT pg_temp.expect_fail($$INSERT INTO visit (rep_id, doctor_id, client_visit_id) VALUES ('00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e0f2', gen_random_uuid())$$, 'a GPS check-in needs a position');
SELECT pg_temp.expect_ok($$INSERT INTO visit (rep_id, doctor_id, plan_item_id, client_visit_id, check_in_method, status, completed_at) VALUES ('00000000-0000-0000-0000-00000000e0a2', '00000000-0000-0000-0000-00000000e0f1', '00000000-0000-0000-0000-00000000e013', gen_random_uuid(), 'manual', 'completed', now())$$, 'a manager marks an own planned visit done');

-- ---- the actual visit, move and cancel -----------------------------------------------------------------------------------------------------
UPDATE weekly_plan SET status = 'approved', decided_at = now() WHERE id = '00000000-0000-0000-0000-00000000e001';
SELECT pg_temp.expect_fail($$UPDATE plan_item SET visit_time = '10:30' WHERE id = '00000000-0000-0000-0000-00000000e011'$$, 'moving after approval needs a reason');
SELECT pg_temp.expect_ok($$UPDATE plan_item SET visit_time = '10:30', change_reason = 'Clinic opens later' WHERE id = '00000000-0000-0000-0000-00000000e011'$$, 'the visit moves with a reason');
SELECT pg_temp.expect_ok($$INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-00000000e001', '2027-01-04')$$, 'a field day can be added to move a visit to');
SELECT pg_temp.expect_fail($$UPDATE plan_item SET cancelled_at = now() WHERE id = '00000000-0000-0000-0000-00000000e012'$$, 'cancelling needs a reason');
SELECT pg_temp.expect_ok($$UPDATE plan_item SET cancelled_at = now(), cancel_reason = 'Doctor away' WHERE id = '00000000-0000-0000-0000-00000000e012'$$, 'the visit is cancelled');
SELECT pg_temp.expect_fail($$UPDATE plan_item SET visit_time = '13:00', change_reason = 'x' WHERE id = '00000000-0000-0000-0000-00000000e012'$$, 'a cancelled visit cannot move');
SELECT pg_temp.expect_eq(mark_missed_visits('2027-01-03')::bigint, 1, 'only the visit that is not cancelled or made is marked missed');
SELECT pg_temp.expect_fail($$UPDATE plan_item SET cancelled_at = now(), cancel_reason = 'late' WHERE id = '00000000-0000-0000-0000-00000000e011'$$, 'a missed visit cannot be cancelled');
INSERT INTO visit (id, rep_id, doctor_id, plan_item_id, client_visit_id, latitude, longitude, within_zone) VALUES
  ('00000000-0000-0000-0000-00000000e031', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e0f1', '00000000-0000-0000-0000-00000000e011', gen_random_uuid(), 30, 31, true);
SELECT pg_temp.expect_eq((SELECT count(*) FROM visit_participant WHERE visit_id = '00000000-0000-0000-0000-00000000e031'), 1, 'the actual visit takes over the participants');
UPDATE visit SET status = 'completed', completed_at = now() WHERE id = '00000000-0000-0000-0000-00000000e031';
SELECT pg_temp.expect_fail($$UPDATE joint_visit SET status = 'left' WHERE id = '00000000-0000-0000-0000-00000000e021'$$, 'nobody leaves a completed visit');

-- ---- rewriting a sent plan releases the people on it -----------------------------------------------------------------------------------------
INSERT INTO weekly_plan (id, rep_id, week_start, status, submitted_at) VALUES ('00000000-0000-0000-0000-00000000e003', '00000000-0000-0000-0000-00000000e0a3', '2027-01-10', 'submitted', now());
INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-00000000e003', '2027-01-10');
INSERT INTO plan_item (id, plan_id, day, visit_time, doctor_id) VALUES ('00000000-0000-0000-0000-00000000e014', '00000000-0000-0000-0000-00000000e003', '2027-01-10', '10:00', '00000000-0000-0000-0000-00000000e0f1');
INSERT INTO joint_visit (id, manager_id, requested_by, plan_item_id, status, decided_at, source) VALUES ('00000000-0000-0000-0000-00000000e023', '00000000-0000-0000-0000-00000000e0a2', '00000000-0000-0000-0000-00000000e0a3', '00000000-0000-0000-0000-00000000e014', 'accepted', now(), 'manager_join');
SELECT pg_temp.expect_ok($$DELETE FROM plan_item WHERE id = '00000000-0000-0000-0000-00000000e014'$$, 'a joined planned visit can be removed from a sent plan');
SELECT pg_temp.expect_eq((SELECT count(*) FROM joint_visit WHERE id = '00000000-0000-0000-0000-00000000e023' AND status = 'left'), 1, 'its participant is released');
