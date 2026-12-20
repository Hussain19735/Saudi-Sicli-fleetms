defmodule Fleetms.Repo.TenantMigrations.PerformancePaginationIndexes do
  use Ecto.Migration

  @indexes [
    {:vehicles, [:type, :created_at]},
    {:vehicles, [:type, :status]},
    {:vehicles, [:owner_source]},
    {:vehicles, [:created_at]},
    {:issues, [:created_at]},
    {:invoices, [:created_at]},
    {:drivers, [:name]},
    {:projects, [:name]}
  ]
  def up do
    for {table, cols} <- @indexes do
      name = "#{table}_#{Enum.join(cols, "_")}_page_idx"
      col_list = Enum.map_join(cols, ", ", &"\"#{&1}\"")

      execute("""
      DO $$ BEGIN
        IF to_regclass('"#{prefix()}"."#{table}"') IS NOT NULL THEN
          EXECUTE 'CREATE INDEX IF NOT EXISTS "#{name}" ON "#{prefix()}"."#{table}" (#{col_list})';
        END IF;
      END $$;
      """)
    end
  end

  def down do
    for {table, cols} <- @indexes do
      execute(
        "DROP INDEX IF EXISTS \"#{prefix()}\".\"#{table}_#{Enum.join(cols, "_")}_page_idx\""
      )
    end
  end
end
