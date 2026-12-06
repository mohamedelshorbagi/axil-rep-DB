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

INSERT INTO app_user (id, full_name, email) VALUES ('00000000-0000-0000-0000-0000000000a1', 'Tele', 'tele@o.test'), ('00000000-0000-0000-0000-0000000000a2', 'Rep', 'rep@o.test');
INSERT INTO pharmacy (id, system_code, name) VALUES ('00000000-0000-0000-0000-0000000000b1', 'OR-1', 'Order Pharmacy'), ('00000000-0000-0000-0000-0000000000b2', 'OR-2', 'Other Pharmacy');
INSERT INTO product_line (id, code, name_en, name_ar) VALUES ('00000000-0000-0000-0000-0000000000c1', 'OL', 'Line', 'خط');
INSERT INTO product (id, code, line_id, name_en, name_ar, pharmacy_price, public_price) VALUES
  ('00000000-0000-0000-0000-0000000000d1', 'OP-1', '00000000-0000-0000-0000-0000000000c1', 'P1', 'م1', 100, 120),
  ('00000000-0000-0000-0000-0000000000d2', 'OP-2', '00000000-0000-0000-0000-0000000000c1', 'P2', 'م2', 50, 60);

-- ---- orders -------------------------------------------------------------------------------------------------------------------------------
INSERT INTO customer_order (id, pharmacy_id, status, payment_method, gross_total, product_discount_total, cash_discount_pct, cash_discount_amount, net_total)
VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 1000, 100, 2, 18, 882);
SELECT pg_temp.expect_ok($$SELECT 1 FROM customer_order WHERE order_no IS NOT NULL$$, 'order gets its number');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET order_no = 1$$, 'order number cannot be set by hand');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b1', 'shipped', 'cash')$$, 'unknown status rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'barter')$$, 'unknown payment method rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000ff', 'requested', 'cash')$$, 'order for an unknown pharmacy rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b1', 'delivered', 'cash')$$, 'a new order cannot start as delivered');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b1', 'awaiting', 'cash')$$, 'a new order cannot start as awaiting');
SELECT pg_temp.expect_ok($$INSERT INTO customer_order (pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b1', 'preorder', 'credit')$$, 'an order can start as preorder');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, cash_discount_pct, cash_discount_amount) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'credit', 2, 10)$$, 'credit order cannot carry a cash discount');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, gross_total) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', -1)$$, 'negative total rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, cash_discount_pct) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 101)$$, 'cash discount over 100 percent rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, points_value) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 5)$$, 'points value without points rejected');

-- special discount: kind and value go together, percent stays within 100, amount needs a kind
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, special_discount_kind) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 'percent')$$, 'special discount kind without value rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, special_discount_kind, special_discount_value) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 'percent', 120)$$, 'special discount over 100 percent rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, special_discount_kind, special_discount_value) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 'voucher', 5)$$, 'unknown special discount kind rejected');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, status, payment_method, special_discount_amount) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 50)$$, 'special discount amount without a decision rejected');
SELECT pg_temp.expect_ok($$INSERT INTO customer_order (pharmacy_id, status, payment_method, special_discount_kind, special_discount_value, special_discount_amount, special_discount_by, special_discount_at) VALUES ('00000000-0000-0000-0000-0000000000b1', 'requested', 'cash', 'egp', 250, 250, '00000000-0000-0000-0000-0000000000a1', now())$$, 'an EGP special discount is stored with who decided');

-- ---- lifecycle ----------------------------------------------------------------------------------------------------------------------------
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'delivered' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'requested cannot jump to delivered');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'rejected' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'rejection needs a reason');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'awaiting' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'requested to awaiting');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'requested' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'awaiting back to requested after the decision');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'accepted' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'requested to accepted');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'cancelled' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'an accepted order cannot be cancelled');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'ontheway' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'accepted must pass preparing');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'preparing' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'accepted to preparing');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'ontheway' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'preparing to ontheway');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'delivered' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'ontheway to delivered');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'requested' WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'delivered is final');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET gross_total = 1001 WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'other fields can change without a status change');

