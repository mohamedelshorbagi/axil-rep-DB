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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000004a1', 'Keeper', 'keeper@inv.test');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000004b0', 'INV', 'Inventory line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES
  ('00000000-0000-0000-0000-0000000004b1', 'INV-1', '00000000-0000-0000-0000-0000000004b0', 'Item 1', 'صنف 1', 10, 12),
  ('00000000-0000-0000-0000-0000000004b2', 'INV-2', '00000000-0000-0000-0000-0000000004b0', 'Item 2', 'صنف 2', 10, 12);
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000004c0', 'INV-PH', 'Inv Pharmacy');
INSERT INTO customer_order (id, pharmacy_id, status, payment_method) VALUES
  ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004c0', 'requested', 'cash'),
  ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004c0', 'requested', 'cash');

-- ---- batches ---------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO stock_batch (id, product_id, batch_no, expiry_date) VALUES ('00000000-0000-0000-0000-0000000004e1', '00000000-0000-0000-0000-0000000004b1', 'B-100', current_date + 400)$$, 'a batch is created empty');
SELECT pg_temp.expect_ok($$INSERT INTO stock_batch (id, product_id, batch_no, expiry_date) VALUES ('00000000-0000-0000-0000-0000000004e2', '00000000-0000-0000-0000-0000000004b1', 'B-200', current_date + 200)$$, 'a second batch of the same product');
SELECT pg_temp.expect_fail($$INSERT INTO stock_batch (product_id, batch_no, expiry_date) VALUES ('00000000-0000-0000-0000-0000000004b1', 'B-100', current_date + 10)$$, 'a batch number is used once per product');
SELECT pg_temp.expect_ok($$INSERT INTO stock_batch (product_id, batch_no, expiry_date) VALUES ('00000000-0000-0000-0000-0000000004b2', 'B-100', current_date + 10)$$, 'another product may reuse the batch number');
SELECT pg_temp.expect_fail($$INSERT INTO stock_batch (product_id, batch_no, expiry_date, units) VALUES ('00000000-0000-0000-0000-0000000004b1', 'B-300', current_date + 10, 50)$$, 'a batch cannot start with stock');
SELECT pg_temp.expect_fail($$INSERT INTO stock_batch (product_id, batch_no, expiry_date) VALUES ('00000000-0000-0000-0000-0000000004b1', '   ', current_date + 10)$$, 'a blank batch number rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stock_batch (product_id, batch_no) VALUES ('00000000-0000-0000-0000-0000000004b1', 'B-400')$$, 'a batch needs an expiry date');
SELECT pg_temp.expect_fail($$INSERT INTO stock_batch (product_id, batch_no, expiry_date) VALUES ('00000000-0000-0000-0000-0000000004ff', 'B-500', current_date + 10)$$, 'a batch of an unknown product rejected');
SELECT pg_temp.expect_fail($$UPDATE stock_batch SET batch_no = 'B-999' WHERE id = '00000000-0000-0000-0000-0000000004e1'$$, 'a batch number cannot change');
SELECT pg_temp.expect_fail($$UPDATE stock_batch SET product_id = '00000000-0000-0000-0000-0000000004b2' WHERE id = '00000000-0000-0000-0000-0000000004e1'$$, 'a batch cannot move to another product');
SELECT pg_temp.expect_ok($$UPDATE stock_batch SET expiry_date = current_date + 500 WHERE id = '00000000-0000-0000-0000-0000000004e1'$$, 'an expiry date can be corrected');
SELECT pg_temp.expect_fail($$UPDATE stock_batch SET units = 99 WHERE id = '00000000-0000-0000-0000-0000000004e1'$$, 'the on-hand number cannot be edited directly');

-- ---- movements -------------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units, user_id) VALUES ('00000000-0000-0000-0000-0000000004e1', 'receipt', 100, '00000000-0000-0000-0000-0000000004a1')$$, 'stock is received');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stock_batch WHERE id = '00000000-0000-0000-0000-0000000004e1' AND units = 100$$, 'the batch holds what was received');
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e2', 'receipt', 40)$$, 'a second batch is received');
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-0000000004e1', 'issue', -30, 'order', '00000000-0000-0000-0000-0000000004d1')$$, 'stock is issued to an order');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stock_batch WHERE id = '00000000-0000-0000-0000-0000000004e1' AND units = 70$$, 'the batch went down by what was issued');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e1', 'issue', -71)$$, 'issuing more than the batch holds rejected');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stock_batch WHERE id = '00000000-0000-0000-0000-0000000004e1' AND units = 70$$, 'a refused movement changes nothing');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE (SELECT count(*) FROM stock_movement) = 4$$, 'a refused movement leaves no row');
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e1', 'issue', -70)$$, 'a batch can be emptied exactly');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e1', 'write_off', -1)$$, 'an empty batch cannot go negative');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e1', 'receipt', 0)$$, 'a movement of zero rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e1', 'receipt', -5)$$, 'a receipt cannot take stock away');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e1', 'return_in', -5)$$, 'a return cannot take stock away');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e2', 'issue', 5)$$, 'an issue cannot add stock');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e2', 'write_off', 5)$$, 'a write-off cannot add stock');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e2', 'adjustment', 5)$$, 'an adjustment needs a note');
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units, note) VALUES ('00000000-0000-0000-0000-0000000004e2', 'adjustment', -4, 'Stock count: 4 short')$$, 'a stock count can take stock away');
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units, note) VALUES ('00000000-0000-0000-0000-0000000004e2', 'adjustment', 2, 'Stock count: 2 found')$$, 'and add stock');
SELECT pg_temp.expect_ok($$INSERT INTO stock_movement (batch_id, type, units, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-0000000004e2', 'return_in', 3, 'return', '00000000-0000-0000-0000-0000000004d2')$$, 'a sellable return adds stock');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units, ref_type) VALUES ('00000000-0000-0000-0000-0000000004e2', 'receipt', 1, 'order')$$, 'a reference needs both its type and id');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units, ref_type, ref_id) VALUES ('00000000-0000-0000-0000-0000000004e2', 'receipt', 1, 'Order', '00000000-0000-0000-0000-0000000004d1')$$, 'a reference type is lower case words');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004e2', 'steal', 1)$$, 'unknown movement type rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units) VALUES ('00000000-0000-0000-0000-0000000004ff', 'receipt', 1)$$, 'a movement on an unknown batch rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stock_movement (batch_id, type, units, note) VALUES ('00000000-0000-0000-0000-0000000004e2', 'receipt', 1, repeat('x', 501))$$, 'a note over 500 characters rejected');
SELECT pg_temp.expect_ok($$SELECT 1 FROM stock_batch WHERE id = '00000000-0000-0000-0000-0000000004e2' AND units = 41$$, '40 - 4 + 2 + 3 is on hand');

