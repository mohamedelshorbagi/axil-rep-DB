-- Repeatable and idempotent: safe to run on every deploy. Reference data only, no company data.
-- Later tasks add their own permissions and role grants in their own repeatable seeds.

INSERT INTO role (code, name_en, name_ar, hierarchy) VALUES
    ('bu_manager',        'BU Manager',        'مدير وحدة الأعمال', 'medical'),
    ('area_manager',      'Area Manager',      'مدير المنطقة',      'medical'),
    ('district_manager',  'District Manager',  'مدير الحي',         'medical'),
    ('medical_rep',       'Medical Rep',       'مندوب طبي',         'medical'),
    ('sales_manager',     'Sales Manager',     'مدير المبيعات',     'sales'),
    ('sales_supervisor',  'Sales Supervisor',  'مشرف المبيعات',     'sales'),
    ('sales_rep',         'Sales Rep',         'مندوب مبيعات',      'sales'),
    ('tele_sales',        'Tele Sales',        'مبيعات هاتفية',     'sales'),
    ('warehouse_manager', 'Warehouse Manager', 'مدير المخزن',       'warehouse'),
    ('admin',             'Admin',             'مدير النظام',       'admin'),
    ('pharmacy',          'Pharmacy',          'صيدلية',            'pharmacy')
ON CONFLICT (code) DO UPDATE
    SET name_en = EXCLUDED.name_en, name_ar = EXCLUDED.name_ar, hierarchy = EXCLUDED.hierarchy;

INSERT INTO permission (code, description) VALUES
    ('users.manage',    'Create, edit and deactivate users and assign roles and scopes'),
    ('roles.manage',    'Edit roles and their permissions'),
    ('modules.manage',  'Switch product modules on or off'),
    ('audit.view',      'View the audit log')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

-- Admin sees and does everything.
INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id FROM role r CROSS JOIN permission p WHERE r.code = 'admin'
ON CONFLICT DO NOTHING;
