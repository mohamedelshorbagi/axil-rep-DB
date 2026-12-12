\set ON_ERROR_STOP on
-- AXILR-195: manager tree, last sync, sample allocation and requests, joint visit times, line targets, missed visits, district permissions.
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

-- people: bu (top) > area > district > rep
INSERT INTO app_user (id, full_name, email) VALUES
  ('00000000-0000-0000-0000-00000000d0a1', 'DS BU', 'dsbu@ds.test'),
  ('00000000-0000-0000-0000-00000000d0a2', 'DS Area', 'dsarea@ds.test'),
  ('00000000-0000-0000-0000-00000000d0a3', 'DS District', 'dsdist@ds.test'),
  ('00000000-0000-0000-0000-00000000d0a4', 'DS Rep', 'dsrep@ds.test');

-- ---- 1. manager tree
SELECT pg_temp.expect_ok($$UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000d0a1' WHERE id = '00000000-0000-0000-0000-00000000d0a2'$$, 'an area manager reports to the BU manager');
SELECT pg_temp.expect_ok($$UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000d0a2' WHERE id = '00000000-0000-0000-0000-00000000d0a3'$$, 'a district manager reports to the area manager');
SELECT pg_temp.expect_ok($$UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000d0a3' WHERE id = '00000000-0000-0000-0000-00000000d0a4'$$, 'a rep reports to the district manager');
SELECT pg_temp.expect_fail($$UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000d0a4' WHERE id = '00000000-0000-0000-0000-00000000d0a1'$$, 'the top manager cannot report to their own rep');
SELECT pg_temp.expect_fail($$UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000d0a3' WHERE id = '00000000-0000-0000-0000-00000000d0a2'$$, 'a manager cannot report to the person who reports to them');
SELECT pg_temp.expect_fail($$UPDATE app_user SET manager_id = id WHERE id = '00000000-0000-0000-0000-00000000d0a3'$$, 'nobody manages themselves');
SELECT pg_temp.expect_ok($$UPDATE app_user SET manager_id = '00000000-0000-0000-0000-00000000d0a1' WHERE id = '00000000-0000-0000-0000-00000000d0a3'$$, 'a manager can move higher up the same tree');
SELECT pg_temp.expect_ok($$INSERT INTO app_user (id, full_name, email, manager_id) VALUES ('00000000-0000-0000-0000-00000000d0a5', 'DS Rep 2', 'dsrep2@ds.test', '00000000-0000-0000-0000-00000000d0a3')$$, 'a new user can be created under a manager');

-- ---- 2. last sync
SELECT pg_temp.expect_ok($$UPDATE app_user SET last_sync_at = now() WHERE id = '00000000-0000-0000-0000-00000000d0a4'$$, 'a rep''s last sync time is recorded');

-- catalog for the sample rules
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-00000000d0b1', 'DSL', 'DS Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES
  ('00000000-0000-0000-0000-00000000d0c1', 'DSP1', '00000000-0000-0000-0000-00000000d0b1', 'DS Drug', 'دواء', 10, 12);

-- ---- 3a. sample allocation
SELECT pg_temp.expect_ok($$INSERT INTO sample_allocation (month, rep_id, product_id, units, set_by) VALUES ('2026-12-01', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 40, '00000000-0000-0000-0000-00000000d0a3')$$, 'a manager plans a month''s units for a rep');
SELECT pg_temp.expect_fail($$INSERT INTO sample_allocation (month, rep_id, product_id, units) VALUES ('2026-12-01', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 10)$$, 'one allocation per month, rep and product');
SELECT pg_temp.expect_fail($$INSERT INTO sample_allocation (month, rep_id, product_id, units) VALUES ('2026-12-15', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 10)$$, 'an allocation month is its first day');
SELECT pg_temp.expect_fail($$UPDATE sample_allocation SET units = -1 WHERE rep_id = '00000000-0000-0000-0000-00000000d0a4'$$, 'allocated units are never negative');
SELECT pg_temp.expect_ok($$UPDATE sample_allocation SET units = 0 WHERE rep_id = '00000000-0000-0000-0000-00000000d0a4'$$, 'a manager can lower an allocation to zero');

-- ---- 3b. sample requests
SELECT pg_temp.expect_ok($$INSERT INTO sample_request (id, rep_id, product_id, units, reason, client_request_id) VALUES ('00000000-0000-0000-0000-00000000d011', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 20, 'Busy week', '00000000-0000-0000-0000-00000000d0e1')$$, 'a rep asks for more samples');
SELECT pg_temp.expect_fail($$INSERT INTO sample_request (rep_id, product_id, units, client_request_id) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 5, '00000000-0000-0000-0000-00000000d0e1')$$, 'a retried request with the same client id is not saved twice');
SELECT pg_temp.expect_fail($$INSERT INTO sample_request (rep_id, product_id, units) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 0)$$, 'a request asks for at least one unit');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units, sample_request_id) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 'allocation', 20, '00000000-0000-0000-0000-00000000d011')$$, 'a pending request does not fill the bag');
SELECT pg_temp.expect_fail($$UPDATE sample_request SET status = 'rejected', decided_at = now() WHERE id = '00000000-0000-0000-0000-00000000d011'$$, 'rejecting needs a reason');
SELECT pg_temp.expect_fail($$UPDATE sample_request SET status = 'approved' WHERE id = '00000000-0000-0000-0000-00000000d011'$$, 'a decision records its time');
SELECT pg_temp.expect_fail($$UPDATE sample_request SET product_id = gen_random_uuid() WHERE id = '00000000-0000-0000-0000-00000000d011'$$, 'a request cannot change product');
SELECT pg_temp.expect_ok($$UPDATE sample_request SET status = 'approved', decided_at = now(), decided_by = '00000000-0000-0000-0000-00000000d0a3' WHERE id = '00000000-0000-0000-0000-00000000d011'$$, 'the manager approves');
SELECT pg_temp.expect_fail($$UPDATE sample_request SET status = 'rejected', reject_reason = 'changed my mind' WHERE id = '00000000-0000-0000-0000-00000000d011'$$, 'the first decision is final');
SELECT pg_temp.expect_fail($$DELETE FROM sample_request WHERE id = '00000000-0000-0000-0000-00000000d011'$$, 'a decided request is kept');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units, sample_request_id) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 'allocation', 25, '00000000-0000-0000-0000-00000000d011')$$, 'the movement matches the approved units');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units, sample_request_id, note) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 'adjustment', 20, '00000000-0000-0000-0000-00000000d011', 'x')$$, 'a request is filled by an allocation movement');
SELECT pg_temp.expect_ok($$INSERT INTO sample_movement (rep_id, product_id, type, units, sample_request_id, user_id) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 'allocation', 20, '00000000-0000-0000-0000-00000000d011', '00000000-0000-0000-0000-00000000d0a3')$$, 'the approved units go into the rep''s bag');
SELECT pg_temp.expect_eq((SELECT units FROM sample_balance WHERE rep_id = '00000000-0000-0000-0000-00000000d0a4' AND product_id = '00000000-0000-0000-0000-00000000d0c1'), 20, 'the bag holds the approved units');
SELECT pg_temp.expect_fail($$INSERT INTO sample_movement (rep_id, product_id, type, units, sample_request_id) VALUES ('00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 'allocation', 20, '00000000-0000-0000-0000-00000000d011')$$, 'an approved request fills the bag only once');
SELECT pg_temp.expect_fail($$UPDATE sample_movement SET sample_request_id = NULL, user_id = NULL WHERE sample_request_id = '00000000-0000-0000-0000-00000000d011'$$, 'the movement log stays append-only');
SELECT pg_temp.expect_ok($$INSERT INTO sample_request (id, rep_id, product_id, units) VALUES ('00000000-0000-0000-0000-00000000d012', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0c1', 5)$$, 'a second request');
SELECT pg_temp.expect_ok($$DELETE FROM sample_request WHERE id = '00000000-0000-0000-0000-00000000d012'$$, 'a rep can withdraw a pending request');

-- field fixtures: a doctor assigned to the rep and an approved plan for the week of 2026-11-29
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-00000000d0f1', 'DS Doc'), ('00000000-0000-0000-0000-00000000d0f2', 'DS Doc 2');
INSERT INTO doctor_assignment (doctor_id, rep_id) VALUES ('00000000-0000-0000-0000-00000000d0f1', '00000000-0000-0000-0000-00000000d0a4'), ('00000000-0000-0000-0000-00000000d0f2', '00000000-0000-0000-0000-00000000d0a4');
INSERT INTO weekly_plan (id, rep_id, week_start) VALUES ('00000000-0000-0000-0000-00000000d021', '00000000-0000-0000-0000-00000000d0a4', '2026-11-29');
INSERT INTO plan_day (plan_id, day) VALUES ('00000000-0000-0000-0000-00000000d021', '2026-11-30'), ('00000000-0000-0000-0000-00000000d021', '2026-12-01');
INSERT INTO plan_item (id, plan_id, day, visit_time, doctor_id) VALUES
  ('00000000-0000-0000-0000-00000000d031', '00000000-0000-0000-0000-00000000d021', '2026-11-30', '09:00', '00000000-0000-0000-0000-00000000d0f1'),
  ('00000000-0000-0000-0000-00000000d032', '00000000-0000-0000-0000-00000000d021', '2026-11-30', '11:00', '00000000-0000-0000-0000-00000000d0f2'),
  ('00000000-0000-0000-0000-00000000d033', '00000000-0000-0000-0000-00000000d021', '2026-12-01', '09:00', '00000000-0000-0000-0000-00000000d0f1');

-- ---- 4. joint visits
SELECT pg_temp.expect_ok($$INSERT INTO joint_visit (id, manager_id, requested_by, plan_item_id, requested_for, note) VALUES ('00000000-0000-0000-0000-00000000d041', '00000000-0000-0000-0000-00000000d0a3', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d033', '2026-12-01 09:00+02', 'Doctor asked for the manager')$$, 'a rep asks the manager for a time');
SELECT pg_temp.expect_ok($$UPDATE joint_visit SET proposed_for = '2026-12-01 12:00+02' WHERE id = '00000000-0000-0000-0000-00000000d041'$$, 'the manager proposes another time');
SELECT pg_temp.expect_ok($$UPDATE joint_visit SET status = 'accepted', decided_at = now() WHERE id = '00000000-0000-0000-0000-00000000d041'$$, 'the manager confirms');
SELECT pg_temp.expect_fail($$UPDATE joint_visit SET proposed_for = '2026-12-02 12:00+02' WHERE id = '00000000-0000-0000-0000-00000000d041'$$, 'no new proposal once confirmed');
SELECT pg_temp.expect_fail($$UPDATE joint_visit SET requested_for = '2026-12-02 09:00+02' WHERE id = '00000000-0000-0000-0000-00000000d041'$$, 'the requested time is fixed once answered');

-- ---- 5. targets per product line
INSERT INTO target_period (id, period_start, period_end) VALUES ('00000000-0000-0000-0000-00000000d051', '2026-10-01', '2026-12-31');
SELECT pg_temp.expect_ok($$INSERT INTO product_line_target (period_id, rep_id, product_line_id, amount) VALUES ('00000000-0000-0000-0000-00000000d051', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0b1', 250000)$$, 'a sales target for one product line');
SELECT pg_temp.expect_fail($$INSERT INTO product_line_target (period_id, rep_id, product_line_id, amount) VALUES ('00000000-0000-0000-0000-00000000d051', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0b1', 1)$$, 'one target per period, rep and line');
SELECT pg_temp.expect_fail($$UPDATE product_line_target SET amount = -1$$, 'a line target is never negative');
SELECT pg_temp.expect_ok($$INSERT INTO target (period_id, rep_id, metric, amount) VALUES ('00000000-0000-0000-0000-00000000d051', '00000000-0000-0000-0000-00000000d0a4', 'value', 900000)
                         ON CONFLICT (period_id, rep_id, metric) DO UPDATE SET amount = EXCLUDED.amount$$, 'the overall target keeps its key (the backend''s upsert still works)');

-- ---- 6. missed planned visits
SELECT pg_temp.expect_eq((SELECT mark_missed_visits('2026-11-30')), 0, 'a plan that is not approved marks nothing');
UPDATE weekly_plan SET status = 'submitted', submitted_at = now() WHERE id = '00000000-0000-0000-0000-00000000d021';
UPDATE weekly_plan SET status = 'approved', decided_at = now(), decided_by = '00000000-0000-0000-0000-00000000d0a3' WHERE id = '00000000-0000-0000-0000-00000000d021';
INSERT INTO visit (id, rep_id, doctor_id, plan_item_id, client_visit_id, latitude, longitude, within_zone) VALUES
  ('00000000-0000-0000-0000-00000000d061', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0f1', '00000000-0000-0000-0000-00000000d031', gen_random_uuid(), 30, 31, true);
SELECT pg_temp.expect_eq((SELECT mark_missed_visits('2026-11-30')), 1, 'the next morning only the visit not made is marked missed');
SELECT pg_temp.expect_eq((SELECT mark_missed_visits('2026-11-30')), 0, 'running the job again marks nothing twice');
SELECT pg_temp.expect_eq((SELECT count(*) FROM plan_item_missed WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032' AND rep_id = '00000000-0000-0000-0000-00000000d0a4' AND day = '2026-11-30'), 1, 'the missed visit names the rep and day');
SELECT pg_temp.expect_fail($$UPDATE plan_item_missed SET reason = 'Clinic closed' WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032'$$, 'a reason records when it was given');
SELECT pg_temp.expect_fail($$UPDATE plan_item_missed SET reason = '  ', reason_at = now() WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032'$$, 'a blank reason is refused');
SELECT pg_temp.expect_ok($$UPDATE plan_item_missed SET reason = 'Clinic closed', reason_at = now() WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032'$$, 'the rep explains the missed visit');
SELECT pg_temp.expect_fail($$UPDATE plan_item_missed SET day = '2026-12-01' WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032'$$, 'the facts of a missed visit cannot change');
SELECT pg_temp.expect_fail($$UPDATE plan_item_missed SET cleared_at = now(), cleared_by_visit_id = '00000000-0000-0000-0000-00000000d061' WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032'$$, 'only a visit on the same planned visit clears it');
SELECT pg_temp.expect_ok($$INSERT INTO visit (id, rep_id, doctor_id, plan_item_id, client_visit_id, latitude, longitude, within_zone) VALUES
  ('00000000-0000-0000-0000-00000000d062', '00000000-0000-0000-0000-00000000d0a4', '00000000-0000-0000-0000-00000000d0f2', '00000000-0000-0000-0000-00000000d032', gen_random_uuid(), 30, 31, true)$$, 'the late offline visit syncs');
SELECT pg_temp.expect_eq((SELECT count(*) FROM plan_item_missed WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032' AND cleared_by_visit_id = '00000000-0000-0000-0000-00000000d062' AND cleared_at IS NOT NULL), 1, 'the late visit clears the missed mark');
SELECT pg_temp.expect_fail($$UPDATE plan_item_missed SET reason = 'Other', reason_at = now() WHERE plan_item_id = '00000000-0000-0000-0000-00000000d032'$$, 'a cleared mark is final');
SELECT pg_temp.expect_fail($$DELETE FROM plan_item_missed$$, 'missed visits are kept');
SELECT pg_temp.expect_eq((SELECT mark_missed_visits('2026-12-01')), 1, 'another day is marked on its own');

-- ---- 7. district permissions
DO $$ BEGIN
  IF (SELECT count(*) FROM permission WHERE code IN ('district.view', 'joint_visits.manage', 'pharmacies.view', 'pharmacies.manage')) <> 4 THEN
    RAISE EXCEPTION 'FAIL the district permissions are not seeded'; END IF;
  IF EXISTS (
    (SELECT r.code, p.code FROM role r CROSS JOIN permission p
      WHERE r.code IN ('admin', 'bu_manager', 'area_manager', 'district_manager') AND p.code IN ('district.view', 'joint_visits.manage', 'pharmacies.view', 'pharmacies.manage'))
    EXCEPT
    (SELECT r.code, p.code FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
      WHERE p.code IN ('district.view', 'joint_visits.manage', 'pharmacies.view', 'pharmacies.manage'))
  ) OR EXISTS (
    SELECT 1 FROM role_permission rp JOIN role r ON r.id = rp.role_id JOIN permission p ON p.id = rp.permission_id
     WHERE p.code IN ('district.view', 'joint_visits.manage', 'pharmacies.view', 'pharmacies.manage') AND r.code NOT IN ('admin', 'bu_manager', 'area_manager', 'district_manager')
  ) THEN RAISE EXCEPTION 'FAIL the district permission grants are not exactly admin and the medical managers'; END IF;
  RAISE NOTICE 'PASS district permissions are seeded and granted to admin and the medical managers only';
END $$;
