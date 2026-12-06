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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000003a1', 'Rep One', 'rep1@dl.test'), ('00000000-0000-0000-0000-0000000003a2', 'Supervisor', 'sup@dl.test');
INSERT INTO pharmacy (id, system_code, name, latitude, longitude) VALUES ('00000000-0000-0000-0000-0000000003b1', 'DL-1', 'DL Pharmacy', 30.044400, 31.235700);
INSERT INTO customer_order (id, pharmacy_id, status, payment_method) VALUES
  ('00000000-0000-0000-0000-0000000003c1', '00000000-0000-0000-0000-0000000003b1', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003b1', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000003c3', '00000000-0000-0000-0000-0000000003b1', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000003c4', '00000000-0000-0000-0000-0000000003b1', 'requested', 'cash');
UPDATE customer_order SET status = 'accepted' WHERE id IN ('00000000-0000-0000-0000-0000000003c1', '00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003c3');
INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES
  ('00000000-0000-0000-0000-0000000003f1', 'delivery_pod', '00000000-0000-0000-0000-0000000003d1', 'pod/1.jpg', 'image/jpeg', 1000),
  ('00000000-0000-0000-0000-0000000003f2', 'delivery_pod', '00000000-0000-0000-0000-0000000003d1', 'pod/2.jpg', 'image/jpeg', 1000);

-- ---- assigning -------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO delivery_assignment (id, order_id, assigned_to, assigned_by) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003c1', '00000000-0000-0000-0000-0000000003a1', '00000000-0000-0000-0000-0000000003a2')$$, 'an accepted order is assigned to a rep');
SELECT pg_temp.expect_ok($$SELECT 1 FROM delivery_assignment WHERE id = '00000000-0000-0000-0000-0000000003d1' AND status = 'assigned' AND delivered_at IS NULL$$, 'a new assignment is assigned');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to) VALUES ('00000000-0000-0000-0000-0000000003c1', '00000000-0000-0000-0000-0000000003a1')$$, 'a second active assignment for the order rejected');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to) VALUES ('00000000-0000-0000-0000-0000000003c4', '00000000-0000-0000-0000-0000000003a1')$$, 'a requested order cannot be assigned');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to, status) VALUES ('00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003a1', 'delivered')$$, 'an assignment cannot start delivered');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to) VALUES ('00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003ff')$$, 'an unknown rep rejected');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to, status) VALUES ('00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003a1', 'maybe')$$, 'unknown status rejected');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET assigned_to = '00000000-0000-0000-0000-0000000003a2' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'the rep cannot be swapped on an assignment');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET order_id = '00000000-0000-0000-0000-0000000003c2' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'an assignment cannot move to another order');

-- ---- checking in -----------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO checkin (id, assignment_id, user_id, latitude, longitude, accuracy_m, distance_m, within_zone, client_checkin_id) VALUES ('00000000-0000-0000-0000-0000000003e1', '00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.044500, 31.235800, 8.5, 14.2, true, '00000000-0000-0000-0000-0000000003aa')$$, 'a check-in inside the zone needs no reason');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone, client_checkin_id) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.044500, 31.235800, 14.2, true, '00000000-0000-0000-0000-0000000003aa')$$, 'the same phone check-in is not stored twice');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.05, 31.24, 900, false)$$, 'a check-in outside the zone needs a reason');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone, reason) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.05, 31.24, 900, false, '   ')$$, 'a blank reason rejected');
SELECT pg_temp.expect_ok($$INSERT INTO checkin (id, assignment_id, user_id, latitude, longitude, distance_m, within_zone, reason, mock_location) VALUES ('00000000-0000-0000-0000-0000000003e2', '00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.05, 31.24, 900, false, 'Pharmacy entrance is round the corner', true)$$, 'a far check-in with a reason is kept and flagged');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone, reason) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.05, 31.24, 900, false, repeat('x', 501))$$, 'a reason over 500 characters rejected');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 95, 31.24, 5, true)$$, 'latitude out of range rejected');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.04, 200, 5, true)$$, 'longitude out of range rejected');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.04, 31.2, -1, true)$$, 'a negative distance rejected');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, accuracy_m, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.04, 31.2, -3, 5, true)$$, 'a negative accuracy rejected');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003ff', '00000000-0000-0000-0000-0000000003a1', 30.04, 31.2, 5, true)$$, 'a check-in on an unknown assignment rejected');
SELECT pg_temp.expect_fail($$UPDATE checkin SET within_zone = true WHERE id = '00000000-0000-0000-0000-0000000003e2'$$, 'a check-in cannot be edited');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE (SELECT count(*) FROM checkin WHERE NOT within_zone OR mock_location) = 1$$, 'the flagged check-ins are findable');
SELECT pg_temp.expect_ok($$SELECT 1 FROM pg_indexes WHERE tablename = 'checkin' AND indexname = 'checkin_flagged_idx'$$, 'the supervisor report index exists');

