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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000001a1', 'Pharmacist', 'ph@sd.test'), ('00000000-0000-0000-0000-0000000001a2', 'Manager', 'mgr@sd.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000001b1', 'SD-1', 'SD Pharmacy');
INSERT INTO customer_order (id, pharmacy_id, status, payment_method) VALUES
  ('00000000-0000-0000-0000-0000000001f1', '00000000-0000-0000-0000-0000000001b1', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000001f2', '00000000-0000-0000-0000-0000000001b1', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000001f3', '00000000-0000-0000-0000-0000000001b1', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000001f4', '00000000-0000-0000-0000-0000000001b1', 'requested', 'cash');

-- ---- asking ----------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO special_discount_request (id, order_id, requested_by, note) VALUES ('00000000-0000-0000-0000-0000000001e1', '00000000-0000-0000-0000-0000000001f1', '00000000-0000-0000-0000-0000000001a1', 'Large monthly order')$$, 'a pharmacy asks with a note');
SELECT pg_temp.expect_ok($$SELECT 1 FROM special_discount_request WHERE status = 'pending' AND decided_at IS NULL AND created_at IS NOT NULL$$, 'a new request is pending and undecided');
SELECT pg_temp.expect_fail($$INSERT INTO special_discount_request (order_id) VALUES ('00000000-0000-0000-0000-0000000001f1')$$, 'a second request for the same order rejected');
SELECT pg_temp.expect_ok($$INSERT INTO special_discount_request (order_id) VALUES ('00000000-0000-0000-0000-0000000001f4')$$, 'the note is optional');
SELECT pg_temp.expect_fail($$INSERT INTO special_discount_request (order_id) VALUES ('00000000-0000-0000-0000-0000000001ff')$$, 'a request for an unknown order rejected');
SELECT pg_temp.expect_fail($$INSERT INTO special_discount_request (order_id, note) VALUES ('00000000-0000-0000-0000-0000000001f2', repeat('x', 501))$$, 'a note over 500 characters rejected');
SELECT pg_temp.expect_fail($$INSERT INTO special_discount_request (order_id, status) VALUES ('00000000-0000-0000-0000-0000000001f2', 'approved')$$, 'a request cannot start decided');
SELECT pg_temp.expect_fail($$INSERT INTO special_discount_request (order_id, status) VALUES ('00000000-0000-0000-0000-0000000001f2', 'maybe')$$, 'unknown status rejected');
SELECT pg_temp.expect_fail($$INSERT INTO special_discount_request (order_id, decision_kind, decision_value) VALUES ('00000000-0000-0000-0000-0000000001f2', 'percent', 5)$$, 'a pending request cannot carry a decision');

-- ---- deciding --------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now() WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'approval needs a percent or EGP value');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), decision_kind = 'percent', decision_value = 0 WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'approval of zero rejected');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), decision_kind = 'percent', decision_value = 120 WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'percent over 100 rejected');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), decision_kind = 'voucher', decision_value = 5 WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'unknown kind rejected');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decision_kind = 'egp', decision_value = 250 WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'approval needs the time of the decision');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), decision_kind = 'egp', decision_value = 250, reject_reason = 'also rejected' WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'approval cannot carry a rejection reason');
SELECT pg_temp.expect_ok($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), decision_kind = 'egp', decision_value = 250 WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'approval with an EGP value');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'rejected', reject_reason = 'changed my mind', decision_kind = NULL, decision_value = NULL WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'an approved request cannot be rejected afterwards');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET decision_value = 300 WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'an approved value cannot be changed');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET order_id = '00000000-0000-0000-0000-0000000001f3' WHERE id = '00000000-0000-0000-0000-0000000001e1'$$, 'a request cannot move to another order');

INSERT INTO special_discount_request (id, order_id) VALUES ('00000000-0000-0000-0000-0000000001e2', '00000000-0000-0000-0000-0000000001f2');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'rejected', decided_at = now() WHERE id = '00000000-0000-0000-0000-0000000001e2'$$, 'rejection needs a reason');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'rejected', decided_at = now(), reject_reason = '   ' WHERE id = '00000000-0000-0000-0000-0000000001e2'$$, 'a blank rejection reason rejected');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'rejected', decided_at = now(), reject_reason = 'Margin too low', decision_kind = 'percent', decision_value = 5 WHERE id = '00000000-0000-0000-0000-0000000001e2'$$, 'a rejection cannot carry a value');
SELECT pg_temp.expect_ok($$UPDATE special_discount_request SET status = 'rejected', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), reject_reason = 'Margin too low' WHERE id = '00000000-0000-0000-0000-0000000001e2'$$, 'rejection with a reason');
SELECT pg_temp.expect_fail($$UPDATE special_discount_request SET status = 'approved', decided_at = now(), decision_kind = 'percent', decision_value = 5, reject_reason = NULL WHERE id = '00000000-0000-0000-0000-0000000001e2'$$, 'a rejected request cannot be approved afterwards');
SELECT pg_temp.expect_ok($$UPDATE special_discount_request SET note = 'edited note' WHERE id = '00000000-0000-0000-0000-0000000001e2'$$, 'unrelated fields do not trip the decided guard');

INSERT INTO special_discount_request (id, order_id) VALUES ('00000000-0000-0000-0000-0000000001e3', '00000000-0000-0000-0000-0000000001f3');
SELECT pg_temp.expect_ok($$UPDATE special_discount_request SET status = 'approved', decided_by = '00000000-0000-0000-0000-0000000001a2', decided_at = now(), decision_kind = 'percent', decision_value = 100 WHERE id = '00000000-0000-0000-0000-0000000001e3'$$, '100 percent is the largest percent allowed');

-- ---- keeping the data tidy -------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$UPDATE app_user SET full_name = 'Manager Two' WHERE id = '00000000-0000-0000-0000-0000000001a2'$$, 'a user can be renamed');
SELECT pg_temp.expect_ok($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-0000000001a1'$$, 'deleting the requester keeps the request');
SELECT pg_temp.expect_ok($$SELECT 1 FROM special_discount_request WHERE id = '00000000-0000-0000-0000-0000000001e1' AND requested_by IS NULL$$, 'the request outlives its requester');
SELECT pg_temp.expect_ok($$DELETE FROM customer_order WHERE id = '00000000-0000-0000-0000-0000000001f4'$$, 'deleting an order');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM special_discount_request WHERE order_id = '00000000-0000-0000-0000-0000000001f4')$$, 'its request goes with it');
