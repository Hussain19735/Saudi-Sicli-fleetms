defmodule FleetmsWeb.FleetOpsLive.Vehicles do
  @moduledoc """
  Saudi Sicli vehicle register (stage 2): Hussain's fields, search/filters,
  and safe CSV import (paste or Excel-exported CSV).
  """
  use FleetmsWeb, :live_view
  require Ash.Query

  alias Fleetms.FleetOps.{City, Driver, Project}
  alias Fleetms.VehicleManagement.Vehicle

  @statuses [:Active, :Maintenance, :"Out-of-Service", :Sold, :Transferred]
  @page_size 50

  def statuses, do: @statuses

  @impl true
  def mount(params, _session, socket) do
    fire_trucks? = socket.assigns.live_action == :fire_trucks

    {:ok,
     socket
     |> assign(
       active_link: if(fire_trucks?, do: :fire_trucks, else: :fleet_vehicles),
       fire_trucks?: fire_trucks?,
       editing: nil,
       filters: filter_params(params),
       import_result: nil,
       form_values: %{},
       import_preview: nil,
       company_admin?: false,
       show_cleanup_modal: false,
       cleanup_preview: nil,
       cleanup_result: nil,
       cleanup_running: false,
       pending_delete: nil,
       page: page_param(params)
     )
     |> allow_upload(:import_file,
       accept: ~w(.csv .xlsx),
       max_entries: 1,
       max_file_size: 10_000_000
     )
     |> load()}
  end

  defp load(socket) do
    %{tenant: tenant, current_user: actor} = socket.assigns
    opts = [tenant: tenant, actor: actor]

    socket
    |> assign(
      company_admin?: Fleetms.Accounts.Roles.company_admin?(actor && actor.roles),
      cities: safe(City, opts),
      projects: safe(Project, opts),
      drivers: safe(Driver, opts),
      form: to_form(%{}, as: "vehicle"),
      import_form: to_form(%{}, as: "import")
    )
    |> load_vehicles()
  end

  # Filtering happens in PostgreSQL *before* the display limit. Previously
  # the first 500 rows were loaded and only then filtered in memory, so any
  # matching vehicle beyond that arbitrary first page (e.g. the 102 rented
  # Key Company cars, imported last) was invisible to search/owner filter.
  defp load_vehicles(socket) do
    %{tenant: tenant, current_user: actor, filters: filters, fire_trucks?: fire_trucks?} =
      socket.assigns

    opts = [tenant: tenant, actor: actor]
    query = vehicle_query(filters, fire_trucks?)

    count = Ash.count!(query, opts)
    page = socket.assigns.page |> max(1) |> min(max(ceil(count / @page_size), 1))

    vehicles =
      query
      |> Ash.Query.select([
        :id,
        :name,
        :type,
        :vehicle_number,
        :license_plate,
        :manufacturer,
        :model_code,
        :year,
        :mileage,
        :branch,
        :owner_source,
        :notes,
        :status,
        :project_id,
        :city_id,
        :driver_id,
        :project_name,
        :project_number,
        :project_manager_name,
        :project_manager_mobile,
        :insurance_expiry_date,
        :registration_expiry_date,
        :inspection_expiry_date,
        :created_at
      ])
      |> Ash.Query.sort(created_at: :desc, id: :desc)
      |> Ash.Query.limit(@page_size)
      |> Ash.Query.offset((page - 1) * @page_size)
      |> Ash.read!(opts)
      |> Ash.load!(
        [
          project: [:id, :name, :project_code, :mobile],
          city: [:id, :name_ar, :name_en],
          driver: [:id, :name]
        ],
        opts
      )

    assign(socket,
      vehicles: vehicles,
      page: page,
      page_size: @page_size,
      total_pages: max(ceil(count / @page_size), 1),
      vehicles_count: count,
      key_company_count:
        vehicle_query(%{"owner_source" => "key_company"}, fire_trucks?)
        |> Ash.count!(opts)
    )
  end

  @doc """
  Server-side register query: type scope plus search/status/project/city/
  driver/owner filters, with no limit applied (callers add limit/count).
  """
  def vehicle_query(filters, fire_trucks?) do
    filters = filters || %{}

    Vehicle
    |> then(fn q ->
      if fire_trucks?,
        do: Ash.Query.filter(q, type == :"Fire Truck"),
        else: Ash.Query.filter(q, type != :"Fire Truck")
    end)
    |> filter_search(filters["q"])
    |> filter_eq(:status, filters["status"])
    |> filter_eq(:project_id, filters["project_id"])
    |> filter_eq(:city_id, filters["city_id"])
    |> filter_eq(:driver_id, filters["driver_id"])
    |> filter_owner(filters["owner_source"])
  end

  defp filter_eq(query, _field, value) when value in [nil, ""], do: query

  defp filter_eq(query, :status, value),
    do: Ash.Query.filter(query, status == ^value)

  defp filter_eq(query, :project_id, value),
    do: Ash.Query.filter(query, project_id == ^value)

  defp filter_eq(query, :city_id, value),
    do: Ash.Query.filter(query, city_id == ^value)

  defp filter_eq(query, :driver_id, value),
    do: Ash.Query.filter(query, driver_id == ^value)

  defp filter_search(query, q) when q in [nil, ""], do: query

  defp filter_search(query, q) do
    pattern = "%" <> escape_like(String.trim(q)) <> "%"

    if pattern == "%%" do
      query
    else
      Ash.Query.filter(
        query,
        ilike(fragment("coalesce(?, '')", vehicle_number), ^pattern) or
          ilike(fragment("coalesce(?, '')", license_plate), ^pattern) or
          ilike(fragment("coalesce(?, '')", name), ^pattern) or
          ilike(fragment("coalesce(?, '')", manufacturer), ^pattern) or
          ilike(fragment("coalesce(?, '')", model_code), ^pattern) or
          ilike(fragment("coalesce(?, '')", branch), ^pattern) or
          ilike(fragment("coalesce(?, '')", project_name), ^pattern) or
          ilike(fragment("coalesce(?, '')", project_number), ^pattern) or
          ilike(fragment("coalesce(?, '')", project_manager_name), ^pattern) or
          ilike(fragment("coalesce(?, '')", project_manager_mobile), ^pattern) or
          ilike(fragment("coalesce(?, '')", owner_source), ^pattern) or
          ilike(fragment("coalesce(?, '')", notes), ^pattern) or
          ilike(fragment("coalesce(?, '')", driver.name), ^pattern) or
          ilike(fragment("coalesce(?, '')", city.name_ar), ^pattern) or
          ilike(fragment("coalesce(?, '')", city.name_en), ^pattern) or
          ilike(fragment("coalesce(?, '')", city.code), ^pattern) or
          ilike(fragment("coalesce(?, '')", project.name), ^pattern) or
          ilike(fragment("coalesce(?, '')", project.project_code), ^pattern)
      )
    end
  end

  defp filter_owner(query, value) when value in [nil, ""], do: query

  defp filter_owner(query, "key_company") do
    Ash.Query.filter(
      query,
      ilike(fragment("coalesce(?, '')", owner_source), "%المفتاح%") or
        ilike(fragment("coalesce(?, '')", notes), "%المفتاح%") or
        ilike(fragment("coalesce(?, '')", owner_source), "%key company%") or
        ilike(fragment("coalesce(?, '')", notes), "%key company%") or
        ilike(fragment("coalesce(?, '')", owner_source), "%key rent%") or
        ilike(fragment("coalesce(?, '')", notes), "%key rent%")
    )
  end

  defp filter_owner(query, "other") do
    Ash.Query.filter(
      query,
      not ilike(fragment("coalesce(?, '')", owner_source), "%المفتاح%") and
        not ilike(fragment("coalesce(?, '')", notes), "%المفتاح%") and
        not ilike(fragment("coalesce(?, '')", owner_source), "%key company%") and
        not ilike(fragment("coalesce(?, '')", notes), "%key company%") and
        not ilike(fragment("coalesce(?, '')", owner_source), "%key rent%") and
        not ilike(fragment("coalesce(?, '')", notes), "%key rent%")
    )
  end

  defp filter_owner(query, value),
    do: Ash.Query.filter(query, owner_source == ^value)

  defp escape_like(value) do
    value
    |> String.replace("\\", "\\\\")
    |> String.replace("%", "\\%")
    |> String.replace("_", "\\_")
  end

  defp safe(resource, opts) do
    fields =
      case resource do
        City -> [:id, :name_ar, :name_en, :code]
        Project -> [:id, :name, :project_code, :mobile]
        Driver -> [:id, :name]
        _ -> [:id]
      end

    resource |> Ash.Query.select(fields) |> Ash.Query.limit(500) |> Ash.read!(opts)
  rescue
    _ -> []
  end

  @filter_keys ~w(q status project_id city_id driver_id owner_source)

  defp page_param(params) do
    case Integer.parse(to_string(params["page"] || "1")) do
      {n, _} when n > 0 -> n
      _ -> 1
    end
  end

  defp filter_params(params),
    do: params |> Map.take(@filter_keys) |> Map.reject(fn {_k, v} -> v in [nil, ""] end)

  @impl true
  def handle_params(params, _uri, socket) do
    # Honour ?q= / ?owner_source=key_company etc. in the URL; previously
    # mount ignored params so shared/bookmarked filter links did nothing.
    filters = filter_params(params)

    page = page_param(params)

    if filters == socket.assigns.filters and page == socket.assigns.page do
      {:noreply, socket}
    else
      {:noreply, socket |> assign(filters: filters, page: page) |> load_vehicles()}
    end
  end

  @impl true
  def handle_event("filter", params, socket) do
    {:noreply, socket |> assign(filters: filter_params(params), page: 1) |> load_vehicles()}
  end

  def handle_event("page", %{"page" => page}, socket) do
    {:noreply, socket |> assign(page: page_param(%{"page" => page})) |> load_vehicles()}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    {:noreply,
     assign(socket, editing: Enum.find(socket.assigns.vehicles, &(&1.id == id)), form_values: %{})}
  end

  def handle_event("cancel", _, socket),
    do: {:noreply, assign(socket, editing: nil, form_values: %{})}

  def handle_event("delete", %{"id" => id}, socket) do
    %{tenant: tenant, current_user: actor} = socket.assigns

    if Fleetms.Accounts.Roles.company_admin?(actor && actor.roles) do
      vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == id))

      cond do
        is_nil(vehicle) ->
          {:noreply, put_flash(socket, :error, gettext("Vehicle not found"))}

        true ->
          old = %{
            id: vehicle.id,
            name: vehicle.name,
            vehicle_number: vehicle.vehicle_number,
            license_plate: vehicle.license_plate,
            manufacturer: vehicle.manufacturer,
            model_code: vehicle.model_code,
            year: vehicle.year,
            status: to_string(vehicle.status || "")
          }

          vehicle = Ash.load!(vehicle, [:photos], tenant: tenant, actor: actor)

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

              {:noreply,
               socket
               |> assign(editing: nil, pending_delete: nil)
               |> load()
               |> put_flash(:info, gettext("Vehicle deleted"))}

            {:error, error} ->
              {:noreply, put_flash(socket, :error, FleetmsWeb.FriendlyErrors.message(error))}
          end
      end
    else
      {:noreply, put_flash(socket, :error, gettext("Only Company Admin can delete vehicles"))}
    end
  end

  def handle_event("request_delete", %{"id" => id}, socket) do
    if socket.assigns.company_admin? do
      {:noreply,
       assign(socket, pending_delete: Enum.find(socket.assigns.vehicles, &(&1.id == id)))}
    else
      {:noreply, put_flash(socket, :error, gettext("Only Company Admin can delete vehicles"))}
    end
  end

  def handle_event("cancel_delete", _, socket),
    do: {:noreply, assign(socket, pending_delete: nil)}

  def handle_event("open_cleanup", _, socket) do
    %{tenant: tenant, current_user: actor} = socket.assigns

    if Fleetms.Accounts.Roles.company_admin?(actor && actor.roles) do
      # Scan every vehicle (the register list itself is capped at 500),
      # but preview/1 dedupes by id so counts stay <= total scanned.
      preview =
        Vehicle
        |> Ash.read!(tenant: tenant, actor: actor)
        |> Fleetms.VehicleCleanup.preview()

      {:noreply,
       assign(socket, show_cleanup_modal: true, cleanup_preview: preview, cleanup_result: nil)}
    else
      {:noreply, put_flash(socket, :error, gettext("Only Company Admin can delete vehicles"))}
    end
  end

  def handle_event("cancel_cleanup", _, socket),
    do: {:noreply, assign(socket, show_cleanup_modal: false, cleanup_preview: nil)}

  def handle_event("confirm_cleanup", _, socket) do
    %{tenant: tenant, current_user: actor} = socket.assigns

    if Fleetms.Accounts.Roles.company_admin?(actor && actor.roles) do
      {:noreply,
       socket
       |> assign(
         show_cleanup_modal: false,
         cleanup_preview: nil,
         cleanup_running: true,
         cleanup_result: nil
       )
       |> start_async(:vehicle_cleanup, fn -> Fleetms.VehicleCleanup.cleanup(tenant, actor) end)}
    else
      {:noreply, put_flash(socket, :error, gettext("Only Company Admin can delete vehicles"))}
    end
  end

  def handle_event("save", %{"vehicle" => params}, socket) do
    %{tenant: tenant, current_user: actor, editing: editing} = socket.assigns
    params = clean(params, socket)

    result =
      if editing do
        editing
        |> Ash.Changeset.for_update(:update, params, tenant: tenant, actor: actor)
        |> Ash.update()
      else
        Vehicle
        |> Ash.Changeset.for_create(:create, params, tenant: tenant, actor: actor)
        |> Ash.create()
      end

    case result do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(editing: nil, form_values: %{})
         |> load()
         |> put_flash(:info, gettext("Saved successfully"))}

      {:error, error} ->
        {:noreply,
         socket
         |> assign(form_values: params)
         |> put_flash(:error, FleetmsWeb.FriendlyErrors.message(error, params))}
    end
  end

  def handle_event("validate_import", _params, socket), do: {:noreply, socket}

  def handle_event("preview_import", _params, socket) do
    result =
      consume_uploaded_entries(socket, :import_file, fn %{path: path}, entry ->
        content = File.read!(path)
        {:ok, Fleetms.VehicleImport.parse(entry.client_name, content)}
      end)
      |> List.first()

    case result do
      {:ok, rows} ->
        {:noreply,
         socket
         |> assign(import_preview: rows, import_result: nil)
         |> put_flash(:info, gettext("Preview ready. Review then confirm import"))}

      {:error, msg} ->
        {:noreply, put_flash(socket, :error, msg)}

      _ ->
        {:noreply, put_flash(socket, :error, gettext("Choose a CSV or Excel file first"))}
    end
  end

  def handle_event("confirm_import", _params, socket) do
    %{tenant: tenant, current_user: actor, import_preview: rows} = socket.assigns

    if rows do
      lookups = %{
        cities: socket.assigns.cities,
        projects: socket.assigns.projects,
        drivers: socket.assigns.drivers
      }

      rows =
        if socket.assigns.fire_trucks?,
          do: Enum.map(rows, &Map.put(&1, :type, "Fire Truck")),
          else: rows

      result = Fleetms.VehicleImport.import_rows(rows, tenant, actor, lookups)

      {:noreply,
       socket
       |> assign(import_preview: nil, import_result: result)
       |> load()
       |> put_flash(:info, gettext("Import finished"))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("import_csv", %{"import" => %{"csv" => csv}}, socket) do
    %{tenant: tenant, current_user: actor} = socket.assigns
    result = import_csv(csv || "", socket, tenant, actor)

    {:noreply,
     socket
     |> assign(import_result: result)
     |> load()
     |> put_flash(:info, gettext("Import finished"))}
  end

  @impl true
  def handle_async(:vehicle_cleanup, {:ok, {:ok, summary}}, socket) do
    {:noreply,
     socket
     |> assign(cleanup_running: false, cleanup_result: summary, editing: nil, pending_delete: nil)
     |> load()
     |> put_flash(
       :info,
       gettext(
         "Cleanup finished: %{total} deleted (%{duplicates} duplicates, %{vehicles} Vehicle records)",
         total: summary.total_deleted,
         duplicates: summary.duplicates_deleted,
         vehicles: summary.vehicle_records_deleted
       )
     )}
  end

  def handle_async(:vehicle_cleanup, {:ok, {:error, reason}}, socket) do
    {:noreply,
     socket
     |> assign(cleanup_running: false)
     |> put_flash(:error, gettext("Cleanup failed: %{reason}", reason: inspect(reason)))}
  end

  def handle_async(:vehicle_cleanup, {:exit, reason}, socket) do
    {:noreply,
     socket
     |> assign(cleanup_running: false)
     |> put_flash(:error, gettext("Cleanup failed: %{reason}", reason: inspect(reason)))}
  end

  defp clean(params, socket) do
    allowed =
      ~w(name vehicle_number license_plate manufacturer model_code year mileage branch status
         insurance_expiry_date registration_expiry_date inspection_expiry_date project_id city_id driver_id type project_name project_number project_manager_name project_manager_mobile owner_source notes)

    params
    |> Map.take(allowed)
    |> Map.new(fn {k, v} -> {k, if(v == "", do: nil, else: v)} end)
    |> Map.put(
      "type",
      if(socket.assigns.fire_trucks?,
        do: "Fire Truck",
        else:
          params["type"] || (socket.assigns.editing && to_string(socket.assigns.editing.type)) ||
            "Pickup Truck"
      )
    )
    |> then(fn p ->
      if p["name"] in [nil, ""],
        do:
          Map.put(
            p,
            "name",
            (socket.assigns.editing && socket.assigns.editing.name) || p["vehicle_number"] ||
              p["license_plate"] || "Vehicle"
          ),
        else: p
    end)
  end

  # CSV import: header row in English or Arabic. Recognized columns:
  # vehicle_number, plate/license_plate, manufacturer, model, year, odometer/mileage,
  # branch, city, project, driver, insurance_expiry, registration_expiry, inspection_expiry, status
  defp import_csv(csv, socket, tenant, actor) do
    lines = csv |> String.split(~r/\r?\n/, trim: true)

    case lines do
      [] ->
        %{created: 0, errors: [gettext("Empty CSV")]}

      [header | rows] ->
        headers = header |> split_row() |> Enum.map(&normalize_header/1)

        Enum.reduce(rows, %{created: 0, errors: []}, fn row, acc ->
          values = split_row(row)
          data = headers |> Enum.zip(values) |> Map.new()
          params = csv_params(data, socket)

          case Vehicle
               |> Ash.Changeset.for_create(:create, params, tenant: tenant, actor: actor)
               |> Ash.create() do
            {:ok, _} -> %{acc | created: acc.created + 1}
            {:error, e} -> %{acc | errors: acc.errors ++ [FleetmsWeb.FriendlyErrors.message(e)]}
          end
        end)
    end
  end

  defp split_row(row),
    do: row |> String.split(",") |> Enum.map(&(&1 |> String.trim() |> String.trim("\"")))

  defp normalize_header(h) do
    h = h |> String.trim() |> String.downcase()

    cond do
      h in ["vehicle_number", "vehicle number", "رقم المركبة"] ->
        :vehicle_number

      h in ["plate", "license_plate", "plate number", "رقم اللوحة", "اللوحة"] ->
        :license_plate

      h in ["manufacturer", "make", "المصنع", "الشركة المصنعة"] ->
        :manufacturer

      h in ["model", "الموديل"] ->
        :model_code

      h in ["year", "model year", "سنة الصنع", "الموديل سنة"] ->
        :year

      h in ["odometer", "mileage", "km", "العداد", "عداد الكيلومترات"] ->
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
        "جوال مدير المشروع"
      ] ->
        :project_manager_mobile

      h in ["project", "project_id", "المشروع"] ->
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

      h in ["name", "vehicle_name", "vehicle name", "اسم المركبة", "الاسم"] ->
        :name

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

  defp csv_params(data, socket) do
    city = find_by(socket.assigns.cities, data[:city], [:name_ar, :name_en])

    project =
      find_by(
        socket.assigns.projects,
        data[:project] || data[:project_number] || data[:project_name],
        [:project_code, :name]
      )

    driver = find_by(socket.assigns.drivers, data[:driver], [:name, :employee_number])

    %{
      "name" => data[:name] || data[:vehicle_number] || data[:license_plate] || "Vehicle",
      "vehicle_number" => data[:vehicle_number],
      "license_plate" => data[:license_plate],
      "manufacturer" => data[:manufacturer],
      "model_code" => data[:model_code],
      "year" => parse_int(data[:year]),
      "mileage" => parse_decimal(data[:mileage]),
      "branch" => data[:branch],
      "status" => parse_status(data[:status]),
      "insurance_expiry_date" => empty_nil(data[:insurance_expiry_date]),
      "registration_expiry_date" => empty_nil(data[:registration_expiry_date]),
      "inspection_expiry_date" => empty_nil(data[:inspection_expiry_date]),
      "project_name" => data[:project_name] || (project && project.name),
      "project_number" =>
        data[:project_number] || data[:project] || (project && project.project_code),
      "project_manager_name" =>
        data[:project_manager_name] || (project && project.contact_person),
      "project_manager_mobile" => data[:project_manager_mobile] || (project && project.mobile),
      "city_id" => city && city.id,
      "project_id" => project && project.id,
      "driver_id" => driver && driver.id,
      "owner_source" => empty_nil(data[:owner_source]),
      "notes" => empty_nil(data[:notes]),
      "type" => if(socket.assigns.fire_trucks?, do: "Fire Truck", else: "Pickup Truck")
    }
    |> Map.reject(fn {_k, v} -> is_nil(v) end)
  end

  defp find_by(_list, nil, _fields), do: nil
  defp find_by(_list, "", _fields), do: nil

  defp find_by(list, value, fields) do
    Enum.find(list, fn item ->
      Enum.any?(fields, &(to_string(Map.get(item, &1)) == value))
    end)
  end

  defp empty_nil(v) when v in [nil, ""], do: nil
  defp empty_nil(v), do: v
  defp parse_int(nil), do: nil

  defp parse_int(v),
    do:
      case(Integer.parse(v),
        do: (
          {n, _} -> n
          _ -> nil
        )
      )

  defp parse_decimal(nil), do: nil

  defp parse_decimal(v),
    do:
      case(Decimal.parse(v),
        do: (
          {d, _} -> d
          _ -> nil
        )
      )

  defp parse_status(nil), do: "Active"

  defp parse_status(v) do
    cond do
      v in ["Active", "نشطة", "نشط"] -> "Active"
      v in ["Maintenance", "Under Maintenance", "تحت الصيانة"] -> "Maintenance"
      v in ["Out-of-Service", "Out of Service", "خارج الخدمة"] -> "Out-of-Service"
      v in ["Sold", "مباعة"] -> "Sold"
      v in ["Transferred", "محولة", "منقولة"] -> "Transferred"
      true -> "Active"
    end
  end

  def filtered(vehicles, filters) do
    q = String.downcase(filters["q"] || "")

    Enum.filter(vehicles, fn v ->
      matches_q =
        q == "" or
          Enum.any?(
            [
              v.vehicle_number,
              v.license_plate,
              v.name,
              v.manufacturer,
              v.model_code,
              v.branch,
              v.project_name,
              v.project_number,
              v.project_manager_name,
              v.project_manager_mobile,
              v.owner_source,
              v.notes,
              v.driver && v.driver.name,
              v.project && v.project.name,
              v.project && v.project.project_code
            ],
            &(is_binary(&1) and String.contains?(String.downcase(&1), q))
          )

      matches_q and
        match_filter(filters["status"], v.status) and
        match_filter(filters["project_id"], v.project_id) and
        match_filter(filters["city_id"], v.city_id) and
        match_filter(filters["driver_id"], v.driver_id) and
        match_owner(filters["owner_source"], v)
    end)
  end

  def key_company?(v) do
    text = String.downcase(to_string(v.owner_source || "") <> " " <> to_string(v.notes || ""))

    String.contains?(text, "المفتاح") or String.contains?(text, "key company") or
      String.contains?(text, "key rent")
  end

  defp match_owner(nil, _), do: true
  defp match_owner("", _), do: true
  defp match_owner("key_company", v), do: key_company?(v)
  defp match_owner("other", v), do: not key_company?(v)
  defp match_owner(want, v), do: to_string(v.owner_source || "") == want

  defp match_filter(nil, _), do: true
  defp match_filter("", _), do: true
  defp match_filter(want, got), do: to_string(want) == to_string(got)

  def val(values, record, field) do
    if Map.has_key?(values || %{}, to_string(field)),
      do: (values || %{})[to_string(field)] || "",
      else: (record && Map.get(record, field)) || ""
  end

  def expiry_badge(nil), do: {"—", "bg-gray-100 text-gray-600"}

  def expiry_badge(date) do
    days = Date.diff(date, Date.utc_today())

    cond do
      days < 0 -> {to_string(date), "bg-red-100 text-red-700"}
      days <= 30 -> {to_string(date), "bg-amber-100 text-amber-700"}
      true -> {to_string(date), "bg-green-100 text-green-700"}
    end
  end
end
