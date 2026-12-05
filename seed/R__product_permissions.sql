-- Permissions for the product catalog API (axil-rep-BE AXILR-51). Idempotent.
-- catalog.manage: create and edit products. catalog.availability: switch a product's availability override (warehouse manager or admin).
INSERT INTO permission (code, description) VALUES
    ('catalog.manage',       'Create, edit and deactivate products'),
    ('catalog.availability', 'Set a product available or unavailable by hand (override of stock-based availability)')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id FROM role r CROSS JOIN permission p
WHERE (r.code = 'admin' AND p.code IN ('catalog.manage', 'catalog.availability'))
   OR (r.code = 'warehouse_manager' AND p.code = 'catalog.availability')
ON CONFLICT DO NOTHING;
