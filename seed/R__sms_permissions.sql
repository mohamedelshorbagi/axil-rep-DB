-- Permissions for the SMS report (axil-rep-BE AXILR-94). Idempotent; admin holds them like every permission.
INSERT INTO permission (code, description) VALUES
    ('sms.view',   'View the SMS report and the sms_messages list'),
    ('sms.resend', 'Resend failed SMS messages')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id FROM role r CROSS JOIN permission p WHERE r.code = 'admin' AND p.code IN ('sms.view', 'sms.resend')
ON CONFLICT DO NOTHING;
