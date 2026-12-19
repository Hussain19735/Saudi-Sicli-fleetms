defmodule Fleetms.Repo.TenantMigrations.Stage3BreakdownsWorkshopsInvoices do
  @moduledoc "Stage 3: workshops, invoices, breakdown fields on issues. Idempotent."
  use Ecto.Migration

  def up do
    create_if_not_exists table(:workshops, primary_key: false, prefix: prefix()) do
      add :id, :uuid, primary_key: true, null: false, default: fragment("gen_random_uuid()")
      add :name, :text, null: false
      add :contact_person, :text
      add :phone, :text
      add :email, :text
      add :address, :text

      add :city_id,
          references(:cities, column: :id, type: :uuid, prefix: prefix(), on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create_if_not_exists table(:invoices, primary_key: false, prefix: prefix()) do
      add :id, :uuid, primary_key: true, null: false, default: fragment("gen_random_uuid()")
      add :invoice_number, :text, null: false
      add :plate_number, :text
      add :invoice_date, :date
      add :amount, :decimal, null: false, default: 0
      add :vat, :decimal, null: false, default: 0
      add :total_amount, :decimal, null: false, default: 0
      add :status, :text, null: false, default: "Pending"
      add :attachment_url, :text
      add :payment_date, :date
      add :notes, :text

      add :vehicle_id,
          references(:vehicles,
            column: :id,
            type: :uuid,
            prefix: prefix(),
            on_delete: :nilify_all
          )

      add :workshop_id,
          references(:workshops,
            column: :id,
            type: :uuid,
            prefix: prefix(),
            on_delete: :nilify_all
          )

      add :breakdown_id,
          references(:issues, column: :id, type: :uuid, prefix: prefix(), on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec, inserted_at: :created_at)
    end

    create_if_not_exists unique_index(:invoices, [:invoice_number], prefix: prefix())

    for {col, type} <- [
          fault_category: "text",
          plate_number: "text",
          is_drivable: "boolean DEFAULT true",
          reported_by_contact: "text",
          authority: "text",
          workshop_entry_date: "date",
          expected_completion_date: "date",
          actual_completion_date: "date",
          maintenance_cost: "decimal",
          replacement_vehicle_required: "boolean DEFAULT false",
          photo_urls: "text[] DEFAULT '{}'"
        ] do
      execute("ALTER TABLE \"#{prefix()}\".issues ADD COLUMN IF NOT EXISTS #{col} #{type}")
    end

    # Breakdown report IDs need an issue sequence; fresh tenants have none.
    for name <- ["issue", "inspection", "work_order"] do
      execute(
        "INSERT INTO \"#{prefix()}\".sequences (id, resource_name, current_count) " <>
          "SELECT gen_random_uuid(), '#{name}', 1 " <>
          "WHERE NOT EXISTS (SELECT 1 FROM \"#{prefix()}\".sequences WHERE resource_name = '#{name}')"
      )
    end

    for {col, ref} <- [
          project_id: "projects",
          city_id: "cities",
          driver_id: "drivers",
          workshop_id: "workshops"
        ] do
      execute(
        "ALTER TABLE \"#{prefix()}\".issues ADD COLUMN IF NOT EXISTS #{col} uuid REFERENCES \"#{prefix()}\".#{ref}(id) ON DELETE SET NULL"
      )
    end
  end

  def down do
    drop_if_exists table(:invoices, prefix: prefix())
    drop_if_exists table(:workshops, prefix: prefix())

    for col <- ~w(fault_category plate_number is_drivable reported_by_contact authority
                  workshop_entry_date expected_completion_date actual_completion_date
                  maintenance_cost replacement_vehicle_required photo_urls
                  project_id city_id driver_id workshop_id) do
      execute("ALTER TABLE \"#{prefix()}\".issues DROP COLUMN IF EXISTS #{col}")
    end
  end
end