-- ---- the log is append-only -------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$UPDATE stock_movement SET units = 1000 WHERE id = (SELECT min(id) FROM stock_movement)$$, 'a movement cannot be edited');
SELECT pg_temp.expect_fail($$DELETE FROM stock_movement WHERE id = (SELECT min(id) FROM stock_movement)$$, 'a movement cannot be deleted');
SELECT pg_temp.expect_fail($$TRUNCATE stock_movement$$, 'the log cannot be truncated');
SELECT pg_temp.expect_fail($$DELETE FROM stock_batch WHERE id = '00000000-0000-0000-0000-0000000004e1'$$, 'a batch with history cannot be deleted');
SELECT pg_temp.expect_ok($$DELETE FROM app_user WHERE id = '00000000-0000-0000-0000-0000000004a1'$$, 'deleting the user keeps the movement');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE EXISTS (SELECT 1 FROM stock_movement WHERE user_id IS NULL AND type = 'receipt' AND units = 100)$$, 'the movement outlives its user');

-- ---- minimum levels --------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_ok($$INSERT INTO stock_min_level (product_id, min_units) VALUES ('00000000-0000-0000-0000-0000000004b1', 20)$$, 'a minimum level is set');
SELECT pg_temp.expect_fail($$INSERT INTO stock_min_level (product_id, min_units) VALUES ('00000000-0000-0000-0000-0000000004b1', 30)$$, 'one minimum per product');
SELECT pg_temp.expect_fail($$INSERT INTO stock_min_level (product_id, min_units) VALUES ('00000000-0000-0000-0000-0000000004b2', -1)$$, 'a negative minimum rejected');
SELECT pg_temp.expect_ok($$UPDATE stock_min_level SET min_units = 0 WHERE product_id = '00000000-0000-0000-0000-0000000004b1'$$, 'a minimum of zero is allowed');
SELECT pg_temp.expect_ok($$UPDATE stock_min_level SET min_units = 20 WHERE product_id = '00000000-0000-0000-0000-0000000004b1'$$, 'and can be set again');

