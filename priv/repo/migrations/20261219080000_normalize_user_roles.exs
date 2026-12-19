defmodule Fleetms.Repo.Migrations.NormalizeUserRoles do
  @moduledoc """
  Repair role values on accounts created before the stage-1 role model:
  normalize case/spacing/aliases, give legacy `admin` accounts the
  `company_admin` role too, and give role-less accounts a role (the first
  user of an organization becomes its Company Admin, others Employee).
  Idempotent: safe to run on already-normalized data.
  """
  use Ecto.Migration

  def up do
    # Normalize formatting and aliases in place.
    execute("""
    UPDATE users
    SET roles = (
      SELECT array_agg(DISTINCT normalized)
      FROM (
        SELECT CASE lower(replace(replace(trim(r), ' ', '_'), '-', '_'))
                 WHEN 'maintenance' THEN 'maintenance_team'
                 WHEN 'maintenanceteam' THEN 'maintenance_team'
                 WHEN 'companyadmin' THEN 'company_admin'
                 WHEN 'fleetmanager' THEN 'fleet_manager'
                 WHEN 'user' THEN 'employee'
                 ELSE lower(replace(replace(trim(r), ' ', '_'), '-', '_'))
               END AS normalized
        FROM unnest(roles) AS r
        WHERE trim(r) <> ''
      ) s
    )
    WHERE roles IS NOT NULL AND cardinality(roles) > 0
    """)

    # Legacy admin-only accounts are Company Admins.
    execute("""
    UPDATE users
    SET roles = array_append(roles, 'company_admin')
    WHERE 'admin' = ANY(roles) AND NOT ('company_admin' = ANY(roles))
    """)

    # Role-less first user of an organization becomes its Company Admin.
    execute("""
    UPDATE users u
    SET roles = ARRAY['company_admin', 'admin']
    WHERE (u.roles IS NULL OR cardinality(u.roles) = 0)
      AND u.id = (
        SELECT u2.id FROM users u2
        WHERE u2.organization_id = u.organization_id
        ORDER BY u2.created_at ASC, u2.id ASC
        LIMIT 1
      )
    """)

    # Any remaining role-less accounts become Employees.
    execute("""
    UPDATE users
    SET roles = ARRAY['employee']
    WHERE roles IS NULL OR cardinality(roles) = 0
    """)
  end

  def down do
    # Role normalization is not reversible; normalized values remain valid
    # for every role check.
    :ok
  end
end
