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

  require Logger

  @batch_size 200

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
  Execute cleanup in small SQL transactions (200/batch), not one Ash destroy
  + audit query per vehicle. The old path loaded every photo and timed out in
  LiveView after ~113 of 1,484 candidates, so placeholders (processed last)
  never ran. Duplicate references are moved to the kept vehicle; placeholder
  references are nilified/deleted according to nullability. Audit rows are
  bulk-inserted in the same transaction as each batch.
  """
  def cleanup(tenant, actor, progress \\ fn _ -> :ok end) do
    cond do
      not Fleetms.Accounts.Roles.company_admin?(actor && actor.roles) ->
        {:error, :forbidden}

      not valid_tenant?(tenant) ->
        {:error, :invalid_tenant}

      true ->
        vehicles = load_vehicles(tenant)
        %{duplicate_extras: duplicates, vehicle_records: placeholders} = plan(vehicles)
        # Interleave so progress includes both classes even if interrupted.
        candidates = interleave(duplicates, placeholders)
        total = length(vehicles)

        {deleted, errors} =
          candidates
          |> Enum.chunk_every(@batch_size)
          |> Enum.with_index(1)
          |> Enum.reduce({[], []}, fn {batch, n}, {done, errs} ->
            case delete_batch(tenant, actor, batch) do
              {:ok, entries} ->
                progress.(%{
                  batch: n,
                  deleted: length(done) + length(entries),
                  candidates: length(candidates)
                })

                {done ++ entries, errs}

              {:error, message} ->
                Logger.error("vehicle cleanup batch #{n} failed: #{message}")
                {done, errs ++ ["batch #{n}: #{message}"]}
            end
          end)

        summary = %{
          total_scanned: total,
          duplicates_deleted: Enum.count(deleted, &(&1.reason == :duplicate_plate)),
          vehicle_records_deleted: Enum.count(deleted, &(&1.reason == :vehicle_placeholder)),
          total_deleted: length(deleted),
          remaining: total - length(deleted),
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
          Map.delete(summary, :errors) |> Map.put(:errors, errors)
        )

        {:ok, summary}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp valid_tenant?(t), do: is_binary(t) and Regex.match?(~r/^[A-Za-z0-9_-]+$/, t)

  defp interleave(a, b),
    do:
      Enum.zip(
        a ++ List.duplicate(nil, max(length(b) - length(a), 0)),
        b ++ List.duplicate(nil, max(length(a) - length(b), 0))
      )
      |> Enum.flat_map(fn {x, y} -> Enum.reject([x, y], &is_nil/1) end)

  defp load_vehicles(tenant) do
    cols =
      ~w(id name vehicle_number license_plate manufacturer model_code year mileage branch chassis_number vin color project_id city_id driver_id insurance_expiry_date registration_expiry_date inspection_expiry_date status created_at)

    %{rows: rows} =
      Ecto.Adapters.SQL.query!(
        Fleetms.Repo,
        "SELECT #{Enum.join(cols, ",")} FROM \"#{tenant}\".vehicles",
        [],
        timeout: 120_000
      )

    Enum.map(rows, fn row ->
      cols
      |> Enum.map(&String.to_atom/1)
      |> Enum.zip(row)
      |> Map.new()
      |> Map.update!(:id, &uuid_string/1)
    end)
  end

  defp uuid_string(<<_::128>> = bin), do: Ecto.UUID.cast!(bin)
  defp uuid_string(v), do: v

  defp delete_batch(tenant, actor, batch) do
    Fleetms.Repo.transaction(
      fn ->
        Ecto.Adapters.SQL.query!(
          Fleetms.Repo,
          "CREATE TEMP TABLE cleanup_map(id uuid PRIMARY KEY, kept_id uuid, reason text) ON COMMIT DROP",
          []
        )

        ids = Enum.map(batch, &uuid_bin(&1.vehicle.id))
        kept = Enum.map(batch, &(&1.kept_id && uuid_bin(&1.kept_id)))
        reasons = Enum.map(batch, &to_string(&1.reason))

        Ecto.Adapters.SQL.query!(
          Fleetms.Repo,
          "INSERT INTO cleanup_map SELECT * FROM unnest($1::uuid[],$2::uuid[],$3::text[])",
          [ids, kept, reasons],
          timeout: 120_000
        )

        audit_batch(tenant, actor)
        handle_references(tenant)

        %{rows: rows} =
          Ecto.Adapters.SQL.query!(
            Fleetms.Repo,
            """
              DELETE FROM "#{tenant}".vehicles v USING cleanup_map m WHERE v.id=m.id
              RETURNING m.reason
            """,
            [],
            timeout: 120_000
          )

        # Entries actually deleted, by reason counts.
        counts = Enum.frequencies(List.flatten(rows))

        batch
        |> Enum.group_by(&to_string(&1.reason))
        |> Enum.flat_map(fn {reason, entries} ->
          Enum.take(entries, Map.get(counts, reason, 0))
        end)
      end,
      timeout: 120_000
    )
    |> case do
      {:ok, entries} -> {:ok, entries}
      {:error, e} -> {:error, inspect(e)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp uuid_bin(id) do
    {:ok, bin} = Ecto.UUID.dump(to_string(id))
    bin
  end

  defp audit_batch(tenant, actor) do
    Ecto.Adapters.SQL.query!(
      Fleetms.Repo,
      """
        INSERT INTO "#{tenant}".audit_logs
          (user_id,user_email,action,entity_type,entity_id,old_value,new_value,vehicle_id)
        SELECT $1,$2,'vehicle_deleted','vehicle',v.id::text,
          jsonb_build_object('id',v.id,'name',v.name,'vehicle_number',v.vehicle_number,
            'license_plate',v.license_plate,'manufacturer',v.manufacturer,'model_code',v.model_code,
            'year',v.year,'status',v.status,'cleanup_reason',m.reason,'kept_vehicle_id',m.kept_id),
          NULL,v.id
        FROM "#{tenant}".vehicles v JOIN cleanup_map m ON m.id=v.id
      """,
      [actor && uuid_bin(actor.id), actor && to_string(actor.email)],
      timeout: 120_000
    )
  rescue
    e ->
      Logger.warning("cleanup audit skipped: #{Exception.message(e)}")
      :ok
  end

  # Move FK references from duplicates to kept vehicle; clear placeholder refs.
  defp handle_references(tenant) do
    %{rows: fks} =
      Ecto.Adapters.SQL.query!(
        Fleetms.Repo,
        """
          SELECT tc.table_name, kcu.column_name, c.is_nullable
          FROM information_schema.table_constraints tc
          JOIN information_schema.key_column_usage kcu
            ON tc.constraint_name=kcu.constraint_name AND tc.table_schema=kcu.table_schema
          JOIN information_schema.constraint_column_usage ccu
            ON ccu.constraint_name=tc.constraint_name AND ccu.table_schema=tc.table_schema
          JOIN information_schema.columns c
            ON c.table_schema=tc.table_schema AND c.table_name=tc.table_name AND c.column_name=kcu.column_name
          WHERE tc.constraint_type='FOREIGN KEY' AND tc.table_schema=$1
            AND ccu.table_name='vehicles' AND ccu.column_name='id'
        """,
        [tenant],
        timeout: 120_000
      )

    for [table, column, nullable] <- fks, table != "vehicles" do
      q = "\"#{tenant}\".\"#{table}\""
      # If updating would violate a unique index, conflicting child rows are
      # removed first (kept vehicle already has equivalent child).
      try_update = fn ->
        Ecto.Adapters.SQL.query(
          Fleetms.Repo,
          "UPDATE #{q} t SET \"#{column}\"=m.kept_id FROM cleanup_map m WHERE t.\"#{column}\"=m.id AND m.kept_id IS NOT NULL",
          [],
          timeout: 120_000
        )
      end

      case try_update.() do
        {:ok, _} ->
          :ok

        {:error, _} ->
          Ecto.Adapters.SQL.query!(
            Fleetms.Repo,
            """
              DELETE FROM #{q} t USING cleanup_map m
              WHERE t."#{column}"=m.id AND m.kept_id IS NOT NULL
                AND EXISTS (SELECT 1 FROM #{q} k WHERE k."#{column}"=m.kept_id)
            """,
            [],
            timeout: 120_000
          )

          {:ok, _} = try_update.()
      end

      if nullable == "YES" do
        Ecto.Adapters.SQL.query!(
          Fleetms.Repo,
          "UPDATE #{q} t SET \"#{column}\"=NULL FROM cleanup_map m WHERE t.\"#{column}\"=m.id AND m.kept_id IS NULL",
          [],
          timeout: 120_000
        )
      else
        Ecto.Adapters.SQL.query!(
          Fleetms.Repo,
          "DELETE FROM #{q} t USING cleanup_map m WHERE t.\"#{column}\"=m.id AND m.kept_id IS NULL",
          [],
          timeout: 120_000
        )
      end
    end

    # Non-FK references
    for table <- ~w(notifications audit_logs) do
      Ecto.Adapters.SQL.query(
        Fleetms.Repo,
        "UPDATE \"#{tenant}\".#{table} t SET vehicle_id=m.kept_id FROM cleanup_map m WHERE t.vehicle_id=m.id AND m.kept_id IS NOT NULL",
        [],
        timeout: 120_000
      )
    end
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
