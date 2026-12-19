defmodule Fleetms.VehicleImport do
  @moduledoc """
  Bulk vehicle import from CSV or Excel (.xlsx). XLSX is parsed safely
  from its zip/XML parts (shared strings + first sheet) without external
  services. Rows are imported one by one: a bad row is reported and does
  not stop the rest.
  """

  alias Fleetms.VehicleManagement.Vehicle

  @template_headers ~w(vehicle_number license_plate manufacturer model year mileage branch
                       city project project_name project_number project_manager_name project_manager_mobile driver insurance_expiry registration_expiry
                       inspection_expiry status owner_source notes)

  def template_csv do
    Fleetms.Reports.to_csv(@template_headers, [
      [
        "V-001",
        "ABC 1234",
        "Toyota",
        "Hilux",
        "2022",
        "85000",
        "Jeddah Branch",
        "جدة",
        "001",
        "Fire Station Project",
        "001",
        "Project Manager",
        "0500000000",
        "",
        "2027-01-31",
        "2027-02-28",
        "2027-03-31",
        "Active",
        "شركة المفتاح - سيارة مستأجرة",
        "سيارة مستأجرة من شركة المفتاح"
      ]
    ])
  end

  @doc "Parse file content into list of row maps (header => value). {:ok, rows} | {:error, msg}"
  def parse(filename, content, header_fun \\ &normalize_header/1) do
    cond do
      String.ends_with?(String.downcase(filename), ".xlsx") -> parse_xlsx(content, header_fun)
      true -> parse_csv(content, header_fun)
    end
  end

  def parse_csv(content, header_fun \\ &normalize_header/1) do
    content = String.trim_leading(content, "\uFEFF")

    rows =
      content
      |> NimbleCSV.RFC4180.parse_string(skip_headers: false)
      |> Enum.reject(&(&1 == [] or &1 == [""]))

    rows_to_maps(rows, header_fun)
  rescue
    _ -> {:error, "Could not read the CSV file"}
  end

  def parse_xlsx(content, header_fun \\ &normalize_header/1) do
    with {:ok, files} <- :zip.unzip(content, [:memory]),
         files = Map.new(files, fn {name, data} -> {to_string(name), data} end),
         sheet when is_binary(sheet) <- first_sheet(files) do
      shared = shared_strings(files["xl/sharedStrings.xml"])
      rows = sheet_rows(sheet, shared)
      rows_to_maps(rows, header_fun)
    else
      _ -> {:error, "Could not read the Excel file"}
    end
  rescue
    _ -> {:error, "Could not read the Excel file"}
  end

  defp first_sheet(files) do
    files
    |> Map.keys()
    |> Enum.filter(&Regex.match?(~r{^xl/worksheets/sheet\d+\.xml$}, &1))
    |> Enum.sort()
    |> List.first()
    |> case do
      nil -> nil
      name -> files[name]
    end
  end

  defp shared_strings(nil), do: []

  defp shared_strings(xml) do
    ~r/<si>(.*?)<\/si>/s
    |> Regex.scan(xml)
    |> Enum.map(fn [_, inner] ->
      ~r/<t[^>]*>(.*?)<\/t>/s
      |> Regex.scan(inner)
      |> Enum.map_join("", fn [_, t] -> xml_unescape(t) end)
    end)
  end

  defp sheet_rows(xml, shared) do
    ~r/<row[^>]*>(.*?)<\/row>/s
    |> Regex.scan(xml)
    |> Enum.map(fn [_, row] ->
      cells =
        # Self-closing blank cells (<c r="G2" t="inlineStr" />) must match
        # first: the paired pattern would otherwise swallow them plus the
        # next real cell, shifting its value into the blank's column.
        ~r/<c\s+([^>]*?)\/>|<c\s+([^>]*)>(.*?)<\/c>/s
        |> Regex.scan(row)
        |> Enum.with_index()
        |> Enum.map(fn
          {[_, attrs], idx} when attrs != "" -> {column_index(attrs, idx), ""}
          {[_, "", attrs, inner], idx} -> {column_index(attrs, idx), cell_value(attrs, inner, shared)}
        end)

      # Excel omits blank cells from the XML. Honour each cell's reference
      # (r="J2") and pad gaps, otherwise every value after a blank shifts
      # into the wrong column (this dropped owner_source/notes for 76 of
      # the 102 Key Company cars, whose driver/city/project were blank).
      width = cells |> Enum.map(&elem(&1, 0)) |> Enum.max(fn -> -1 end)
      by_index = Map.new(cells)
      Enum.map(0..width//1, &Map.get(by_index, &1, ""))
    end)
    |> Enum.reject(&Enum.all?(&1, fn v -> v == "" end))
  end

  defp column_index(attrs, fallback) do
    case Regex.run(~r/\br="([A-Z]+)\d+"/, attrs || "") do
      [_, letters] ->
        letters
        |> String.to_charlist()
        |> Enum.reduce(0, fn c, acc -> acc * 26 + (c - ?A + 1) end)
        |> Kernel.-(1)

      _ ->
        fallback
    end
  end

  defp cell_value(attrs, inner, shared) do
    cond do
      String.contains?(attrs, ~s(t="s")) ->
        case Regex.run(~r/<v>(\d+)<\/v>/, inner) do
          [_, idx] -> Enum.at(shared, String.to_integer(idx), "")
          _ -> ""
        end

      String.contains?(attrs, ~s(t="inlineStr")) ->
        case Regex.run(~r/<t[^>]*>(.*?)<\/t>/s, inner) do
          [_, t] -> xml_unescape(t)
          _ -> ""
        end

      true ->
        case Regex.run(~r/<v>(.*?)<\/v>/s, inner) do
          [_, v] -> xml_unescape(v)
          _ -> ""
        end
    end
  end

  defp xml_unescape(s) do
    s =
      Regex.replace(~r/&#x([0-9a-fA-F]+);|&#(\d+);/, s, fn
        _, hex, "" -> <<String.to_integer(hex, 16)::utf8>>
        _, "", dec -> <<String.to_integer(dec)::utf8>>
      end)

    s
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&apos;", "'")
    |> String.replace("&amp;", "&")
  end

  defp rows_to_maps([], _header_fun), do: {:error, "The file is empty"}
  defp rows_to_maps([_header], _header_fun), do: {:error, "The file has no data rows"}

  defp rows_to_maps([header | rows], header_fun) do
    headers = Enum.map(header, header_fun)

    maps =
      rows
      |> Enum.take(2000)
      |> Enum.with_index(2)
      |> Enum.map(fn {row, line} ->
        data =
          headers
          |> Enum.zip(row ++ List.duplicate("", length(headers)))
          |> Map.new()
          |> Map.delete(:ignore)

        Map.put(data, :__line__, line)
      end)

    {:ok, maps}
  end

  def normalize_header(h) do
    h = h |> to_string() |> String.trim() |> String.downcase()

    cond do
      h in ["vehicle_number", "vehicle number", "رقم المركبة"] ->
        :vehicle_number

      h in ["plate", "license_plate", "plate number", "رقم اللوحة", "اللوحة"] ->
        :license_plate

      h in ["manufacturer", "make", "المصنع", "الشركة المصنعة"] ->
        :manufacturer

      h in ["model", "model_code", "الموديل"] ->
        :model_code

      h in ["year", "model year", "سنة الصنع"] ->
        :year

      h in ["odometer", "mileage", "km", "العداد"] ->
        :mileage

      h in ["branch", "الفرع"] ->
        :branch

      h in ["city", "المدينة"] ->
        :city

      h in ["project_name", "اسم المشروع"] ->
        :project_name

      h in ["project_number", "project number", "رقم المشروع"] ->
        :project_number

      h in ["project_manager_name", "project manager", "اسم مدير المشروع", "مدير المشروع"] ->
        :project_manager_name

      h in [
        "project_manager_mobile",
        "project manager mobile",
        "manager mobile",
        "جوال مدير المشروع",
        "رقم جوال مدير المشروع"
      ] ->
        :project_manager_mobile

      h in ["project", "project_id", "project_code", "المشروع"] ->
        :project

      h in ["driver", "السائق"] ->
        :driver

      h in ["insurance_expiry", "insurance expiry", "انتهاء التأمين"] ->
        :insurance_expiry_date

      h in ["registration_expiry", "istimara", "انتهاء الاستمارة"] ->
        :registration_expiry_date

      h in ["inspection_expiry", "fahas", "انتهاء الفحص"] ->
        :inspection_expiry_date

      h in ["status", "الحالة"] ->
        :status

      h in ["name", "vehicle_name", "vehicle name", "اسم المركبة", "اسم سيارة الإطفاء", "الاسم"] ->
        :name

      h in ["vehicle_type", "type", "نوع المركبة"] ->
        :vehicle_type

      h in [
        "owner",
        "owner_source",
        "source",
        "rental_company",
        "المالك",
        "المصدر",
        "شركة التأجير",
        "الشركة المالكة"
      ] ->
        :owner_source

      h in ["notes", "note", "remarks", "remark", "ملاحظات", "ملاحظة"] ->
        :notes

      true ->
        :ignore
    end
  end

  @doc """
  Import parsed rows. lookups: %{cities: [...], projects: [...], drivers: [...]}.
  Returns %{created: n, errors: [%{line: n, message: msg}]}.
  """
  def import_rows(rows, tenant, actor, lookups) do
    Enum.reduce(rows, %{created: 0, errors: []}, fn row, acc ->
      params = params(row, lookups)

      result =
        Vehicle
        |> Ash.Changeset.for_create(:create, params, tenant: tenant, actor: actor)
        |> Ash.create()

      case result do
        {:ok, _} ->
          %{acc | created: acc.created + 1}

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
    city = find_by(lookups.cities, row[:city], [:name_ar, :name_en])

    project =
      find_by(lookups.projects, row[:project] || row[:project_number] || row[:project_name], [
        :project_code,
        :name
      ])

    driver = find_by(lookups.drivers, row[:driver], [:name, :employee_number])

    %{
      "name" =>
        blank_nil(row[:name]) || blank_nil(row[:vehicle_number]) || blank_nil(row[:license_plate]) ||
          "Vehicle",
      "vehicle_number" => blank_nil(row[:vehicle_number]),
      "license_plate" => blank_nil(row[:license_plate]),
      "manufacturer" => blank_nil(row[:manufacturer]),
      "model_code" => blank_nil(row[:model_code]),
      "year" => parse_int(row[:year]),
      "mileage" => parse_decimal(row[:mileage]),
      "branch" => blank_nil(row[:branch]),
      "status" => parse_status(row[:status]),
      "insurance_expiry_date" => parse_date(row[:insurance_expiry_date]),
      "registration_expiry_date" => parse_date(row[:registration_expiry_date]),
      "inspection_expiry_date" => parse_date(row[:inspection_expiry_date]),
      "project_name" => blank_nil(row[:project_name]) || (project && project.name),
      "project_number" =>
        blank_nil(row[:project_number]) || blank_nil(row[:project]) ||
          (project && project.project_code),
      "project_manager_name" =>
        blank_nil(row[:project_manager_name]) || (project && project.contact_person),
      "project_manager_mobile" =>
        blank_nil(row[:project_manager_mobile]) || (project && project.mobile),
      "city_id" => city && city.id,
      "project_id" => project && project.id,
      "driver_id" => driver && driver.id,
      "owner_source" => blank_nil(row[:owner_source]),
      "notes" => blank_nil(row[:notes]),
      "type" => blank_nil(row[:type]) || "Pickup Truck"
    }
    |> Map.reject(fn {_k, v} -> is_nil(v) end)
  end

  defp find_by(_list, nil, _fields), do: nil
  defp find_by(_list, "", _fields), do: nil

  defp find_by(list, value, fields) do
    Enum.find(list || [], fn item ->
      Enum.any?(fields, &(to_string(Map.get(item, &1)) == to_string(value)))
    end)
  end

  defp blank_nil(v) when v in [nil, ""], do: nil
  defp blank_nil(v), do: to_string(v) |> String.trim()

  defp parse_int(nil), do: nil

  defp parse_int(v) do
    case Float.parse(to_string(v)) do
      {n, _} -> trunc(n)
      _ -> nil
    end
  end

  defp parse_decimal(nil), do: nil

  defp parse_decimal(v),
    do:
      case(Decimal.parse(to_string(v)),
        do: (
          {d, _} -> d
          _ -> nil
        )
      )

  # Accept ISO dates and Excel serial dates.
  defp parse_date(nil), do: nil
  defp parse_date(""), do: nil

  defp parse_date(v) do
    v = to_string(v) |> String.trim()

    cond do
      match?({:ok, _}, Date.from_iso8601(v)) ->
        v

      match?({_, ""}, Float.parse(v)) ->
        {serial, _} = Float.parse(v)
        Date.add(~D[1899-12-30], trunc(serial)) |> Date.to_iso8601()

      true ->
        nil
    end
  end

  defp parse_status(nil), do: "Active"
  defp parse_status(""), do: "Active"

  defp parse_status(v) do
    case String.downcase(to_string(v)) do
      s when s in ["active", "نشطة", "نشط"] -> "Active"
      s when s in ["maintenance", "under maintenance", "صيانة", "تحت الصيانة"] -> "Maintenance"
      s when s in ["out-of-service", "out of service", "خارج الخدمة"] -> "Out-of-Service"
      s when s in ["sold", "مباعة"] -> "Sold"
      s when s in ["transferred", "محولة", "منقولة"] -> "Transferred"
      _ -> "Active"
    end
  end
end
