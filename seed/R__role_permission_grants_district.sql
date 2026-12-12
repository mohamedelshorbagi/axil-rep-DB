-- AXILR-195 Permissions the district manager screens of the web app check. Idempotent; never removes a grant. Named to sort after the seeds that create the roles.
INSERT INTO permission (code, description) VALUES
    ('district.view',       'View the district dashboard of the reps below you'),
    ('joint_visits.manage', 'Confirm joint visits or propose another time'),
    ('pharmacies.view',     'View the pharmacies linked to your doctors'),
    ('pharmacies.manage',   'Add a pharmacy linked to your doctors')
ON CONFLICT (code) DO UPDATE SET description = EXCLUDED.description;

-- ASSUMED grants (to confirm with the owner): admin and the three medical manager levels; reps and the sales side get none.
INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id
FROM role r CROSS JOIN permission p
WHERE r.code IN ('admin', 'bu_manager', 'area_manager', 'district_manager')
  AND p.code IN ('district.view', 'joint_visits.manage', 'pharmacies.view', 'pharmacies.manage')
ON CONFLICT DO NOTHING;