INSERT INTO customer_order (id, pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000b1', 'preorder', 'cash');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'requested' WHERE id = '00000000-0000-0000-0000-0000000000f2'$$, 'preorder released to requested');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'rejected', reject_reason = 'Quantities exceed the usual monthly order' WHERE id = '00000000-0000-0000-0000-0000000000f2'$$, 'requested to rejected with a reason');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'requested' WHERE id = '00000000-0000-0000-0000-0000000000f2'$$, 'rejected is final');
INSERT INTO customer_order (id, pharmacy_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000f3', '00000000-0000-0000-0000-0000000000b1', 'preorder', 'cash');
SELECT pg_temp.expect_ok($$UPDATE customer_order SET status = 'cancelled', cancel_reason = 'changed my mind' WHERE id = '00000000-0000-0000-0000-0000000000f3'$$, 'preorder can be cancelled');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET status = 'accepted' WHERE id = '00000000-0000-0000-0000-0000000000f3'$$, 'cancelled is final');

-- ---- split pre-order ----------------------------------------------------------------------------------------------------------------------
INSERT INTO customer_order (id, pharmacy_id, parent_order_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000f4', '00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f1', 'preorder', 'cash');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, parent_order_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000f1', 'preorder', 'cash')$$, 'split order must keep the parent pharmacy');
SELECT pg_temp.expect_fail($$INSERT INTO customer_order (pharmacy_id, parent_order_id, status, payment_method) VALUES ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f4', 'preorder', 'cash')$$, 'a split order cannot be split again');
SELECT pg_temp.expect_fail($$UPDATE customer_order SET parent_order_id = id WHERE id = '00000000-0000-0000-0000-0000000000f4'$$, 'an order cannot be its own parent');
SELECT pg_temp.expect_fail($$DELETE FROM customer_order WHERE id = '00000000-0000-0000-0000-0000000000f1'$$, 'an order with a split child cannot be deleted');

-- ---- lines --------------------------------------------------------------------------------------------------------------------------------
INSERT INTO order_line (order_id, product_id, qty_requested, unit_price, product_discount_pct, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d1', 10, 100, 10, 90);
SELECT pg_temp.expect_fail($$INSERT INTO order_line (order_id, product_id, qty_requested, unit_price, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d1', 1, 100, 100)$$, 'one line per product in an order');
SELECT pg_temp.expect_fail($$INSERT INTO order_line (order_id, product_id, qty_requested, unit_price, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d2', 0, 50, 50)$$, 'quantity must be positive');
SELECT pg_temp.expect_fail($$INSERT INTO order_line (order_id, product_id, qty_requested, qty_accepted, unit_price, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d2', 2, -1, 50, 50)$$, 'accepted quantity cannot be negative');
SELECT pg_temp.expect_fail($$INSERT INTO order_line (order_id, product_id, qty_requested, unit_price, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d2', 2, 50, 60)$$, 'net price cannot exceed the list price');
SELECT pg_temp.expect_fail($$INSERT INTO order_line (order_id, product_id, qty_requested, unit_price, product_discount_pct, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d2', 2, 50, 101, 0)$$, 'product discount over 100 percent rejected');
SELECT pg_temp.expect_ok($$INSERT INTO order_line (order_id, product_id, qty_requested, qty_accepted, unit_price, unit_net_price) VALUES ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000d2', 4, 0, 50, 50)$$, 'tele sales may accept zero of a line');
SELECT pg_temp.expect_fail($$DELETE FROM product WHERE id = '00000000-0000-0000-0000-0000000000d1'$$, 'a product used in an order cannot be deleted');
UPDATE product SET pharmacy_price = 999 WHERE id = '00000000-0000-0000-0000-0000000000d1';
SELECT pg_temp.expect_ok($$SELECT 1 FROM order_line WHERE unit_price = 100 AND unit_net_price = 90$$, 'the line keeps its price snapshot when the product price changes');

-- ---- history ------------------------------------------------------------------------------------------------------------------------------
INSERT INTO order_status_history (order_id, from_status, to_status, changed_by) VALUES ('00000000-0000-0000-0000-0000000000f1', NULL, 'requested', '00000000-0000-0000-0000-0000000000a2');
INSERT INTO order_status_history (order_id, from_status, to_status, changed_by, reason) VALUES ('00000000-0000-0000-0000-0000000000f1', 'requested', 'accepted', '00000000-0000-0000-0000-0000000000a1', 'ok');
SELECT pg_temp.expect_fail($$INSERT INTO order_status_history (order_id, from_status, to_status) VALUES ('00000000-0000-0000-0000-0000000000f1', 'requested', 'requested')$$, 'history needs a real change');
SELECT pg_temp.expect_fail($$INSERT INTO order_status_history (order_id, to_status) VALUES ('00000000-0000-0000-0000-0000000000f1', 'lost')$$, 'history status must be a known one');
SELECT pg_temp.expect_fail($$INSERT INTO order_status_history (order_id, to_status) VALUES ('00000000-0000-0000-0000-0000000000ff', 'requested')$$, 'history needs an existing order');

-- ---- saved carts --------------------------------------------------------------------------------------------------------------------------
INSERT INTO saved_cart (id, pharmacy_id, name) VALUES ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000b1', 'Monthly restock');
SELECT pg_temp.expect_fail($$INSERT INTO saved_cart (pharmacy_id, name) VALUES ('00000000-0000-0000-0000-0000000000b1', '  monthly RESTOCK ')$$, 'cart names are unique per pharmacy ignoring case and spaces');
SELECT pg_temp.expect_ok($$INSERT INTO saved_cart (pharmacy_id, name) VALUES ('00000000-0000-0000-0000-0000000000b2', 'Monthly restock')$$, 'another pharmacy may use the same cart name');
SELECT pg_temp.expect_fail($$INSERT INTO saved_cart (pharmacy_id, name) VALUES ('00000000-0000-0000-0000-0000000000b1', '   ')$$, 'blank cart name rejected');
INSERT INTO saved_cart_line (cart_id, product_id, qty) VALUES ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000d1', 5);
SELECT pg_temp.expect_fail($$INSERT INTO saved_cart_line (cart_id, product_id, qty) VALUES ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000d1', 2)$$, 'one cart line per product');
SELECT pg_temp.expect_fail($$INSERT INTO saved_cart_line (cart_id, product_id, qty) VALUES ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000d2', 0)$$, 'cart quantity must be positive');
DELETE FROM saved_cart WHERE id = '00000000-0000-0000-0000-0000000000e1';
SELECT pg_temp.expect_ok($$SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM saved_cart_line)$$, 'deleting a cart deletes its lines');
