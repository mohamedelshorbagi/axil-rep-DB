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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-000000000ca1', 'Pts Mgr', 'ptsmgr@p.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-000000000ce1', 'PT-PH1', 'Pts Pharmacy'), ('00000000-0000-0000-0000-000000000ce2', 'PT-PH2', 'Other');
INSERT INTO stored_file (id, owner_type, owner_id, storage_key, content_type, size_bytes) VALUES
  ('00000000-0000-0000-0000-000000000cd1', 'supplier_invoice', gen_random_uuid(), 'pt/1.jpg', 'image/jpeg', 100), ('00000000-0000-0000-0000-000000000cd2', 'supplier_invoice', gen_random_uuid(), 'pt/2.jpg', 'image/jpeg', 100);

-- ---- points ledger ---------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO points_ledger (id, pharmacy_id, type, points, ref_type, ref_id, expires_at) OVERRIDING SYSTEM VALUE VALUES (9001, '00000000-0000-0000-0000-000000000ce1', 'earn', 100, 'order', '00000000-0000-0000-0000-000000000c01', now() + interval '12 months')$$, 'points earned on an order');
SELECT pg_temp.expect_eq((SELECT points FROM points_balance WHERE pharmacy_id = '00000000-0000-0000-0000-000000000ce1'), 100, 'the balance follows');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id, expires_at) VALUES ('00000000-0000-0000-0000-000000000ce1', 'earn', 50, 'order', '00000000-0000-0000-0000-000000000c01', now() + interval '12 months')$$, 'an order earns points once');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'earn', 50, 'order', gen_random_uuid())$$, 'an earned entry has an expiry');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id, expires_at) VALUES ('00000000-0000-0000-0000-000000000ce1', 'earn', -5, 'order', gen_random_uuid(), now() + interval '1 month')$$, 'earning adds');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'redeem', 30, 'order', gen_random_uuid())$$, 'redeeming takes points away');
SELECT pg_temp.expect_ok($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'redeem', -30, 'order', '00000000-0000-0000-0000-000000000c02')$$, 'points redeemed at checkout');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'redeem', -10, 'order', '00000000-0000-0000-0000-000000000c02')$$, 'an order redeems once');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'redeem', -71, 'order', gen_random_uuid())$$, 'redeeming more than the balance is refused');
SELECT pg_temp.expect_eq((SELECT points FROM points_balance WHERE pharmacy_id = '00000000-0000-0000-0000-000000000ce1'), 70, 'a refused entry leaves the balance');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points) VALUES ('00000000-0000-0000-0000-000000000ce1', 'adjust', 5)$$, 'an adjustment needs a note');
SELECT pg_temp.expect_ok($$INSERT INTO points_ledger (pharmacy_id, type, points, note, user_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'adjust', 5, 'goodwill', '00000000-0000-0000-0000-000000000ca1')$$, 'a person adjusts with a reason');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points) VALUES ('00000000-0000-0000-0000-000000000ce1', 'expire', -5)$$, 'an expiry names the earned entry');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, expired_entry_id) VALUES ('00000000-0000-0000-0000-000000000ce2', 'expire', -5, 9001)$$, 'an expiry is for the same pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, expired_entry_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'expire', -101, 9001)$$, 'an expiry cannot exceed what was earned');
SELECT pg_temp.expect_ok($$INSERT INTO points_ledger (pharmacy_id, type, points, expired_entry_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'expire', -50, 9001)$$, 'earned points lapse');
SELECT pg_temp.expect_fail($$INSERT INTO points_ledger (pharmacy_id, type, points, expired_entry_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'expire', -10, 9001)$$, 'an earned entry lapses once');
SELECT pg_temp.expect_fail($$UPDATE points_ledger SET points = 1$$, 'ledger entries are immutable');
SELECT pg_temp.expect_fail($$DELETE FROM points_ledger$$, 'ledger entries cannot be deleted');
SELECT pg_temp.expect_fail($$TRUNCATE points_ledger$$, 'the ledger cannot be truncated');
SELECT pg_temp.expect_fail($$UPDATE points_balance SET points = 9999$$, 'nobody edits a balance by hand');

