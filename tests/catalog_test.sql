\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(stmt text, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    BEGIN EXECUTE stmt;
    EXCEPTION WHEN integrity_constraint_violation OR raise_exception THEN
        RAISE NOTICE 'PASS %', label; RETURN;
    END;
    RAISE EXCEPTION 'FAIL % (statement was accepted)', label;
END; $$;
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000000b1', 'L1', 'Line 1', 'خط 1');
SELECT pg_temp.expect_fail($$INSERT INTO product_line (code, name_en, name_ar) VALUES ('L1', 'dup', 'dup')$$, 'duplicate line code rejected');
INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price)
VALUES ('P1', '00000000-0000-0000-0000-0000000000b1', 'Product', 'منتج', 80.50, 100);
DO $$ BEGIN
  IF (SELECT availability_override FROM product WHERE code='P1') <> 'auto' THEN RAISE EXCEPTION 'FAIL default availability'; END IF;
  IF (SELECT product_discount_pct FROM product WHERE code='P1') <> 0 THEN RAISE EXCEPTION 'FAIL default discount'; END IF;
  RAISE NOTICE 'PASS product defaults (auto availability, 0 discount)';
END $$;
SELECT pg_temp.expect_fail($$INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('P1', '00000000-0000-0000-0000-0000000000b1', 'x', 'x', 1, 1)$$, 'duplicate product code rejected');
SELECT pg_temp.expect_fail($$INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('P2', '00000000-0000-0000-0000-0000000000b1', 'x', 'x', -1, 1)$$, 'negative pharmacy price rejected');
SELECT pg_temp.expect_fail($$INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('P3', '00000000-0000-0000-0000-0000000000b1', 'x', 'x', 1, -1)$$, 'negative public price rejected');
SELECT pg_temp.expect_fail($$INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price, product_discount_pct) VALUES ('P4', '00000000-0000-0000-0000-0000000000b1', 'x', 'x', 1, 1, 100.01)$$, 'discount above 100 rejected');
SELECT pg_temp.expect_fail($$INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price, availability_override) VALUES ('P5', '00000000-0000-0000-0000-0000000000b1', 'x', 'x', 1, 1, 'maybe')$$, 'unknown availability override rejected');
SELECT pg_temp.expect_fail($$INSERT INTO product (code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES ('P6', '00000000-0000-0000-0000-0000000000ff', 'x', 'x', 1, 1)$$, 'unknown line rejected');
SELECT pg_temp.expect_fail($$DELETE FROM product_line WHERE code='L1'$$, 'line with products cannot be deleted');
