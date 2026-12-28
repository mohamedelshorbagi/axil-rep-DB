-- AXILR-199 District and Area Managers plan their own week (approved with the manager plans feature, 2026-12-28). Idempotent; never removes a grant.
-- Named to sort after the seeds that create the roles and the permission.
INSERT INTO role_permission (role_id, permission_id)
SELECT r.id, p.id
FROM role r CROSS JOIN permission p
WHERE r.code IN ('district_manager', 'area_manager') AND p.code = 'plans.edit'
ON CONFLICT DO NOTHING;
