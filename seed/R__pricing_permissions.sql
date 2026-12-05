-- Permissions for the pricing-rule and master-data admin APIs (axil-rep-BE AXILR-53). Idempotent; admin holds them like every permission.
INSERT INTO permission (code, description) VALUES
    ('pricing.manage',     'View and edit the pricing and loyalty rules'),
    ('master_data.manage', 'Add, edit, deactivate and delete master data (areas, specialties, classes, product lines, expense types)')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id FROM role r CROSS JOIN permission p WHERE r.code = 'admin' AND p.code IN ('pricing.manage', 'master_data.manage')
ON CONFLICT DO NOTHING;
