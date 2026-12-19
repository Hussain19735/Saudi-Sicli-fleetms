defmodule Fleetms.Repo.TenantMigrations.PerformanceIndexes do
  @moduledoc "Performance hardening: indexes for heavy tenant queries. Idempotent."
  use Ecto.Migration

  @indexes [
    {:issues, [:status]},
    {:issues, [:vehicle_id]},
    {:issues, [:project_id]},
    {:issues, [:city_id]},
    {:issues, [:workshop_id]},
    {:issues, [:reported_by_id]},
    {:issues, [:created_at]},
    {:issues, [:fault_category]},
    {:issues, [:priority]},
    {:issues, [:status, :created_at]},
    {:vehicles, [:status]},
    {:vehicles, [:project_id]},
    {:vehicles, [:city_id]},
    {:vehicles, [:driver_id]},
    {:vehicles, [:license_plate]},
    {:vehicles, [:vehicle_number]},
    {:vehicles, [:insurance_expiry_date]},
    {:vehicles, [:registration_expiry_date]},
    {:vehicles, [:inspection_expiry_date]},
    {:invoices, [:status]},
    {:invoices, [:vehicle_id]},
    {:invoices, [:workshop_id]},
    {:invoices, [:invoice_date]},
    {:invoices, [:breakdown_id]},
    {:drivers, [:city_id]},
    {:drivers, [:project_id]},
    {:drivers, [:vehicle_id]},
    {:projects, [:city_id]},
    {:projects, [:status]},
    {:workshops, [:city_id]},
    {:cities, [:name_ar]}
  ]

  def up do
    for {table, cols} <- @indexes do
      name = "#{table}_#{Enum.join(cols, "_")}_perf_idx"
      col_list = Enum.map_join(cols, ", ", &"\"#{&1}\"")

      # Skip silently if table/column is absent in an older tenant schema.
      execute("""
      DO $$
      BEGIN
        IF to_regclass('"#{prefix()}"."#{table}"') IS NOT NULL
           AND NOT EXISTS (
             SELECT 1 FROM unnest(ARRAY[#{Enum.map_join(cols, ",", &"'#{&1}'")}]) AS c
             WHERE NOT EXISTS (
               SELECT 1 FROM information_schema.columns
               WHERE table_schema = '#{prefix()}' AND table_name = '#{table}' AND column_name = c
             )
           ) THEN
          EXECUTE 'CREATE INDEX IF NOT EXISTS "#{name}" ON "#{prefix()}"."#{table}" (#{col_list})';
        END IF;
      END $$;
      """)
    end
  end

  def down do
    for {table, cols} <- @indexes do
      name = "#{table}_#{Enum.join(cols, "_")}_perf_idx"
      execute("DROP INDEX IF EXISTS \"#{prefix()}\".\"#{name}\"")
    end
  end
end