-- ---- reservations ----------------------------------------------------------------------------------------------------------------------------
-- product 1 now holds 0 + 41 = 41 on hand
SELECT pg_temp.expect_ok($$INSERT INTO stock_reservation (id, order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004f1', '00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004b1', 30)$$, 'stock is reserved for an order');
SELECT pg_temp.expect_fail($$INSERT INTO stock_reservation (order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004d1', '00000000-0000-0000-0000-0000000004b1', 5)$$, 'one active reservation per order line');
SELECT pg_temp.expect_fail($$INSERT INTO stock_reservation (order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b1', 12)$$, 'reserving more than is free rejected');
SELECT pg_temp.expect_ok($$INSERT INTO stock_reservation (id, order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004f2', '00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b1', 11)$$, 'reserving exactly what is free');
SELECT pg_temp.expect_fail($$INSERT INTO stock_reservation (order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b2', 1)$$, 'a product with no stock cannot be reserved');
SELECT pg_temp.expect_fail($$INSERT INTO stock_reservation (order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b2', 0)$$, 'a reservation of zero rejected');
SELECT pg_temp.expect_fail($$INSERT INTO stock_reservation (order_id, product_id, units, status, closed_at) VALUES ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b2', 1, 'released', now())$$, 'a reservation starts active');
SELECT pg_temp.expect_ok($$SELECT 1 FROM product_stock WHERE product_id = '00000000-0000-0000-0000-0000000004b1' AND on_hand = 41 AND reserved = 41 AND available = 0 AND min_units = 20$$, 'the view shows on hand, reserved and free');
SELECT pg_temp.expect_ok($$SELECT 1 FROM product_stock WHERE product_id = '00000000-0000-0000-0000-0000000004b2' AND on_hand = 0 AND reserved = 0 AND available = 0 AND min_units IS NULL$$, 'a product with no batch shows zero');
SELECT pg_temp.expect_ok($$UPDATE stock_reservation SET units = 5 WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'a reservation can be made smaller');
SELECT pg_temp.expect_fail($$UPDATE stock_reservation SET units = 12 WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'or larger only up to what is free');
SELECT pg_temp.expect_fail($$UPDATE stock_reservation SET order_id = '00000000-0000-0000-0000-0000000004d1' WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'a reservation cannot move to another order');
SELECT pg_temp.expect_fail($$UPDATE stock_reservation SET status = 'released' WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'closing needs its time');
SELECT pg_temp.expect_fail($$UPDATE stock_reservation SET closed_at = now() WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'a close time needs a closed status');
SELECT pg_temp.expect_ok($$UPDATE stock_reservation SET status = 'released', closed_at = now() WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'a reservation is released');
SELECT pg_temp.expect_fail($$UPDATE stock_reservation SET units = 6 WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'a released reservation cannot change');
SELECT pg_temp.expect_fail($$UPDATE stock_reservation SET status = 'active', closed_at = NULL WHERE id = '00000000-0000-0000-0000-0000000004f2'$$, 'a released reservation cannot be reopened');
SELECT pg_temp.expect_ok($$INSERT INTO stock_reservation (order_id, product_id, units) VALUES ('00000000-0000-0000-0000-0000000004d2', '00000000-0000-0000-0000-0000000004b1', 11)$$, 'the released units are free again');
SELECT pg_temp.expect_ok($$UPDATE stock_reservation SET status = 'fulfilled', closed_at = now() WHERE id = '00000000-0000-0000-0000-0000000004f1'$$, 'a reservation is fulfilled when its stock is issued');
SELECT pg_temp.expect_ok($$SELECT 1 FROM product_stock WHERE product_id = '00000000-0000-0000-0000-0000000004b1' AND reserved = 11$$, 'only active reservations are held');
SELECT pg_temp.expect_ok($$DELETE FROM customer_order WHERE id = '00000000-0000-0000-0000-0000000004d2'$$, 'deleting an order');
SELECT pg_temp.expect_ok($$SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM stock_reservation WHERE order_id = '00000000-0000-0000-0000-0000000004d2')$$, 'its reservations go with it');
SELECT pg_temp.expect_fail($$DELETE FROM product WHERE id = '00000000-0000-0000-0000-0000000004b1'$$, 'a product with stock cannot be deleted');
SELECT pg_temp.expect_ok($$SELECT 1 FROM pg_indexes WHERE tablename = 'stock_batch' AND indexname = 'stock_batch_pick_idx'$$, 'the picking index exists');
