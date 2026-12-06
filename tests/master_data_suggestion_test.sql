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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000001aa1', 'Sug Rep', 'sugrep@sg.test'), ('00000000-0000-0000-0000-000000001aa2', 'Sug Mgr', 'sugmgr@sg.test');

SELECT pg_temp.expect_ok($$INSERT INTO master_data_suggestion (id, entity_type, entity_id, changes, proposed_by) VALUES ('00000000-0000-0000-0000-000000001a01', 'doctor', gen_random_uuid(), '{"phone": {"from": "010", "to": "011"}}', '00000000-0000-0000-0000-000000001aa1')$$, 'a rep suggests a change with its diff');
SELECT pg_temp.expect_fail($$INSERT INTO master_data_suggestion (entity_type, entity_id, changes, proposed_by) VALUES ('doctor', gen_random_uuid(), '{}', '00000000-0000-0000-0000-000000001aa1')$$, 'a suggestion changes something');
SELECT pg_temp.expect_fail($$INSERT INTO master_data_suggestion (entity_type, entity_id, changes, proposed_by) VALUES ('doctor', gen_random_uuid(), '[1]', '00000000-0000-0000-0000-000000001aa1')$$, 'the changes are an object');
SELECT pg_temp.expect_fail($$INSERT INTO master_data_suggestion (entity_type, entity_id, changes, proposed_by) VALUES ('product', gen_random_uuid(), '{"a": 1}', '00000000-0000-0000-0000-000000001aa1')$$, 'only doctors and pharmacies');
SELECT pg_temp.expect_fail($$UPDATE master_data_suggestion SET changes = '{"phone": {"from": "010", "to": "012"}}' WHERE id = '00000000-0000-0000-0000-000000001a01'$$, 'the proposal is not edited');
SELECT pg_temp.expect_fail($$UPDATE master_data_suggestion SET status = 'rejected', reviewed_at = now() WHERE id = '00000000-0000-0000-0000-000000001a01'$$, 'a rejection needs a reason');
SELECT pg_temp.expect_fail($$UPDATE master_data_suggestion SET status = 'approved' WHERE id = '00000000-0000-0000-0000-000000001a01'$$, 'a decision records its time');
SELECT pg_temp.expect_ok($$UPDATE master_data_suggestion SET status = 'approved', reviewed_at = now(), reviewed_by = '00000000-0000-0000-0000-000000001aa2' WHERE id = '00000000-0000-0000-0000-000000001a01'$$, 'the manager approves');
SELECT pg_temp.expect_fail($$UPDATE master_data_suggestion SET status = 'rejected', reviewed_at = now(), reject_reason = 'no' WHERE id = '00000000-0000-0000-0000-000000001a01'$$, 'a reviewed suggestion is final');
SELECT pg_temp.expect_fail($$DELETE FROM master_data_suggestion WHERE id = '00000000-0000-0000-0000-000000001a01'$$, 'a reviewed suggestion is kept');

SELECT pg_temp.expect_eq((SELECT (next_pharmacy_code() ~ '^PH-[0-9]{5}$')::int), 1, 'a pharmacy code looks like PH-20001');
SELECT pg_temp.expect_eq((SELECT (next_doctor_code() ~ '^DR-[0-9]{5}$')::int), 1, 'a doctor code looks like DR-10001');
SELECT pg_temp.expect_eq((SELECT (next_pharmacy_code() <> next_pharmacy_code())::int), 1, 'codes are never repeated');
SELECT pg_temp.expect_ok($$INSERT INTO pharmacy (system_code, name) VALUES (next_pharmacy_code(), 'Coded pharmacy')$$, 'a generated code fits the pharmacy table');
SELECT pg_temp.expect_ok($$INSERT INTO doctor (code, full_name) VALUES (next_doctor_code(), 'Coded doctor')$$, 'a generated code fits the doctor table');
