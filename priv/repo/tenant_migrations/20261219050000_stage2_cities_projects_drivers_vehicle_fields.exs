defmodule Fleetms.Repo.TenantMigrations.Stage2CitiesProjectsDriversVehicleFields do
  @moduledoc """
  Stage 2 (Saudi Sicli): cities lookup (seeded), projects, drivers,
  and Saudi vehicle fields (vehicle number, branch, manufacturer,
  insurance/registration/inspection expiry, project/city/driver links).
  """
  use Ecto.Migration

  @cities [
    {"جدة", "Jeddah"},
    {"الرياض", "Riyadh"},
    {"مكة المكرمة", "Makkah"},
    {"المدينة المنورة", "Madinah"},
    {"الدمام", "Dammam"},
    {"الخبر", "Khobar"},
    {"ينبع", "Yanbu"},
    {"حائل", "Hail"},
    {"طريف", "Turaif"},
    {"جازان", "Jizan"},
    {"نجران", "Najran"}
  ]

  def up do
    create_if_not_exists table(:cities, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, primary_key: true
      add :name_ar, :text, null: false
      add :name_en, :text, null: false
      add :code, :text

      add :created_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create_if_not_exists unique_index(:cities, [:name_en],
                           prefix: prefix(),
                           name: "cities_unique_name_en_index"
                         )

    create_if_not_exists table(:projects, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, primary_key: true
      add :project_code, :text, null: false
      add :name, :text, null: false
      add :contact_person, :text
      add :email, :text
      add :mobile, :text
      add :status, :text, null: false, default: "active"
      add :city_id, references(:cities, column: :id, type: :uuid, prefix: prefix())

      add :created_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create_if_not_exists unique_index(:projects, [:project_code],
                           prefix: prefix(),
                           name: "projects_unique_project_code_index"
                         )

    create_if_not_exists table(:drivers, primary_key: false, prefix: prefix()) do
      add :id, :uuid, null: false, primary_key: true
      add :name, :text, null: false
      add :employee_number, :text
      add :mobile, :text
      add :city_id, references(:cities, column: :id, type: :uuid, prefix: prefix())
      add :project_id, references(:projects, column: :id, type: :uuid, prefix: prefix())
      add :vehicle_id, references(:vehicles, column: :id, type: :uuid, prefix: prefix())

      add :created_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
    end

    create_if_not_exists unique_index(:drivers, [:employee_number],
                           prefix: prefix(),
                           name: "drivers_unique_employee_number_index"
                         )

    # Idempotent: a previous partial run (or a pre-existing column such as
    # insurance_expiry_date) must not abort the remaining columns.
    # Raw ADD COLUMN IF NOT EXISTS also skips the FK constraint when the
    # column already exists (Ecto's add_if_not_exists + references does not).
    schema = prefix()

    for {column, definition} <- [
          vehicle_number: "text",
          branch: "text",
          manufacturer: "text",
          insurance_expiry_date: "date",
          registration_expiry_date: "date",
          inspection_expiry_date: "date",
          project_id: ~s|uuid REFERENCES "#{schema}".projects(id)|,
          city_id: ~s|uuid REFERENCES "#{schema}".cities(id)|,
          driver_id: ~s|uuid REFERENCES "#{schema}".drivers(id)|
        ] do
      execute(
        ~s|ALTER TABLE "#{schema}".vehicles ADD COLUMN IF NOT EXISTS #{column} #{definition}|
      )
    end

    # Seed Saudi cities (idempotent by name_en).

    Enum.each(@cities, fn {ar, en} ->
      execute(
        "INSERT INTO \"#{schema}\".cities (id, name_ar, name_en, created_at, updated_at) " <>
          "SELECT gen_random_uuid(), '#{ar}', '#{en}', now(), now() " <>
          "WHERE NOT EXISTS (SELECT 1 FROM \"#{schema}\".cities WHERE name_en = '#{en}')"
      )
    end)
  end

  def down do
    alter table(:vehicles, prefix: prefix()) do
      remove_if_exists :driver_id
      remove_if_exists :city_id
      remove_if_exists :project_id
      remove_if_exists :inspection_expiry_date
      remove_if_exists :registration_expiry_date
      remove_if_exists :insurance_expiry_date
      remove_if_exists :manufacturer
      remove_if_exists :branch
      remove_if_exists :vehicle_number
    end

    drop_if_exists table(:drivers, prefix: prefix())
    drop_if_exists table(:projects, prefix: prefix())
    drop_if_exists table(:cities, prefix: prefix())
  end
end
