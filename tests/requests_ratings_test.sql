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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000fa1', 'Req Rep', 'reqrep@rq.test'), ('00000000-0000-0000-0000-000000000fa2', 'Req Mgr', 'reqmgr@rq.test');
UPDATE app_user SET manager_id = '00000000-0000-0000-0000-000000000fa2' WHERE id = '00000000-0000-0000-0000-000000000fa1';
INSERT INTO doctor (id, full_name) VALUES ('00000000-0000-0000-0000-000000000ff1', 'Req Doc');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-000000000fb1', 'RQL', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('00000000-0000-0000-0000-000000000fc1', 'RQP1', '00000000-0000-0000-0000-000000000fb1', 'Drug', 'دواء', 10, 12);
INSERT INTO visit (id, rep_id, doctor_id, client_visit_id, latitude, longitude, within_zone) VALUES ('00000000-0000-0000-0000-000000000f01', '00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000ff1', gen_random_uuid(), 30, 31, true);

-- doctor requests
SELECT pg_temp.expect_ok($$INSERT INTO doctor_request (id, doctor_id, rep_id, visit_id, kind, details) VALUES ('00000000-0000-0000-0000-000000000f11', '00000000-0000-0000-0000-000000000ff1', '00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000f01', 'Samples', 'Needs 10 boxes')$$, 'a rep raises a request for a doctor');
SELECT pg_temp.expect_fail($$INSERT INTO doctor_request (doctor_id, rep_id, kind) VALUES ('00000000-0000-0000-0000-000000000ff1', '00000000-0000-0000-0000-000000000fa1', ' ')$$, 'a request needs its kind');
SELECT pg_temp.expect_fail($$UPDATE doctor_request SET status = 'declined', resolved_at = now() WHERE id = '00000000-0000-0000-0000-000000000f11'$$, 'declining needs an answer');
SELECT pg_temp.expect_fail($$UPDATE doctor_request SET status = 'resolved' WHERE id = '00000000-0000-0000-0000-000000000f11'$$, 'answering records the time');
SELECT pg_temp.expect_ok($$UPDATE doctor_request SET status = 'resolved', resolved_at = now(), resolved_by = '00000000-0000-0000-0000-000000000fa2', response = 'Sent' WHERE id = '00000000-0000-0000-0000-000000000f11'$$, 'a manager answers');
SELECT pg_temp.expect_fail($$UPDATE doctor_request SET kind = 'Other' WHERE id = '00000000-0000-0000-0000-000000000f11'$$, 'an answered request is final');
SELECT pg_temp.expect_fail($$DELETE FROM doctor_request WHERE id = '00000000-0000-0000-0000-000000000f11'$$, 'an answered request is kept');

-- reminders
SELECT pg_temp.expect_ok($$INSERT INTO reminder (id, user_id, doctor_id, remind_at, text) VALUES ('00000000-0000-0000-0000-000000000f21', '00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000ff1', '2026-12-20 09:00+02', 'Bring the new brochure')$$, 'a reminder');
SELECT pg_temp.expect_fail($$INSERT INTO reminder (user_id, remind_at, text) VALUES ('00000000-0000-0000-0000-000000000fa1', now(), '  ')$$, 'a reminder needs text');
SELECT pg_temp.expect_ok($$UPDATE reminder SET done_at = now() WHERE id = '00000000-0000-0000-0000-000000000f21'$$, 'a reminder is marked done');

-- joint visits
SELECT pg_temp.expect_ok($$INSERT INTO joint_visit (id, manager_id, requested_by, visit_id) VALUES ('00000000-0000-0000-0000-000000000f31', '00000000-0000-0000-0000-000000000fa2', '00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000f01')$$, 'a rep asks a manager to join a visit');
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, visit_id) VALUES ('00000000-0000-0000-0000-000000000fa2', '00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000f01')$$, 'one open ask per manager and visit');
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by) VALUES ('00000000-0000-0000-0000-000000000fa2', '00000000-0000-0000-0000-000000000fa1')$$, 'a joint visit names a plan item or a visit');
SELECT pg_temp.expect_fail($$INSERT INTO joint_visit (manager_id, requested_by, visit_id) VALUES ('00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000fa1', '00000000-0000-0000-0000-000000000f01')$$, 'nobody joins their own visit');
SELECT pg_temp.expect_fail($$UPDATE joint_visit SET status = 'done', decided_at = now() WHERE id = '00000000-0000-0000-0000-000000000f31'$$, 'a joint visit is accepted before it is done');
SELECT pg_temp.expect_ok($$UPDATE joint_visit SET status = 'accepted', decided_at = now() WHERE id = '00000000-0000-0000-0000-000000000f31'$$, 'the manager accepts');
SELECT pg_temp.expect_ok($$UPDATE joint_visit SET status = 'done' WHERE id = '00000000-0000-0000-0000-000000000f31'$$, 'the joint visit is done');
SELECT pg_temp.expect_fail($$UPDATE joint_visit SET status = 'declined' WHERE id = '00000000-0000-0000-0000-000000000f31'$$, 'a done joint visit is final');
SELECT pg_temp.expect_fail($$DELETE FROM joint_visit$$, 'joint visits are kept');

-- ratings
SELECT pg_temp.expect_ok($$INSERT INTO visit_product_rating (visit_id, product_id, rating) VALUES ('00000000-0000-0000-0000-000000000f01', '00000000-0000-0000-0000-000000000fc1', 4)$$, 'a rating from 1 to 5');
SELECT pg_temp.expect_fail($$INSERT INTO visit_product_rating (visit_id, product_id, rating) VALUES ('00000000-0000-0000-0000-000000000f01', '00000000-0000-0000-0000-000000000fc1', 5)$$, 'one rating per product per visit');
SELECT pg_temp.expect_fail($$UPDATE visit_product_rating SET rating = 0$$, 'a rating below 1 rejected');
SELECT pg_temp.expect_fail($$UPDATE visit_product_rating SET rating = 6$$, 'a rating above 5 rejected');
SELECT pg_temp.expect_fail($$UPDATE visit_product_rating SET rating = NULL$$, 'a rating is required');
SELECT pg_temp.expect_ok($$UPDATE visit_product_rating SET rating = 5$$, 'the rep changes the rating while the visit is open');
SELECT pg_temp.expect_ok($$UPDATE visit SET status = 'completed', completed_at = now() WHERE id = '00000000-0000-0000-0000-000000000f01'$$, 'the visit is completed');
SELECT pg_temp.expect_fail($$UPDATE visit_product_rating SET rating = 1$$, 'ratings are locked with the visit');
