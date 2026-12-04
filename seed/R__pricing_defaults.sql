-- Default pricing and loyalty rules. Non-destructive: edited values survive a re-seed.
INSERT INTO pricing_rule (key, value, unit, description) VALUES
 ('cash_discount_pct',               2,     'percent', 'Cash discount applied after the product discount'),
 ('special_discount_threshold_egp',  5000,  'egp',     'Order total above which the pharmacy may ask for a special discount'),
 ('point_value_egp',                 0.10,  'egp',     'Value of one loyalty point'),
 ('egp_per_point',                   10,    'egp',     'EGP of delivered orders or approved invoices that earn one point'),
 ('points_expiry_months',            12,    'months',  'Months after which earned points expire')
ON CONFLICT (key) DO NOTHING;
