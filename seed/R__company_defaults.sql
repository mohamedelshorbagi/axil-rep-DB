-- Default settings and modules. Idempotent and non-destructive: existing (edited) rows are left alone.
INSERT INTO company_setting (key, value, description) VALUES
 ('branding.company_name',        '"AXIL-REP"',          'Display name; each company overrides'),
 ('branding.logo_url',            '""',                  'Logo URL; empty means default'),
 ('branding.primary_color',       '"#10b981"',           'Primary UI colour'),
 ('locale.default',               '"en"',                'Default language (en or ar)'),
 ('locale.supported',             '["en","ar"]',         'Languages offered to users'),
 ('auth.password_token_hours',    '24',                  'Validity of set/reset password links'),
 ('gps.sales_checkin_radius_m',   '50',                  'Sales rep delivery check-in zone (metres)'),
 ('gps.medical_visit_radius_m',   '200',                 'ASSUMED medical rep visit zone (metres); confirm with the client'),
 ('validation.rejection_reason_min_chars', '10',         'ASSUMED minimum length of a rejection reason'),
 ('sync.offline_conflict_rule',   '"server_wins"',       'ASSUMED offline conflict rule; confirm with the client'),
 ('retention.files_years',        '2',                   'Default file retention in years'),
 ('locale.time_zone',             '"Africa/Cairo"',      'Company time zone (IANA name) for day boundaries such as missed visits'),
 ('visits.missed_mark_hour',      '6',                   'Local hour the next morning when planned visits not made are marked missed')
ON CONFLICT (key) DO NOTHING;

INSERT INTO app_module (code, name_en, name_ar, sort_order) VALUES
 ('catalog',       'Catalog',          'الكتالوج',          10),
 ('orders',        'Orders',           'الطلبات',           20),
 ('tele_sales',    'Tele sales',       'المبيعات الهاتفية',  30),
 ('warehouse',     'Warehouse',        'المخزن',            40),
 ('doctors',       'Doctors',          'الأطباء',           50),
 ('weekly_plans',  'Weekly plans',     'الخطط الأسبوعية',    60),
 ('visits',        'Visits',           'الزيارات',          70),
 ('decks',         'E-detailing decks','العروض التقديمية',   80),
 ('marketing',     'Marketing',        'التسويق',           90),
 ('targets',       'Targets and expenses','الأهداف والمصروفات',100),
 ('returns',       'Returns',          'المرتجعات',         110),
 ('offers',        'Offers and points','العروض والنقاط',     120),
 ('notifications', 'Notifications',    'الإشعارات',         130),
 ('reports',       'Reports',          'التقارير',          140)
ON CONFLICT (code) DO NOTHING;
