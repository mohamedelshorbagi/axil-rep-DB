\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;
DO $$ BEGIN
  IF (SELECT count(*) FROM pricing_rule) <> 5 THEN RAISE EXCEPTION 'FAIL expected 5 pricing rules'; END IF;
  IF (SELECT value FROM pricing_rule WHERE key='cash_discount_pct') <> 2 THEN RAISE EXCEPTION 'FAIL cash discount default'; END IF;
  IF (SELECT value FROM pricing_rule WHERE key='point_value_egp') <> 0.10 THEN RAISE EXCEPTION 'FAIL point value default'; END IF;
  RAISE NOTICE 'PASS pricing defaults seeded';
END $$;
UPDATE pricing_rule SET value = 3 WHERE key = 'cash_discount_pct';
\i seed/R__pricing_defaults.sql
DO $$ BEGIN
  IF (SELECT value FROM pricing_rule WHERE key='cash_discount_pct') <> 3 THEN RAISE EXCEPTION 'FAIL re-seed overwrote an edited rule'; END IF;
  RAISE NOTICE 'PASS values editable and kept on re-seed';
END $$;
SELECT pg_temp.expect_fail($$UPDATE pricing_rule SET value = 101 WHERE key='cash_discount_pct'$$, 'percent above 100 rejected');
SELECT pg_temp.expect_fail($$UPDATE pricing_rule SET value = -1 WHERE key='egp_per_point'$$, 'negative rule rejected');
SELECT pg_temp.expect_fail($$INSERT INTO pricing_rule (key, value, unit) VALUES ('x', 1, 'kg')$$, 'unknown unit rejected');
INSERT INTO area (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000000a1', 'CAI', 'Cairo', 'القاهرة');
INSERT INTO area (code, name_en, name_ar, parent_id) VALUES ('CAI-N', 'North Cairo', 'شمال القاهرة', '00000000-0000-0000-0000-0000000000a1');
SELECT pg_temp.expect_fail($$INSERT INTO area (code, name_en, name_ar) VALUES ('CAI', 'dup', 'dup')$$, 'duplicate area code rejected');
SELECT pg_temp.expect_fail($$UPDATE area SET parent_id = id WHERE code = 'CAI'$$, 'area cannot be its own parent');
SELECT pg_temp.expect_fail($$DELETE FROM area WHERE code = 'CAI'$$, 'area with children cannot be deleted');
INSERT INTO customer_class (kind, code, name_en, name_ar) VALUES ('doctor', 'A', 'A', 'أ'), ('pharmacy', 'A', 'A', 'أ');
SELECT pg_temp.expect_fail($$INSERT INTO customer_class (kind, code, name_en, name_ar) VALUES ('doctor', 'A', 'x', 'x')$$, 'class code unique per kind');
SELECT pg_temp.expect_fail($$INSERT INTO customer_class (kind, code, name_en, name_ar) VALUES ('rep', 'B', 'x', 'x')$$, 'class kind limited');
INSERT INTO specialty (code, name_en, name_ar) VALUES ('CARD', 'Cardiology', 'قلب');
SELECT pg_temp.expect_fail($$INSERT INTO specialty (code, name_en, name_ar) VALUES ('CARD', 'x', 'x')$$, 'duplicate specialty rejected');
INSERT INTO expense_type (code, name_en, name_ar) VALUES ('FUEL', 'Fuel', 'وقود');
SELECT pg_temp.expect_fail($$INSERT INTO expense_type (code, name_en, name_ar) VALUES ('FUEL', 'x', 'x')$$, 'duplicate expense type rejected');
