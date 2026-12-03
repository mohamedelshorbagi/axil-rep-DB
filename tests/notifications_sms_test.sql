-- Constraint tests for AXILR-120. Run after identity_schema_test.sql data exists (user 00..01 and 00..02).
\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000011', 'N Tester', 'n@example.test');

INSERT INTO notification (user_id, event_type, title_en, title_ar, body_en, body_ar)
VALUES ('00000000-0000-0000-0000-000000000011', 'order.accepted', 't', 'ع', 'b', 'ن');
DO $$ BEGIN RAISE NOTICE 'PASS notification insert'; END $$;
SELECT pg_temp.expect_fail($$INSERT INTO notification (user_id, event_type, title_en, title_ar, body_en, body_ar, ref_type) VALUES ('00000000-0000-0000-0000-000000000011','order.accepted','t','t','b','b','order')$$, 'notification ref_type without ref_id rejected');
SELECT pg_temp.expect_fail($$INSERT INTO notification (user_id, event_type, title_en, title_ar, body_en, body_ar) VALUES ('00000000-0000-0000-0000-000000000011','Bad Type','t','t','b','b')$$, 'notification bad event_type rejected');

INSERT INTO device_token (user_id, platform, token) VALUES ('00000000-0000-0000-0000-000000000011', 'android', 'tok-1');
SELECT pg_temp.expect_fail($$INSERT INTO device_token (user_id, platform, token) VALUES ('00000000-0000-0000-0000-000000000011','android','tok-1')$$, 'duplicate device token rejected');
SELECT pg_temp.expect_fail($$INSERT INTO device_token (user_id, platform, token) VALUES ('00000000-0000-0000-0000-000000000011','windows','tok-2')$$, 'unknown platform rejected');

INSERT INTO sms_messages (recipient_phone, event_type, body) VALUES ('+20000000011', 'password.setup', 'hello');
DO $$ BEGIN
  IF (SELECT status FROM sms_messages LIMIT 1) <> 'queued' THEN RAISE EXCEPTION 'FAIL default status not queued'; END IF;
  RAISE NOTICE 'PASS sms_messages defaults to queued';
END $$;
SELECT pg_temp.expect_fail($$INSERT INTO sms_messages (recipient_phone, event_type, body, status) VALUES ('+2','x','b','failed')$$, 'failed sms without error rejected');
SELECT pg_temp.expect_fail($$INSERT INTO sms_messages (recipient_phone, event_type, body, status) VALUES ('+2','x','b','sent')$$, 'sent sms without sent_at rejected');
SELECT pg_temp.expect_fail($$INSERT INTO sms_messages (recipient_phone, event_type, body, status, sent_at) VALUES ('+2','x','b','delivered', now())$$, 'delivered sms without delivered_at rejected');
SELECT pg_temp.expect_fail($$INSERT INTO sms_messages (recipient_phone, event_type, body, status) VALUES ('+2','x','b','lost')$$, 'unknown sms status rejected');
SELECT pg_temp.expect_fail($$INSERT INTO sms_messages (recipient_phone, event_type, body, language) VALUES ('+2','x','b','fr')$$, 'unknown sms language rejected');
INSERT INTO sms_messages (recipient_phone, event_type, body, status, sent_at, delivered_at) VALUES ('+2','x','b','delivered', now(), now());
DO $$ BEGIN RAISE NOTICE 'PASS delivered sms with timestamps accepted'; END $$;
DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-000000000011';
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM notification n WHERE n.user_id = '00000000-0000-0000-0000-000000000011') THEN RAISE EXCEPTION 'FAIL notifications not cascaded'; END IF;
  IF (SELECT count(*) FROM sms_messages) < 2 THEN RAISE EXCEPTION 'FAIL sms rows removed with user'; END IF;
  RAISE NOTICE 'PASS user delete cascades notifications, keeps sms history';
END $$;
