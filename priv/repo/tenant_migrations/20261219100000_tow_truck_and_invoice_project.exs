defmodule Fleetms.Repo.TenantMigrations.TowTruckAndInvoiceProject do
  @moduledoc """
  Tow-truck flag on breakdown reports (replaces the replacement-vehicle
  question in the UI; the old column is kept) and free-text project
  name/number on invoices. Idempotent.
  """
  use Ecto.Migration

  def up do
    execute(
      "ALTER TABLE \"#{prefix()}\".issues ADD COLUMN IF NOT EXISTS tow_truck_required boolean DEFAULT false"
    )

    for col <- ~w(project_name project_number) do
      execute("ALTER TABLE \"#{prefix()}\".invoices ADD COLUMN IF NOT EXISTS #{col} text")
    end

    # Backfill invoice project from the linked breakdown, else the vehicle.
    execute("""
    UPDATE "#{prefix()}".invoices inv
    SET project_name = COALESCE(inv.project_name, i.project_name, p.name),
        project_number = COALESCE(inv.project_number, i.project_number, p.project_code)
    FROM "#{prefix()}".issues i
    LEFT JOIN "#{prefix()}".projects p ON p.id = i.project_id
    WHERE inv.breakdown_id = i.id
    """)

    execute("""
    UPDATE "#{prefix()}".invoices inv
    SET project_name = COALESCE(inv.project_name, p.name),
        project_number = COALESCE(inv.project_number, p.project_code)
    FROM "#{prefix()}".vehicles v
    JOIN "#{prefix()}".projects p ON p.id = v.project_id
    WHERE inv.vehicle_id = v.id
    """)
  end

  def down do
    execute("ALTER TABLE \"#{prefix()}\".issues DROP COLUMN IF EXISTS tow_truck_required")

    for col <- ~w(project_name project_number) do
      execute("ALTER TABLE \"#{prefix()}\".invoices DROP COLUMN IF EXISTS #{col}")
    end
  end
end
