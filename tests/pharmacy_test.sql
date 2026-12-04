\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;
INSERT INTO app_user (id, full_name, phone) VALUES ('00000000-0000-0000-0000-0000000000c1', 'Ph Owner', '+20111000001');
INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000000c2', 'Reviewer', 'rev@example.test');
INSERT INTO area (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000000d1', 'ZZ', 'Zone', 'منطقة');
INSERT INTO pharmacy (id, system_code, name, area_id, latitude, longitude) VALUES ('00000000-0000-0000-0000-0000000000e1', 'PH-0001', 'Pharmacy One', '00000000-0000-0000-0000-0000000000d1', 30.05, 31.23);
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy (system_code, name) VALUES ('PH-0001', 'dup')$$, 'one pharmacy per system code');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy (system_code, name, latitude) VALUES ('PH-0002', 'x', 30)$$, 'latitude without longitude rejected');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy (system_code, name, latitude, longitude) VALUES ('PH-0003', 'x', 91, 31)$$, 'latitude out of range rejected');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy (system_code, name, longitude, latitude) VALUES ('PH-0004', 'x', 181, 30)$$, 'longitude out of range rejected');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy (system_code, name, app_registered) VALUES ('PH-0005', 'x', true)$$, 'app registered needs an account');
UPDATE pharmacy SET app_registered = true, app_user_id = '00000000-0000-0000-0000-0000000000c1' WHERE system_code = 'PH-0001';
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy (system_code, name, app_user_id) VALUES ('PH-0006', 'x', '00000000-0000-0000-0000-0000000000c1')$$, 'one pharmacy per account');
SELECT pg_temp.expect_fail($$DELETE FROM area WHERE code = 'ZZ'$$, 'area used by a pharmacy cannot be deleted');

-- registration linked to an existing pharmacy code
INSERT INTO registration_request (pharmacy_id, phone) VALUES ('00000000-0000-0000-0000-0000000000e1', '+20111000009');
SELECT pg_temp.expect_fail($$INSERT INTO registration_request (pharmacy_id, phone) VALUES ('00000000-0000-0000-0000-0000000000e1', '+20111000010')$$, 'second pending request for same pharmacy rejected');
-- a brand-new pharmacy request needs a name
SELECT pg_temp.expect_fail($$INSERT INTO registration_request (phone) VALUES ('+20111000011')$$, 'new request without name or code rejected');
INSERT INTO registration_request (name, phone) VALUES ('New Pharmacy', '+20111000012');
SELECT pg_temp.expect_fail($$INSERT INTO registration_request (name, phone, status, reviewed_at) VALUES ('x', '+2', 'rejected', now())$$, 'rejection needs a reason');
SELECT pg_temp.expect_fail($$INSERT INTO registration_request (name, phone, status, reason) VALUES ('x', '+2', 'rejected', '   ')$$, 'blank rejection reason rejected');
SELECT pg_temp.expect_fail($$INSERT INTO registration_request (name, phone, status) VALUES ('x', '+2', 'approved')$$, 'decided request needs reviewed_at');
SELECT pg_temp.expect_fail($$INSERT INTO registration_request (name, phone, status) VALUES ('x', '+2', 'maybe')$$, 'unknown request status rejected');
INSERT INTO registration_request (name, phone, status, reason, reviewed_by, reviewed_at) VALUES ('x', '+3', 'rejected', 'incomplete documents', '00000000-0000-0000-0000-0000000000c2', now());
-- after a decision a new request for the same pharmacy is allowed
UPDATE registration_request SET status = 'approved', reviewed_at = now() WHERE pharmacy_id = '00000000-0000-0000-0000-0000000000e1';
INSERT INTO registration_request (pharmacy_id, phone) VALUES ('00000000-0000-0000-0000-0000000000e1', '+20111000013');
DO $$ BEGIN RAISE NOTICE 'PASS new request allowed after the previous one was decided'; END $$;

-- documents
INSERT INTO pharmacy_document (pharmacy_id, kind, storage_ref) VALUES ('00000000-0000-0000-0000-0000000000e1', 'license', 'files/lic-1.pdf');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_document (kind, storage_ref) VALUES ('license', 'x')$$, 'document needs an owner');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_document (pharmacy_id, kind, storage_ref) VALUES ('00000000-0000-0000-0000-0000000000e1', 'selfie', 'x')$$, 'unknown document kind rejected');
SELECT pg_temp.expect_fail($$INSERT INTO pharmacy_document (pharmacy_id, kind, storage_ref) VALUES ('00000000-0000-0000-0000-0000000000e1', 'other', '')$$, 'empty storage reference rejected');

-- SMS log now has a foreign key to the pharmacy
SELECT pg_temp.expect_fail($$INSERT INTO sms_messages (recipient_phone, event_type, body, pharmacy_id) VALUES ('+2', 'x', 'b', '00000000-0000-0000-0000-0000000000ff')$$, 'sms for unknown pharmacy rejected');
