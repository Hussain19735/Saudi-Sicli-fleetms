defmodule Fleetms.Repo.TenantMigrations.FireTruckProjectFields do
  @moduledoc "Fire-truck project contact fields on vehicles. Idempotent."
  use Ecto.Migration

  def up do
    p = prefix()

    for col <- ~w(project_name project_number project_manager_name project_manager_mobile) do
      execute("ALTER TABLE \"#{p}\".vehicles ADD COLUMN IF NOT EXISTS #{col} varchar")
    end

    execute("CREATE INDEX IF NOT EXISTS idx_vehicles_type ON \"#{p}\".vehicles (type)")
  end

  def down, do: :ok
end
