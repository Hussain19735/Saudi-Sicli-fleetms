defmodule Fleetms.Repo.TenantMigrations.BreakdownProjectNameNumber do
  @moduledoc "Free-text project name/number on breakdown reports. Idempotent."
  use Ecto.Migration

  def up do
    for col <- ~w(project_name project_number) do
      execute("ALTER TABLE \"#{prefix()}\".issues ADD COLUMN IF NOT EXISTS #{col} text")
    end

    # Backfill from the linked project where present.
    execute("""
    UPDATE "#{prefix()}".issues i
    SET project_name = COALESCE(i.project_name, p.name),
        project_number = COALESCE(i.project_number, p.project_code)
    FROM "#{prefix()}".projects p
    WHERE i.project_id = p.id
    """)
  end

  def down do
    for col <- ~w(project_name project_number) do
      execute("ALTER TABLE \"#{prefix()}\".issues DROP COLUMN IF EXISTS #{col}")
    end
  end
end