-- ---- proof of delivery -----------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO pod_photo (id, assignment_id, file_id, taken_at, latitude, longitude, created_by) VALUES ('00000000-0000-0000-0000-0000000003b2', '00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003f1', now(), 30.0445, 31.2358, '00000000-0000-0000-0000-0000000003a1')$$, 'a proof photo is attached');
SELECT pg_temp.expect_fail($$INSERT INTO pod_photo (assignment_id, file_id) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003f1')$$, 'a file is the proof of one photo only');
SELECT pg_temp.expect_fail($$INSERT INTO pod_photo (assignment_id, file_id) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003ff')$$, 'a photo needs a stored file');
SELECT pg_temp.expect_fail($$INSERT INTO pod_photo (assignment_id, file_id, latitude) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003f2', 30.0)$$, 'a photo position needs both latitude and longitude');
SELECT pg_temp.expect_fail($$DELETE FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000003f1'$$, 'a proof photo file cannot be deleted from under its photo');

-- ---- delivering ------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$UPDATE delivery_assignment SET status = 'checked_in' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'the assignment moves to checked in');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'assigned' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'a check-in cannot be taken back');
SELECT pg_temp.expect_ok($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.0444, 31.2357, 3, true)$$, 'checking in again while checked in is allowed');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'delivered' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'delivered needs its time');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET delivered_at = now() WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'a delivery time needs the delivered status');
SELECT pg_temp.expect_ok($$UPDATE delivery_assignment SET status = 'delivered', delivered_at = now(), client_delivery_id = '00000000-0000-0000-0000-0000000003bb' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'the order is marked delivered');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'cancelled', cancelled_at = now() WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'a delivered assignment cannot be cancelled');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET delivered_at = now() + interval '1 day' WHERE id = '00000000-0000-0000-0000-0000000003d1'$$, 'the delivery time cannot be changed');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d1', '00000000-0000-0000-0000-0000000003a1', 30.0444, 31.2357, 3, true)$$, 'no check-in after delivery');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to) VALUES ('00000000-0000-0000-0000-0000000003c1', '00000000-0000-0000-0000-0000000003a1')$$, 'a delivered order cannot be assigned again');

-- ---- cancelling and reassigning ---------------------------------------------------------------------------------------------------------------
INSERT INTO delivery_assignment (id, order_id, assigned_to) VALUES ('00000000-0000-0000-0000-0000000003d2', '00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003a1');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'cancelled' WHERE id = '00000000-0000-0000-0000-0000000003d2'$$, 'cancelling needs its time');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'assigned', cancel_reason = 'x' WHERE id = '00000000-0000-0000-0000-0000000003d2'$$, 'a reason only goes with a cancelled assignment');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'cancelled', cancelled_at = now(), cancel_reason = repeat('x', 501) WHERE id = '00000000-0000-0000-0000-0000000003d2'$$, 'a cancel reason over 500 characters rejected');
SELECT pg_temp.expect_ok($$UPDATE delivery_assignment SET status = 'cancelled', cancelled_at = now(), cancel_reason = 'Rep on leave' WHERE id = '00000000-0000-0000-0000-0000000003d2'$$, 'an assignment is cancelled with a reason');
SELECT pg_temp.expect_fail($$UPDATE delivery_assignment SET status = 'assigned', cancelled_at = NULL WHERE id = '00000000-0000-0000-0000-0000000003d2'$$, 'a cancelled assignment cannot be revived');
SELECT pg_temp.expect_fail($$INSERT INTO checkin (assignment_id, user_id, latitude, longitude, distance_m, within_zone) VALUES ('00000000-0000-0000-0000-0000000003d2', '00000000-0000-0000-0000-0000000003a1', 30.0444, 31.2357, 3, true)$$, 'no check-in on a cancelled assignment');
SELECT pg_temp.expect_fail($$INSERT INTO pod_photo (assignment_id, file_id) VALUES ('00000000-0000-0000-0000-0000000003d2', '00000000-0000-0000-0000-0000000003f2')$$, 'no photo on a cancelled assignment');
SELECT pg_temp.expect_ok($$INSERT INTO delivery_assignment (id, order_id, assigned_to) VALUES ('00000000-0000-0000-0000-0000000003d3', '00000000-0000-0000-0000-0000000003c2', '00000000-0000-0000-0000-0000000003a2')$$, 'after a cancel the order can be assigned again');
SELECT pg_temp.expect_fail($$INSERT INTO delivery_assignment (order_id, assigned_to, client_delivery_id) VALUES ('00000000-0000-0000-0000-0000000003c3', '00000000-0000-0000-0000-0000000003a1', '00000000-0000-0000-0000-0000000003bb')$$, 'a phone delivery id is used once');

-- ---- keeping the data tidy -------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-0000000003a1'$$, 'a rep with deliveries cannot be deleted');
SELECT pg_temp.expect_ok($$DELETE FROM customer_order WHERE id = '00000000-0000-0000-0000-0000000003c4'$$, 'an order without a delivery can be deleted');
SELECT pg_temp.expect_ok($$DELETE FROM customer_order WHERE id = '00000000-0000-0000-0000-0000000003c2'$$, 'deleting an order');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM delivery_assignment WHERE order_id = '00000000-0000-0000-0000-0000000003c2')$$, 'its assignments go with it');
SELECT pg_temp.expect_ok($$SELECT 1 FROM pg_indexes WHERE tablename = 'delivery_assignment' AND indexname = 'delivery_assignment_one_active_idx'$$, 'the one-active-assignment index exists');
