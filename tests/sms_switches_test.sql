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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000001ca1', 'Push User', 'push@sw.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-000000001ce1', 'SW-PH1', 'Switch Pharmacy');

SELECT pg_temp.expect_eq((SELECT count(*) FROM pharmacy WHERE id = '00000000-0000-0000-0000-000000001ce1' AND sms_special_discount AND sms_offers AND sms_points), 1, 'all three SMS switches are on by default');
SELECT pg_temp.expect_ok($$UPDATE pharmacy SET sms_offers = false WHERE id = '00000000-0000-0000-0000-000000001ce1'$$, 'a pharmacy turns offers SMS off');
SELECT pg_temp.expect_eq((SELECT count(*) FROM pharmacy WHERE id = '00000000-0000-0000-0000-000000001ce1' AND sms_special_discount AND sms_points AND NOT sms_offers), 1, 'only that switch changed');
SELECT pg_temp.expect_fail($$UPDATE pharmacy SET sms_points = NULL WHERE id = '00000000-0000-0000-0000-000000001ce1'$$, 'a switch is on or off');
SELECT pg_temp.expect_ok($$INSERT INTO web_push_subscription (user_id, endpoint, p256dh, auth) VALUES ('00000000-0000-0000-0000-000000001ca1', 'https://push.example/abc', 'key', 'secret')$$, 'a browser subscribes');
SELECT pg_temp.expect_fail($$INSERT INTO web_push_subscription (user_id, endpoint, p256dh, auth) VALUES ('00000000-0000-0000-0000-000000001ca1', 'https://push.example/abc', 'key', 'secret')$$, 'a browser subscribes once');
SELECT pg_temp.expect_fail($$INSERT INTO web_push_subscription (user_id, endpoint, p256dh, auth) VALUES ('00000000-0000-0000-0000-000000001ca1', '', 'key', 'secret')$$, 'an endpoint is required');
SELECT pg_temp.expect_ok($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-000000001ca1'$$, 'deleting a user removes the subscriptions');
SELECT pg_temp.expect_eq((SELECT count(*) FROM web_push_subscription), 0, 'no subscription is left behind');
