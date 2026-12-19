defmodule Fleetms.VehicleCleanupTest do
  use ExUnit.Case, async: true

  alias Fleetms.VehicleCleanup

  defp vehicle(attrs) do
    Map.merge(
      %{
        id: Ecto.UUID.generate(),
        name: "Vehicle",
        vehicle_number: nil,
        license_plate: nil,
        manufacturer: nil,
        model_code: nil,
        year: nil,
        mileage: Decimal.new(0),
        branch: nil,
        chassis_number: nil,
        vin: nil,
        color: nil,
        project_id: nil,
        city_id: nil,
        driver_id: nil,
        insurance_expiry_date: nil,
        registration_expiry_date: nil,
        inspection_expiry_date: nil,
        status: :Active,
        created_at: ~U[2026-12-19 10:00:00Z]
      },
      attrs
    )
  end

  test "keeps most complete duplicate, earliest on tie, deletes extras" do
    sparse_early =
      vehicle(%{license_plate: "ب ع ه 6395", created_at: ~U[2026-12-19 08:00:00Z]})

    complete_late =
      vehicle(%{
        license_plate: "ب ع ه 6395",
        manufacturer: "Mitsubishi",
        model_code: "L200",
        year: 2024,
        created_at: ~U[2026-12-19 09:00:00Z]
      })

    complete_later =
      vehicle(%{
        license_plate: " ب ع ه  6395 ",
        manufacturer: "Mitsubishi",
        model_code: "L200",
        year: 2024,
        created_at: ~U[2026-12-19 11:00:00Z]
      })

    plan = VehicleCleanup.plan([sparse_early, complete_late, complete_later])

    assert Enum.map(plan.duplicate_extras, & &1.vehicle.id) |> Enum.sort() ==
             Enum.sort([sparse_early.id, complete_later.id])

    assert Enum.all?(plan.duplicate_extras, &(&1.kept_id == complete_late.id))
    assert plan.vehicle_records == []
  end

  test "deletes Vehicle placeholders only when plate and manufacturer are blank" do
    placeholder = vehicle(%{})
    named_with_plate = vehicle(%{license_plate: "ABC 123"})
    named_with_make = vehicle(%{manufacturer: "Kia"})
    real = vehicle(%{name: "42", license_plate: "XYZ 9", manufacturer: "Kia"})

    plan = VehicleCleanup.plan([placeholder, named_with_plate, named_with_make, real])

    assert Enum.map(plan.vehicle_records, & &1.vehicle.id) == [placeholder.id]
    assert plan.duplicate_extras == []
  end

  test "blank plates are not treated as duplicates of each other" do
    a = vehicle(%{name: "A", manufacturer: "Kia"})
    b = vehicle(%{name: "B", manufacturer: "Kia"})

    assert VehicleCleanup.plan([a, b]) == %{duplicate_extras: [], vehicle_records: []}
  end

  test "cleanup is company-admin only without touching the database" do
    assert {:error, :forbidden} = VehicleCleanup.cleanup("tenant", %{roles: [:employee]})
    assert {:error, :forbidden} = VehicleCleanup.cleanup("tenant", %{roles: [:maintenance_team]})
    assert {:error, :forbidden} = VehicleCleanup.cleanup("tenant", nil)
  end
end
