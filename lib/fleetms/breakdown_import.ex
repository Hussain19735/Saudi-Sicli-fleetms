defmodule Fleetms.BreakdownImport do
  @moduledoc """
  Bulk breakdown-report import from Excel (.xlsx) or CSV, mirroring the
  vehicle import: preview first, then row-by-row import where a bad row
  is reported (friendly Arabic/English) and does not stop the rest.
  Headers, fault categories, statuses and priorities may be Arabic or
  English. Vehicles link by vehicle number or plate; projects by number
  or name; city/workshop/driver by name.
  """

  alias Fleetms.VehicleIssues.Issue

  @template_headers ~w(vehicle_number plate_number title description fault_category priority
                       status date_reported mileage project_number project_name city driver
                       workshop is_drivable reported_by_contact authority
                       tow_truck_required workshop_entry_date
                       expected_completion_date actual_completion_date maintenance_cost)

  def template_csv do
    Fleetms.Reports.to_csv(@template_headers, [
      [
        "V-001",
        "ABC 1234",
        "ارتفاع حرارة المحرك",
        "الحرارة ترتفع عند الوقوف",
        "Engine",
        "High",
        "New",
        "2026-12-19",
        "85000",
        "001",
        "مشروع الكهرباء",
        "جدة",
        "",
        "",
        "No",
        "0500000000",
        "",
        "Yes",
        "",
        "",
        "",
        ""
      ],
      [
        "V-002",
        "XYZ 5678",
        "ضعف الفرامل",
        "",
        "فرامل",
        "متوسطة",
        "قيد الإصلاح",
        "2026-12-18",
        "120000",
        "001",
        "مشروع الكهرباء",
        "جدة",
        "",
        "",
        "Yes",
        "",
        "",
        "No",
        "2026-12-18",
        "2026-12-25",
        "",
        "1500"
      ]
    ])
  end

  def parse(filename, content) do
    Fleetms.VehicleImport.parse(filename, content, &normalize_header/1)
  end

  def normalize_header(h) do
    h = h |> to_string() |> String.trim() |> String.downcase()

    cond do
      h in ["vehicle_number", "vehicle number", "vehicle", "رقم المركبة", "المركبة"] ->
        :vehicle_number

      h in ["plate_number", "plate", "license_plate", "plate number", "رقم اللوحة", "اللوحة"] ->
        :plate_number

      h in ["title", "fault", "fault description", "العنوان", "وصف العطل", "العطل"] ->
        :title

      h in ["description", "details", "التفاصيل", "الوصف"] ->
        :description

      h in ["fault_category", "category", "فئة العطل", "الفئة"] ->
        :fault_category

      h in ["priority", "الأولوية"] ->
        :priority

      h in ["status", "الحالة"] ->
        :status

      h in ["date_reported", "report date", "date", "تاريخ البلاغ", "التاريخ"] ->
        :date_reported

      h in ["mileage", "odometer", "km", "العداد", "عداد الكيلومترات"] ->
        :mileage

      h in [
        "project_number",
        "project_code",
        "project id",
        "رقم المشروع",
        "معرف المشروع",
        "معرّف المشروع"
      ] ->
        :project_number

      h in ["project_name", "project", "اسم المشروع", "المشروع"] ->
        :project_name

      h in ["city", "المدينة"] ->
        :city

      h in ["driver", "driver name", "السائق", "اسم السائق"] ->
        :driver

      h in ["workshop", "workshop name", "الورشة", "اسم الورشة"] ->
        :workshop

      h in ["is_drivable", "drivable", "قابلة للقيادة", "يمكن قيادتها"] ->
        :is_drivable

      h in ["reported_by_contact", "contact", "تواصل المبلغ", "تواصل المبلّغ", "رقم التواصل"] ->
        :reported_by_contact

      h in ["authority", "الجهة", "السلطة"] ->
        :authority

      h in [
        "tow_truck_required",
        "tow truck",
        "tow truck required",
        "needs tow truck",
        "سطحة",
        "يحتاج سطحة",
        "هل تحتاج السيارة إلى سطحة",
        "هل تحتاج السيارة إلى سطحة لنقلها",
        "نقل بسطحة"
      ] ->
        :tow_truck_required

      h in ["workshop_entry_date", "workshop entry", "تاريخ دخول الورشة", "دخول الورشة"] ->
        :workshop_entry_date

      h in [
        "expected_completion_date",
        "expected completion",
        "تاريخ الانتهاء المتوقع",
        "الانتهاء المتوقع"
      ] ->
        :expected_completion_date

      h in [
        "actual_completion_date",
        "actual completion",
        "تاريخ الانتهاء الفعلي",
        "الانتهاء الفعلي"
      ] ->
        :actual_completion_date

      h in ["maintenance_cost", "cost", "تكلفة الصيانة", "التكلفة"] ->
        :maintenance_cost

      true ->
        :ignore
    end
  end

  @doc """
  Import parsed rows. lookups: %{vehicles, projects, cities, drivers, workshops}.
  Returns %{created: n, errors: [%{line, message}], warnings: [%{line, message}]}.
  """
  def import_rows(rows, tenant, actor, lookups) do
    opts = [tenant: tenant, actor: actor]
    maintenance? = Fleetms.Accounts.Roles.maintenance_team?(actor && actor.roles)

    Enum.reduce(rows, %{created: 0, errors: [], warnings: []}, fn row, acc ->
      case import_row(row, opts, actor, lookups, maintenance?) do
        {:ok, warnings} ->
          %{acc | created: acc.created + 1, warnings: acc.warnings ++ warnings}

        {:error, message} ->
          %{acc | errors: acc.errors ++ [%{line: row[:__line__], message: message}]}
      end
    end)
  end

  defp import_row(row, opts, actor, lookups, maintenance?) do
    vehicle = find_vehicle(lookups.vehicles, row)
    title = blank_nil(row[:title])

    cond do
      is_nil(vehicle) ->
        {:error,
         Gettext.gettext(
           FleetmsWeb.Gettext,
           "Vehicle %{vehicle} was not found. Check the vehicle number or plate",
           vehicle: blank_nil(row[:vehicle_number]) || blank_nil(row[:plate_number]) || "—"
         )}

      is_nil(title) ->
        {:error, Gettext.gettext(FleetmsWeb.Gettext, "Please enter the fault description")}

      String.length(title) > 100 ->
        {:error,
         Gettext.gettext(
           FleetmsWeb.Gettext,
           "Fault description is too long (100 characters max); put details below"
         )}

      true ->
        create_report(row, opts, actor, lookups, vehicle, title, maintenance?)
    end
  end

  defp create_report(row, opts, actor, lookups, vehicle, title, maintenance?) do
    {project, project_name, project_number} = resolve_project(lookups.projects, row)
    {city, w1} = resolve_named(lookups.cities, row[:city], [:name_ar, :name_en, :code], row)
    {driver, w2} = resolve_named(lookups.drivers, row[:driver], [:name, :employee_number], row)
    {workshop, w3} = resolve_named(lookups.workshops, row[:workshop], [:name], row)
    warnings = w1 ++ w2 ++ w3

    params =
      %{
        "date_reported" => parse_datetime(row[:date_reported]) || now(),
        "title" => title,
        "description" => blank_nil(row[:description]) |> truncate(1000),
        "mileage" => parse_decimal(row[:mileage]),
        "priority" => parse_priority(row[:priority]),
        "fault_category" => parse_category(row[:fault_category]),
        "plate_number" => blank_nil(row[:plate_number]) || vehicle.license_plate,
        "project_name" => project_name,
        "project_number" => project_number,
        "is_drivable" => parse_bool(row[:is_drivable], true),
        "reported_by_contact" => blank_nil(row[:reported_by_contact]),
        "authority" => blank_nil(row[:authority]),
        "tow_truck_required" => parse_bool(row[:tow_truck_required], false),
        "vehicle_id" => vehicle.id,
        "project_id" => project && project.id,
        "city_id" => (city && city.id) || vehicle.city_id,
        "driver_id" => (driver && driver.id) || vehicle.driver_id,
        "workshop_id" => workshop && workshop.id,
        "reported_by_id" => actor.id
      }
      |> Map.reject(fn {_k, v} -> is_nil(v) end)

    case Issue
         |> Ash.Changeset.for_create(:create_breakdown, params, opts)
         |> Ash.create() do
      {:ok, report} ->
        {:ok, warnings ++ apply_status(report, row, opts, maintenance?)}

      {:error, e} ->
        {:error, FleetmsWeb.FriendlyErrors.message(e, params)}
    end
  end

  # Status/dates/cost are maintenance decisions: apply them through the
  # maintenance-only action; an employee import keeps status New.
  defp apply_status(report, row, opts, maintenance?) do
    status = parse_status(row[:status])

    extra =
      %{
        "status" => status,
        "workshop_entry_date" => parse_date(row[:workshop_entry_date]),
        "expected_completion_date" => parse_date(row[:expected_completion_date]),
        "actual_completion_date" => parse_date(row[:actual_completion_date]),
        "maintenance_cost" => parse_decimal(row[:maintenance_cost])
      }
      |> Map.reject(fn {_k, v} -> is_nil(v) end)

    cond do
      status == "New" and map_size(extra) == 1 ->
        []

      not maintenance? ->
        [
          %{
            line: row[:__line__],
            message:
              Gettext.gettext(
                FleetmsWeb.Gettext,
                "Report imported as New; status, dates and cost need Maintenance or Admin"
              )
          }
        ]

      true ->
        case report
             |> Ash.Changeset.for_update(:change_status, extra, opts)
             |> Ash.update() do
          {:ok, _} ->
            []

          {:error, e} ->
            [%{line: row[:__line__], message: FleetmsWeb.FriendlyErrors.message(e, extra)}]
        end
    end
  end

  # --- lookups ---

  defp find_vehicle(vehicles, row) do
    number = normalize(row[:vehicle_number])
    plate = normalize(row[:plate_number])

    Enum.find(vehicles || [], fn v ->
      (number != "" and
         (normalize(v.vehicle_number) == number or normalize(v.license_plate) == number)) or
        (plate != "" and normalize(v.license_plate) == plate)
    end)
  end

  defp resolve_project(projects, row) do
    number = blank_nil(row[:project_number])
    name = blank_nil(row[:project_name])

    project =
      Enum.find(projects || [], fn p ->
        (number && normalize(p.project_code) == normalize(number)) ||
          (name && normalize(p.name) == normalize(name))
      end)

    if project do
      {project, project.name, project.project_code}
    else
      {nil, name, number}
    end
  end

  defp resolve_named(list, value, fields, row) do
    case blank_nil(value) do
      nil ->
        {nil, []}

      name ->
        case Enum.find(list || [], fn item ->
               Enum.any?(fields, &(normalize(Map.get(item, &1)) == normalize(name)))
             end) do
          nil ->
            {nil,
             [
               %{
                 line: row[:__line__],
                 message:
                   Gettext.gettext(FleetmsWeb.Gettext, "%{name} was not found and was skipped",
                     name: name
                   )
               }
             ]}

          found ->
            {found, []}
        end
    end
  end

  # --- parsing ---

  defp parse_category(nil), do: "Other"
  defp parse_category(""), do: "Other"

  defp parse_category(v) do
    case normalize(v) do
      s when s in ["engine", "محرك", "المحرك"] -> "Engine"
      s when s in ["transmission", "gearbox", "قير", "ناقل الحركة", "الجير"] -> "Transmission"
      s when s in ["brakes", "brake", "فرامل", "الفرامل"] -> "Brakes"
      s when s in ["electrical", "electric", "كهرباء", "الكهرباء"] -> "Electrical"
      s when s in ["a/c", "ac", "air conditioning", "مكيف", "المكيف", "تكييف"] -> "A/C"
      s when s in ["tires", "tyres", "tire", "إطارات", "اطارات", "كفرات"] -> "Tires"
      s when s in ["battery", "بطارية", "البطارية"] -> "Battery"
      s when s in ["body", "هيكل", "الهيكل", "بودي"] -> "Body"
      s when s in ["accident", "حادث", "الحادث"] -> "Accident"
      _ -> "Other"
    end
  end

  defp parse_status(nil), do: "New"
  defp parse_status(""), do: "New"

  defp parse_status(v) do
    case normalize(v) do
      s when s in ["new", "جديد"] ->
        "New"

      s when s in ["reviewed", "تمت المراجعة", "مراجع"] ->
        "Reviewed"

      s when s in ["sent to workshop", "أرسل إلى الورشة", "في الورشة"] ->
        "Sent to Workshop"

      s when s in ["under repair", "قيد الإصلاح", "تحت الإصلاح"] ->
        "Under Repair"

      s when s in ["waiting for parts", "بانتظار قطع الغيار", "انتظار قطع"] ->
        "Waiting for Parts"

      s
      when s in ["waiting for insurance approval", "بانتظار موافقة التأمين", "انتظار التأمين"] ->
        "Waiting for Insurance Approval"

      s when s in ["ready for collection", "جاهزة للاستلام", "جاهز للاستلام"] ->
        "Ready for Collection"

      s when s in ["closed", "مغلق", "منتهي"] ->
        "Closed"

      s when s in ["cancelled", "canceled", "ملغي"] ->
        "Cancelled"

      _ ->
        "New"
    end
  end

  defp parse_priority(nil), do: "Low"
  defp parse_priority(""), do: "Low"

  defp parse_priority(v) do
    case normalize(v) do
      s when s in ["high", "عالية", "عالي", "مرتفعة"] -> "High"
      s when s in ["medium", "متوسطة", "متوسط"] -> "Medium"
      s when s in ["none", "لا شيء", "بدون"] -> "None"
      _ -> "Low"
    end
  end

  defp parse_bool(nil, default), do: default
  defp parse_bool("", default), do: default

  defp parse_bool(v, _default) do
    normalize(v) in ["true", "yes", "y", "1", "نعم"]
  end

  defp parse_decimal(nil), do: nil
  defp parse_decimal(""), do: nil

  defp parse_decimal(v) do
    cleaned = v |> to_string() |> String.replace([",", " "], "")

    case Decimal.parse(cleaned),
      do: (
        {d, _} -> d
        _ -> nil
      )
  end

  defp parse_datetime(nil), do: nil
  defp parse_datetime(""), do: nil

  defp parse_datetime(v) do
    case parse_date(v) do
      nil -> nil
      date -> DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    end
  end

  # ISO dates, dd/mm/yyyy, and Excel serial dates.
  defp parse_date(nil), do: nil
  defp parse_date(""), do: nil

  defp parse_date(v) do
    v = v |> to_string() |> String.trim()

    cond do
      match?({:ok, _}, Date.from_iso8601(String.slice(v, 0, 10))) ->
        {:ok, date} = Date.from_iso8601(String.slice(v, 0, 10))
        date

      match?([_, _, _], String.split(v, "/")) ->
        case String.split(v, "/") do
          [d, m, y] ->
            with {d, ""} <- Integer.parse(d),
                 {m, ""} <- Integer.parse(m),
                 {y, ""} <- Integer.parse(y),
                 {:ok, date} <- Date.new(y, m, d) do
              date
            else
              _ -> nil
            end

          _ ->
            nil
        end

      match?({_, ""}, Float.parse(v)) ->
        {serial, ""} = Float.parse(v)
        if serial > 20000, do: Date.add(~D[1899-12-30], trunc(serial)), else: nil

      true ->
        nil
    end
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
  defp truncate(nil, _), do: nil
  defp truncate(s, max), do: String.slice(s, 0, max)
  defp normalize(nil), do: ""
  defp normalize(v), do: v |> to_string() |> String.trim() |> String.downcase()

  defp blank_nil(v) when v in [nil, ""], do: nil

  defp blank_nil(v) do
    case v |> to_string() |> String.trim() do
      "" -> nil
      s -> s
    end
  end
end
