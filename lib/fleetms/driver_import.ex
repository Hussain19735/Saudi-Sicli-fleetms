defmodule Fleetms.DriverImport do
  @moduledoc """
  Bulk driver import from CSV or Excel (.xlsx), reusing the vehicle
  importer's safe XLSX/CSV parser (blank cells never shift columns).
  Rows import one by one: a bad row is reported and does not stop the rest.
  City, project and assigned vehicle are linked by name/code/plate when
  they match existing records; unmatched values import without the link
  and are reported as warnings.
  """

  alias Fleetms.FleetOps.Driver

  @template_headers ~w(name employee_number mobile city project vehicle)

  def template_csv do
    Fleetms.Reports.to_csv(@template_headers, [
      ["Ahmed Driver", "1001", "0500000000", "جدة", "001", "V-001"]
    ])
  end

  def parse(filename, content),
    do: Fleetms.VehicleImport.parse(filename, content, &normalize_header/1)

  def normalize_header(h) do
    h = h |> to_string() |> String.trim() |> String.downcase()

    cond do
      h in ["name", "driver", "driver_name", "driver name", "اسم السائق", "السائق", "الاسم"] ->
        :name

      h in [
        "employee_number",
        "employee number",
        "emp_id",
        "emp id",
        "employee_id",
        "الرقم الوظيفي",
        "رقم الموظف"
      ] ->
        :employee_number

      h in ["mobile", "phone", "mobile_number", "driver mobile", "رقم الجوال", "الجوال", "الهاتف"] ->
        :mobile

      h in ["city", "المدينة"] ->
        :city

      h in [
        "project",
        "project_id",
        "project_code",
        "project_number",
        "project number",
        "project_name",
        "المشروع",
        "رقم المشروع",
        "اسم المشروع"
      ] ->
        :project

      h in [
        "vehicle",
        "vehicle_id",
        "vehicle_number",
        "vehicle number",
        "plate",
        "license_plate",
        "plate number",
        "المركبة",
        "رقم المركبة",
        "رقم اللوحة",
        "اللوحة"
      ] ->
        :vehicle

      true ->
        :ignore
    end
  end

  @doc """
  Import parsed rows. lookups: %{cities: [...], projects: [...], vehicles: [...]}.
  Returns %{created: n, errors: [%{line: n, message: msg}]}; unmatched
  city/project/vehicle values appear as warnings in errors with the row
  still created.
  """
  def import_rows(rows, tenant, actor, lookups) do
    Enum.reduce(rows, %{created: 0, errors: []}, fn row, acc ->
      {params, warnings} = params(row, lookups)

      result =
        Driver
        |> Ash.Changeset.for_create(:create, params, tenant: tenant, actor: actor)
        |> Ash.create()

      case result do
        {:ok, _} ->
          %{
            acc
            | created: acc.created + 1,
              errors:
                acc.errors ++
                  Enum.map(warnings, &%{line: row[:__line__], message: &1})
          }

        {:error, e} ->
          %{
            acc
            | errors:
                acc.errors ++
                  [%{line: row[:__line__], message: FleetmsWeb.FriendlyErrors.message(e, params)}]
          }
      end
    end)
  end

  defp params(row, lookups) do
    city = find_by(lookups.cities, row[:city], [:name_ar, :name_en, :code])
    project = find_by(lookups.projects, row[:project], [:project_code, :name])

    vehicle =
      find_by(lookups.vehicles, row[:vehicle], [:vehicle_number, :license_plate, :name])

    warnings =
      []
      |> warn_unmatched(row[:city], city, "City")
      |> warn_unmatched(row[:project], project, "Project")
      |> warn_unmatched(row[:vehicle], vehicle, "Vehicle")

    params =
      %{
        "name" => blank_nil(row[:name]),
        "employee_number" => blank_nil(row[:employee_number]),
        "mobile" => blank_nil(row[:mobile]),
        "city_id" => city && city.id,
        "project_id" => project && project.id,
        "vehicle_id" => vehicle && vehicle.id
      }
      |> Map.reject(fn {_k, v} -> is_nil(v) end)

    {params, warnings}
  end

  defp warn_unmatched(warnings, value, nil, label) do
    if blank_nil(value),
      do: warnings ++ ["#{label} not found: #{value} (imported without link)"],
      else: warnings
  end

  defp warn_unmatched(warnings, _value, _found, _label), do: warnings

  defp find_by(_list, nil, _fields), do: nil
  defp find_by(_list, "", _fields), do: nil

  defp find_by(list, value, fields) do
    wanted = value |> to_string() |> String.trim() |> String.downcase()

    Enum.find(list || [], fn item ->
      Enum.any?(fields, fn f ->
        case Map.get(item, f) do
          nil -> false
          v -> v |> to_string() |> String.trim() |> String.downcase() == wanted
        end
      end)
    end)
  end

  defp blank_nil(v) when v in [nil, ""], do: nil
  defp blank_nil(v), do: v |> to_string() |> String.trim() |> blank_to_nil()
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(v), do: v
end
