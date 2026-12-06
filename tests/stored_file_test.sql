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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000002a1', 'Uploader', 'up@file.test');

-- ---- storing ---------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO stored_file (id, owner_type, owner_id, storage_key, original_name, content_type, size_bytes, uploaded_by) VALUES ('00000000-0000-0000-0000-0000000002f1', 'delivery_pod', '00000000-0000-0000-0000-0000000002d1', '2026/12/pod-1.jpg', 'photo.jpg', 'image/jpeg', 120345, '00000000-0000-0000-0000-0000000002a1')$$, 'a proof photo is recorded');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f1' AND purged_at IS NULL AND created_at IS NOT NULL$$, 'a new file is not purged');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f1' AND expires_at > created_at + interval '729 days' AND expires_at < created_at + interval '732 days'$$, 'the default retention is 2 years');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', '2026/12/pod-1.jpg', 'application/pdf', 10)$$, 'a storage key is used once');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('Invoice', '00000000-0000-0000-0000-0000000002d2', 'k-1', 'application/pdf', 10)$$, 'owner type must be lower case words');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', '   ', 'application/pdf', 10)$$, 'a blank storage key rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', 'k-2', 'pdf', 10)$$, 'a content type must look like type/subtype');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', 'k-3', 'application/pdf', 0)$$, 'an empty file rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', 'k-4', 'application/pdf', -5)$$, 'a negative size rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes, original_name) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', 'k-5', 'application/pdf', 10, repeat('x', 256))$$, 'a file name over 255 characters rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes, expires_at) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', 'k-6', 'application/pdf', 10, now() - interval '1 day')$$, 'an expiry in the past rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes, purged_at) VALUES ('invoice', '00000000-0000-0000-0000-0000000002d2', 'k-7', 'application/pdf', 10, now())$$, 'a file cannot be inserted already purged');
SELECT pg_temp.expect_ok($$INSERT INTO stored_file (owner_type, owner_id, storage_key, content_type, size_bytes, expires_at) VALUES ('receipt', '00000000-0000-0000-0000-0000000002d3', 'k-8', 'image/png', 10, now() + interval '10 days')$$, 'an explicit expiry is kept');

-- ---- retention is per company ----------------------------------------------------------------------------------------------------------------
UPDATE company_setting SET value = '5' WHERE key = 'retention.files_years';
SELECT pg_temp.expect_ok($$INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('00000000-0000-0000-0000-0000000002f2', 'deck_version', '00000000-0000-0000-0000-0000000002d4', 'k-9', 'application/pdf', 99)$$, 'a file stored under a 5 year setting');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f2' AND expires_at > created_at + interval '1824 days' AND expires_at < created_at + interval '1828 days'$$, 'it expires after 5 years');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f1' AND expires_at < created_at + interval '732 days'$$, 'earlier files keep their expiry when the setting changes');
UPDATE company_setting SET value = '"two"' WHERE key = 'retention.files_years';
SELECT pg_temp.expect_ok($$INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('00000000-0000-0000-0000-0000000002f3', 'deck_version', '00000000-0000-0000-0000-0000000002d4', 'k-10', 'application/pdf', 99)$$, 'a broken setting falls back to 2 years');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f3' AND expires_at < created_at + interval '732 days'$$, 'the fallback is 2 years');
UPDATE company_setting SET value = '0' WHERE key = 'retention.files_years';
SELECT pg_temp.expect_ok($$INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES ('00000000-0000-0000-0000-0000000002f4', 'deck_version', '00000000-0000-0000-0000-0000000002d4', 'k-11', 'application/pdf', 99)$$, 'a zero setting falls back to 2 years');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f4' AND expires_at > created_at + interval '729 days'$$, 'zero never means expire at once');
UPDATE company_setting SET value = '2' WHERE key = 'retention.files_years';

-- ---- what cannot change ----------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$UPDATE stored_file SET storage_key = 'other' WHERE id = '00000000-0000-0000-0000-0000000002f1'$$, 'the storage key cannot change');
SELECT pg_temp.expect_fail($$UPDATE stored_file SET owner_id = '00000000-0000-0000-0000-0000000002d9' WHERE id = '00000000-0000-0000-0000-0000000002f1'$$, 'a file cannot move to another owner');
SELECT pg_temp.expect_fail($$UPDATE stored_file SET size_bytes = 5 WHERE id = '00000000-0000-0000-0000-0000000002f1'$$, 'the size cannot change');
SELECT pg_temp.expect_fail($$UPDATE stored_file SET content_type = 'image/png' WHERE id = '00000000-0000-0000-0000-0000000002f1'$$, 'the content type cannot change');
SELECT pg_temp.expect_ok($$UPDATE stored_file SET expires_at = expires_at + interval '1 year' WHERE id = '00000000-0000-0000-0000-0000000002f1'$$, 'a file can be kept longer');

-- ---- the retention job -----------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes, created_at, expires_at) VALUES ('00000000-0000-0000-0000-0000000002f5', 'invoice', '00000000-0000-0000-0000-0000000002d5', 'k-old', 'application/pdf', 50, now() - interval '3 years', now() - interval '1 year')$$, 'an old file past its expiry');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE (SELECT array_agg(id) FROM stored_file WHERE expires_at <= now() AND purged_at IS NULL) = ARRAY['00000000-0000-0000-0000-0000000002f5'::uuid]$$, 'the job finds exactly the expired, unpurged file');
SELECT pg_temp.expect_ok($$UPDATE stored_file SET purged_at = now() WHERE id = '00000000-0000-0000-0000-0000000002f5'$$, 'the job marks it purged');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM stored_file WHERE expires_at <= now() AND purged_at IS NULL)$$, 'a purged file is not found again');
SELECT pg_temp.expect_fail($$UPDATE stored_file SET purged_at = NULL WHERE id = '00000000-0000-0000-0000-0000000002f5'$$, 'a purge mark cannot be removed');
SELECT pg_temp.expect_fail($$UPDATE stored_file SET expires_at = now() + interval '1 year' WHERE id = '00000000-0000-0000-0000-0000000002f5'$$, 'a purged file cannot be kept longer');
SELECT pg_temp.expect_fail($$UPDATE stored_file SET purged_at = created_at - interval '1 day' WHERE id = '00000000-0000-0000-0000-0000000002f1'$$, 'a purge time before the upload rejected');

-- ---- keeping the data tidy -------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-0000000002a1'$$, 'deleting the uploader keeps the files');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stored_file WHERE id = '00000000-0000-0000-0000-0000000002f1' AND uploaded_by IS NULL$$, 'the file outlives its uploader');
SELECT pg_temp.expect_ok($$SELECT 1 FROM pg_indexes WHERE tablename = 'stored_file' AND indexname = 'stored_file_retention_idx'$$, 'the retention index exists');
SELECT pg_temp.expect_ok($$SELECT 1 FROM pg_indexes WHERE tablename = 'stored_file' AND indexname = 'stored_file_owner_idx'$$, 'the owner index exists');
