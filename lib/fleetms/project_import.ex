defmodule Fleetms.ProjectImport do
  @moduledoc """
  Bulk project import from CSV or Excel (.xlsx), reusing the vehicle
  importer's safe XLSX/CSV parser (blank cells never shift columns).
  Rows import one by one: a bad row is reported and does not stop the rest.
  City is linked by Arabic/English name or code when it matches an
  existing city; unmatched values import without the link and are
  reported as warnings.
  """

  alias Fleetms.FleetOps.Project

  @template_headers ~w(project_code name city contact_person email mobile status)

  def template_csv do
    Fleetms.Reports.to_csv(@template_headers, [
      [
        "001",
        "مشروع الكهرباء",
        "جدة",
        "Ahmed Contact",
        "ahmed@example.com",
        "0500000000",
        "active"
      ]
    ])
  end

  def parse(filename, content),
    do: Fleetms.VehicleImport.parse(filename, content, &normalize_header/1)

  def normalize_header(h) do
    h = h |> to_string() |> String.trim() |> String.downcase()

    cond do
      h in [
        "project_code",
        "project code",
        "project_id",
        "project id",
        "project_number",
        "project number",
        "code",
        "رقم المشروع",
        "كود المشروع",
        "المشروع"
      ] ->
        :project_code

      h in ["name", "project_name", "project name", "اسم المشروع"] ->
        :name

      h in ["city", "المدينة"] ->
        :city

      h in [
        "contact_person",
        "contact person",
        "contact",
        "project_manager",
        "project manager",
        "manager",
        "الشخص المسؤول",
        "مسؤول المشروع",
        "مدير المشروع",
        "جهة الاتصال"
      ] ->
        :contact_person

      h in ["email", "e-mail", "البريد الإلكتروني", "البريد الالكتروني", "الإيميل", "الايميل"] ->
        :email

      h in [
        "mobile",
        "phone",
        "mobile_number",
        "contact mobile",
        "رقم الجوال",
        "الجوال",
        "الهاتف",
        "جوال المسؤول"
      ] ->
        :mobile

      h in ["status", "الحالة"] ->
        :status

      true ->
        :ignore
    end
  end

  @doc """
  Import parsed rows. lookups: %{cities: [...]}.
  Returns %{created: n, errors: [%{line: n, message: msg}]}; unmatched
  city values and unknown statuses appear as warnings in errors with the
  row still created.
  """
  def import_rows(rows, tenant, actor, lookups) do
    Enum.reduce(rows, %{created: 0, errors: []}, fn row, acc ->
      {params, warnings} = params(row, lookups)

      result =
        Project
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
    {status, status_warning} = normalize_status(row[:status])

    warnings =
      []
      |> warn_unmatched(row[:city], city, "City")
      |> add_warning(status_warning)

    params =
      %{
        "project_code" => blank_nil(row[:project_code]),
        "name" => blank_nil(row[:name]),
        "city_id" => city && city.id,
        "contact_person" => blank_nil(row[:contact_person]),
        "email" => blank_nil(row[:email]),
        "mobile" => blank_nil(row[:mobile]),
        "status" => status
      }
      |> Map.reject(fn {_k, v} -> is_nil(v) end)

    {params, warnings}
  end

  # Accept English and Arabic status spellings; unknown values fall back
  # to :active with a warning instead of failing the whole row.
  defp normalize_status(value) do
    case value |> blank_nil() |> downcase_nil() do
      nil ->
        {nil, nil}

      s when s in ["active", "نشط", "فعال", "قائم", "جارٍ", "جاري"] ->
        {:active, nil}

      s when s in ["on_hold", "on hold", "hold", "متوقف", "معلق", "موقوف مؤقتًا", "موقوف مؤقتا"] ->
        {:on_hold, nil}

      s when s in ["completed", "complete", "done", "مكتمل", "منتهي", "منجز"] ->
        {:completed, nil}

      s when s in ["cancelled", "canceled", "cancel", "ملغي", "ملغى"] ->
        {:cancelled, nil}

      other ->
        {:active, "Unknown status: #{other} (imported as active)"}
    end
  end

  defp downcase_nil(nil), do: nil
  defp downcase_nil(v), do: String.downcase(v)

  defp add_warning(warnings, nil), do: warnings
  defp add_warning(warnings, warning), do: warnings ++ [warning]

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
