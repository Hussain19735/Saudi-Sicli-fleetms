defmodule Fleetms.Repo.TenantMigrations.BackfillKeyCompanyOwner do
  @moduledoc """
  The 102 rented Key Company cars were imported as vehicle numbers
  2001-2102, but the XLSX parser shifted columns after blank cells, so
  the 76 rows with blank driver/city/project lost owner_source/notes
  (only 26 matched the Key Company filter). Backfill that exact batch.
  Idempotent: only fills rows still missing the owner.
  """
  use Ecto.Migration

  def up do
    p = prefix()

    execute("""
    UPDATE "#{p}".vehicles
    SET owner_source = 'شركة المفتاح - سيارة مستأجرة',
        notes = COALESCE(NULLIF(notes, ''), 'سيارة مستأجرة - شركة المفتاح')
    WHERE vehicle_number ~ '^(200[1-9]|20[1-9][0-9]|210[0-2])$'
      AND (owner_source IS NULL OR owner_source = '')
    """)
  end

  def down, do: :ok
end
