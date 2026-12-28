-- Employee hierarchy screen: the permissions the web app and the API check. Forward-only.
INSERT INTO permission (code, description) VALUES
    ('hierarchy.view',   'View the employee hierarchy'),
    ('hierarchy.manage', 'Change who each employee reports to')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

-- Admin only at first; other roles can be given these on the Roles screen.
-- On an empty database the admin role does not exist yet: the identity seed, which runs after all
-- versioned migrations, then grants admin every permission, these two included.
INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id
FROM role r CROSS JOIN permission p
WHERE r.code = 'admin' AND p.code IN ('hierarchy.view', 'hierarchy.manage')
ON CONFLICT DO NOTHING;
