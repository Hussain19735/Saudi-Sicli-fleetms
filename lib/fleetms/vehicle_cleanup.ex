defmodule Fleetms.VehicleCleanup do
  @moduledoc """
  Admin-only bulk cleanup for the Saudi Sicli vehicle register.

  Deletes:
    * extra copies of an exact duplicate license plate, keeping the most
      complete record and, on a tie, the earliest created one;
    * placeholder records named "Vehicle" with both plate and manufacturer
      blank.

  Every deletion and the final count summary are written to the audit log.
  """

  alias Fleetms.VehicleManagement.Vehicle

  @completeness_fields [
    :vehicle_number,
    :license_plate,
    :manufacturer,
    :model_code,
    :year,
    :branch,
    :chassis_number,
    :vin,
    :color,
    :project_id,
    :city_id,
    :driver_id,
    :insurance_expiry_date,
    :registration_expiry_date,
    :inspection_expiry_date
  ]

  @doc """
  Pure cleanup plan for a list of vehicle structs/maps.

  Returns `%{duplicate_extras: [...], vehicle_records: [...]}` where each
  entry is `%{vehicle: vehicle, reason: :duplicate_plate | :vehicle_placeholder,
  kept_id: id | nil}`.
  """
  def plan(vehicles) when is_list(vehicles) do
    # A read/load can in principle repeat a row (joins, policy checks).
    # Counting the same id twice would inflate the preview beyond the
    # register size (e.g. 613/871 shown for a 500-row register), so the
    # plan is always built from unique vehicle ids.
    vehicles = Enum.uniq_by(vehicles, & &1.id)

    vehicle_records =
      vehicles
      |> Enum.filter(&vehicle_placeholder?/1)
      |> Enum.map(&%{vehicle: &1, reason: :vehicle_placeholder, kept_id: nil})

    placeholder_ids = MapSet.new(vehicle_records, & &1.vehicle.id)

    duplicate_extras =
      vehicles
      |> Enum.reject(&MapSet.member?(placeholder_ids, &1.id))
      |> Enum.filter(&(normalize_plate(&1.license_plate) != ""))
      |> Enum.group_by(&normalize_plate(&1.license_plate))
      |> Enum.flat_map(fn {_plate, group} ->
        case Enum.sort_by(group, &keep_rank/1) do
          [_only] ->
            []

          [kept | extras] ->
            Enum.map(extras, &%{vehicle: &1, reason: :duplicate_plate, kept_id: kept.id})
        end
      end)

    %{duplicate_extras: duplicate_extras, vehicle_records: vehicle_records}
  end

  @doc """
  Sane preview counts for the confirmation modal.

  Counts are derived from unique vehicle ids and the two candidate sets
  are disjoint, so `duplicates`, `vehicle_records` and `total_to_delete`
  can never exceed `total` (all vehicles scanned, which may be more than
  the 500 rows the register page displays). Includes small samples so
  the admin can eyeball what will be deleted before confirming.
  """
  def preview(vehicles) when is_list(vehicles) do
    vehicles = Enum.uniq_by(vehicles, & &1.id)
    plan = plan(vehicles)
    total = length(vehicles)
    duplicates = length(plan.duplicate_extras)
    vehicle_records = length(plan.vehicle_records)
    total_to_delete = min(duplicates + vehicle_records, total)

    %{
      total: total,
      duplicates: duplicates,
      vehicle_records: vehicle_records,
      total_to_delete: total_to_delete,
      remaining: total - total_to_delete,
      duplicate_samples: samples(plan.duplicate_extras),
      vehicle_samples: samples(plan.vehicle_records)
    }
  end

  defp samples(entries) do
    entries
    |> Enum.take(10)
    |> Enum.map(fn %{vehicle: v} ->
      %{
        id: v.id,
        name: v.name,
        vehicle_number: v.vehicle_number,
        license_plate: v.license_plate,
        manufacturer: v.manufacturer
      }
    end)
  end

  @doc """
  Execute the cleanup for a tenant. Company Admin only (checked here on the
  server, in addition to the Ash destroy policy).

  Returns `{:ok, %{duplicates_deleted: n, vehicle_records_deleted: n,
  total_deleted: n, errors: [message]}}` or `{:error, :forbidden}`.
  """
  def cleanup(tenant, actor) do
    if Fleetms.Accounts.Roles.company_admin?(actor && actor.roles) do
      opts = [tenant: tenant, actor: actor]

      vehicles =
        Vehicle
        |> Ash.read!(opts)
        |> Ash.load!([:photos], opts)

      %{duplicate_extras: duplicates, vehicle_records: placeholders} = plan(vehicles)

      results =
        Enum.map(duplicates ++ placeholders, fn entry ->
          delete_one(entry, tenant, actor)
        end)

      deleted = Enum.filter(results, &match?({:ok, _}, &1))
      errors = for {:error, message} <- results, do: message

      total = vehicles |> Enum.uniq_by(& &1.id) |> length()

      summary = %{
        total_scanned: total,
        duplicates_deleted: Enum.count(deleted, fn {:ok, e} -> e.reason == :duplicate_plate end),
        vehicle_records_deleted:
          Enum.count(deleted, fn {:ok, e} -> e.reason == :vehicle_placeholder end),
        total_deleted: min(length(deleted), total),
        remaining: total - min(length(deleted), total),
        errors: errors
      }

      Fleetms.Notifications.audit(
        tenant,
        actor,
        "vehicle_bulk_cleanup",
        "vehicle",
        nil,
        %{
          duplicate_candidates: length(duplicates),
          vehicle_record_candidates: length(placeholders)
        },
        %{
          duplicates_deleted: summary.duplicates_deleted,
          vehicle_records_deleted: summary.vehicle_records_deleted,
          total_deleted: summary.total_deleted,
          errors: errors
        }
      )

      {:ok, summary}
    else
      {:error, :forbidden}
    end
  end

  defp delete_one(%{vehicle: vehicle, reason: reason, kept_id: kept_id} = entry, tenant, actor) do
    old = %{
      id: vehicle.id,
      name: vehicle.name,
      vehicle_number: vehicle.vehicle_number,
      license_plate: vehicle.license_plate,
      manufacturer: vehicle.manufacturer,
      model_code: vehicle.model_code,
      year: vehicle.year,
      status: to_string(vehicle.status || ""),
      cleanup_reason: to_string(reason),
      kept_vehicle_id: kept_id
    }

    case Ash.destroy(vehicle, tenant: tenant, actor: actor) do
      :ok ->
        Fleetms.Notifications.audit(
          tenant,
          actor,
          "vehicle_deleted",
          "vehicle",
          vehicle.id,
          old,
          nil,
          vehicle_id: vehicle.id
        )

        {:ok, entry}

      {:error, error} ->
        {:error, "#{vehicle.license_plate || vehicle.name}: #{inspect(error)}"}
    end
  rescue
    e -> {:error, "#{vehicle.license_plate || vehicle.name}: #{Exception.message(e)}"}
  end

  # Most complete first; earliest created wins ties; id keeps it deterministic.
  defp keep_rank(vehicle) do
    {-completeness(vehicle), created_sort_key(vehicle.created_at), to_string(vehicle.id)}
  end

  defp created_sort_key(%DateTime{} = dt), do: DateTime.to_unix(dt, :microsecond)

  defp created_sort_key(%NaiveDateTime{} = ndt),
    do: NaiveDateTime.to_gregorian_seconds(ndt) |> elem(0)

  defp created_sort_key(_), do: 0

  def completeness(vehicle) do
    fields =
      Enum.count(@completeness_fields, fn field ->
        present?(Map.get(vehicle, field))
      end)

    name_bonus =
      if present?(vehicle.name) and
           String.downcase(String.trim(to_string(vehicle.name))) != "vehicle",
         do: 1,
         else: 0

    mileage_bonus =
      case vehicle.mileage do
        %Decimal{} = d -> if Decimal.compare(d, 0) == :gt, do: 1, else: 0
        n when is_number(n) and n > 0 -> 1
        _ -> 0
      end

    fields + name_bonus + mileage_bonus
  end

  def vehicle_placeholder?(vehicle) do
    String.downcase(String.trim(to_string(vehicle.name || ""))) == "vehicle" and
      not present?(vehicle.license_plate) and
      not present?(vehicle.manufacturer)
  end

  # Exact plate identity, ignoring only surrounding/repeated whitespace and
  # Latin letter case. Arabic/Latin transliterations are NOT merged.
  def normalize_plate(nil), do: ""

  def normalize_plate(plate) do
    plate
    |> to_string()
    |> String.trim()
    |> String.replace(~r/\s+/u, " ")
    |> String.downcase()
  end

  defp present?(nil), do: false
  defp present?(""), do: false
  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_value), do: true
end
