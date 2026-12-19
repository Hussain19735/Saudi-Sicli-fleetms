defmodule Fleetms.Repo.TenantMigrations.VehicleOwnerSourceNotes do
  @moduledoc "Owner/source grouping (e.g. rented Key Company vehicles) and notes. Idempotent."
  use Ecto.Migration

  def up do
    p = prefix()
    execute("ALTER TABLE \"#{p}\".vehicles ADD COLUMN IF NOT EXISTS owner_source varchar")
    execute("ALTER TABLE \"#{p}\".vehicles ADD COLUMN IF NOT EXISTS notes varchar")

    execute(
      "CREATE INDEX IF NOT EXISTS idx_vehicles_owner_source ON \"#{p}\".vehicles (owner_source)"
    )
  end

  def down, do: :ok
end
