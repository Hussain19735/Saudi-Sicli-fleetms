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
    create table(:cities, primary_key: false, prefix: prefix()) do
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

    create unique_index(:cities, [:name_en],
             prefix: prefix(),
             name: "cities_unique_name_en_index"
           )

    create table(:projects, primary_key: false, prefix: prefix()) do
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

    create unique_index(:projects, [:project_code],
             prefix: prefix(),
             name: "projects_unique_project_code_index"
           )

    create table(:drivers, primary_key: false, prefix: prefix()) do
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

    create unique_index(:drivers, [:employee_number],
             prefix: prefix(),
             name: "drivers_unique_employee_number_index"
           )

    alter table(:vehicles, prefix: prefix()) do
      add :vehicle_number, :text
      add :branch, :text
      add :manufacturer, :text
      add :insurance_expiry_date, :date
      add :registration_expiry_date, :date
      add :inspection_expiry_date, :date
      add :project_id, references(:projects, column: :id, type: :uuid, prefix: prefix())
      add :city_id, references(:cities, column: :id, type: :uuid, prefix: prefix())
      add :driver_id, references(:drivers, column: :id, type: :uuid, prefix: prefix())
    end

    # Seed Saudi cities (idempotent by unique name_en).
    schema = prefix()

    Enum.each(@cities, fn {ar, en} ->
      execute(
        "INSERT INTO \"#{schema}\".cities (id, name_ar, name_en, created_at, updated_at) " <>
          "VALUES (gen_random_uuid(), '#{ar}', '#{en}', now(), now()) " <>
          "ON CONFLICT (name_en) DO NOTHING"
      )
    end)
  end

  def down do
    alter table(:vehicles, prefix: prefix()) do
      remove :driver_id
      remove :city_id
      remove :project_id
      remove :inspection_expiry_date
      remove :registration_expiry_date
      remove :insurance_expiry_date
      remove :manufacturer
      remove :branch
      remove :vehicle_number
    end

    drop table(:drivers, prefix: prefix())
    drop table(:projects, prefix: prefix())
    drop table(:cities, prefix: prefix())
  end
end
