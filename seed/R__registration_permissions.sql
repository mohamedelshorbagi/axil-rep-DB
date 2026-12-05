-- Permission for reviewing pharmacy registration requests (axil-rep-BE AXILR-56). Idempotent.
-- Held by tele sales (who review registrations) and admin.
INSERT INTO permission (code, description) VALUES
    ('registrations.review', 'View pharmacy registration requests and their documents, accept or reject them')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id FROM role r CROSS JOIN permission p
WHERE r.code IN ('admin', 'tele_sales') AND p.code = 'registrations.review'
ON CONFLICT DO NOTHING;