-- ---- supplier invoices -----------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO supplier_invoice (id, pharmacy_id, supplier_name, invoice_no, invoice_date, amount, file_id) VALUES ('00000000-0000-0000-0000-000000000c11', '00000000-0000-0000-0000-000000000ce1', 'Supplier A', 'INV-1', '2026-12-01', 1500, '00000000-0000-0000-0000-000000000cd1')$$, 'a pharmacy sends a supplier invoice');
SELECT pg_temp.expect_ok($$INSERT INTO supplier_invoice (pharmacy_id, supplier_name, invoice_no, invoice_date, amount, file_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'Supplier A', 'INV-1', '2026-12-01', 1500, '00000000-0000-0000-0000-000000000cd2')$$, 'a repeated invoice number warns but is not blocked');
SELECT pg_temp.expect_fail($$INSERT INTO supplier_invoice (pharmacy_id, supplier_name, invoice_no, invoice_date, amount, file_id) VALUES ('00000000-0000-0000-0000-000000000ce1', 'S', 'I', '2026-12-01', 0, gen_random_uuid())$$, 'an invoice amount must be positive');
SELECT pg_temp.expect_fail($$UPDATE supplier_invoice SET amount = 1 WHERE id = '00000000-0000-0000-0000-000000000c11'$$, 'a sent invoice is not edited');
SELECT pg_temp.expect_fail($$UPDATE supplier_invoice SET status = 'approved', points_awarded = 15 WHERE id = '00000000-0000-0000-0000-000000000c11'$$, 'a decision records its time');
SELECT pg_temp.expect_ok($$UPDATE supplier_invoice SET status = 'approved', decided_at = now(), points_awarded = 15 WHERE id = '00000000-0000-0000-0000-000000000c11'$$, 'an invoice is approved with its points');
SELECT pg_temp.expect_fail($$UPDATE supplier_invoice SET status = 'rejected', decided_at = now(), reject_reason = 'x' WHERE id = '00000000-0000-0000-0000-000000000c11'$$, 'an approved invoice is final');

-- ---- offers ----------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO offer (id, title_en, title_ar, starts_at, ends_at, channel, sms_estimated_count, sms_estimated_cost) VALUES ('00000000-0000-0000-0000-000000000c21', 'Winter', 'الشتاء', '2026-12-10', '2026-12-20', 'push_sms', 200, 40)$$, 'a draft offer');
SELECT pg_temp.expect_fail($$INSERT INTO offer (title_en, title_ar, starts_at, ends_at) VALUES ('x', 'x', '2026-12-20', '2026-12-10')$$, 'an offer ends after it starts');
SELECT pg_temp.expect_fail($$INSERT INTO offer (title_en, title_ar, starts_at, ends_at, channel) VALUES ('x', 'x', '2026-12-10', '2026-12-20', 'email')$$, 'an unknown channel rejected');
SELECT pg_temp.expect_fail($$UPDATE offer SET status = 'sent' WHERE id = '00000000-0000-0000-0000-000000000c21'$$, 'sending records the time');
SELECT pg_temp.expect_ok($$UPDATE offer SET status = 'sent', sent_at = now() WHERE id = '00000000-0000-0000-0000-000000000c21'$$, 'an offer is sent');
SELECT pg_temp.expect_fail($$UPDATE offer SET title_en = 'Changed' WHERE id = '00000000-0000-0000-0000-000000000c21'$$, 'a sent offer keeps its content');
SELECT pg_temp.expect_ok($$UPDATE offer SET ends_at = '2026-12-15' WHERE id = '00000000-0000-0000-0000-000000000c21'$$, 'a sent offer can end early');
SELECT pg_temp.expect_fail($$DELETE FROM offer WHERE id = '00000000-0000-0000-0000-000000000c21'$$, 'a sent offer is not deleted');
SELECT pg_temp.expect_ok($$UPDATE offer SET status = 'cancelled', sent_at = sent_at WHERE id = '00000000-0000-0000-0000-000000000c21'$$, 'a sent offer is cancelled');
