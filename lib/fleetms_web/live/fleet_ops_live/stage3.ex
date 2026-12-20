defmodule FleetmsWeb.FleetOpsLive.Stage3Helpers do
  @moduledoc false
  def opts(socket), do: [tenant: socket.assigns.tenant, actor: socket.assigns.current_user]

  # Bounded lists: newest 100 rows max, so a huge tenant cannot blow up
  # memory/render time. Filters narrow further in the UI.
  def safe_read(resource, opts, load \\ []) do
    resource
    |> Ash.Query.sort(created_at: :desc)
    |> Ash.Query.limit(100)
    |> Ash.read!(opts)
    |> Ash.load!(load, opts)
  rescue
    _ -> []
  end

  def clean(params, allowed) do
    params
    |> Map.take(allowed)
    |> Map.new(fn {k, v} -> {k, if(v == "", do: nil, else: v)} end)
  end

  def error_message(error, params \\ %{}),
    do: FleetmsWeb.FriendlyErrors.message(error, params)

  def maintenance?(user), do: Fleetms.Accounts.Roles.maintenance_team?(user && user.roles)
end

defmodule FleetmsWeb.FleetOpsLive.Breakdowns do
  @moduledoc "Breakdown reports (stage 3): employees submit/see own; maintenance manages status."
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage3Helpers

  alias Fleetms.FleetOps.{City, Driver, Project, Workshop}
  alias Fleetms.VehicleIssues.Issue
  alias Fleetms.VehicleManagement.Vehicle

  @fields ~w(title description mileage priority fault_category plate_number is_drivable
             reported_by_contact authority tow_truck_required vehicle_id
             project_id project_name project_number city_id driver_id workshop_id)

  def statuses, do: Fleetms.Enums.breakdown_statuses()
  def categories, do: Fleetms.Enums.fault_categories()

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     socket
     |> assign(
       active_link: :breakdowns,
       editing: nil,
       selected_vehicle: nil,
       filters: %{"q" => params["q"] || "", "status" => ""},
       form_params: %{},
       form_errors: [],
       import_preview: nil,
       import_result: nil
     )
     |> allow_upload(:photos,
       accept: ~w(.jpg .jpeg .png .webp),
       max_entries: 5,
       max_file_size: 8_000_000
     )
     |> allow_upload(:import_file,
       accept: ~w(.csv .xlsx),
       max_entries: 1,
       max_file_size: 10_000_000
     )
     |> load()}
  end

  defp load(socket) do
    o = opts(socket)

    assign(socket,
      reports: safe_read(Issue, o, [:vehicle, :project, :city, :driver, :workshop]),
      vehicles: safe_read(Vehicle, o, [:project, :city, :driver]),
      projects: safe_read(Project, o),
      cities: safe_read(City, o),
      drivers: safe_read(Driver, o),
      workshops: safe_read(Workshop, o),
      form: to_form(%{}, as: "report"),
      import_form: to_form(%{}, as: "import")
    )
  end

  @impl true
  def handle_event("filter", params, socket),
    do: {:noreply, assign(socket, filters: Map.take(params, ["q", "status", "vehicle_id"]))}

  # Keep every typed value in assigns: any re-render (vehicle pick, photo
  # upload progress) must not wipe the form, which previously reset the
  # required vehicle select and made the browser silently block submit.
  def handle_event("vehicle_selected", %{"report" => params}, socket) do
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == params["vehicle_id"]))

    params = Map.merge(socket.assigns.form_params, params)

    params =
      if vehicle && vehicle.project && blank?(params["project_name"]) &&
           blank?(params["project_number"]) do
        params
        |> Map.put("project_id", vehicle.project.id)
        |> Map.put("project_name", vehicle.project.name)
        |> Map.put("project_number", vehicle.project.project_code)
      else
        params
      end

    {:noreply, assign(socket, selected_vehicle: vehicle, form_params: params)}
  end

  def handle_event("vehicle_selected", _, socket), do: {:noreply, socket}

  def handle_event("project_selected", %{"report" => params}, socket) do
    project = Enum.find(socket.assigns.projects, &(&1.id == params["project_id"]))

    params = Map.merge(socket.assigns.form_params, params)

    params =
      if project do
        params
        |> Map.put("project_name", project.name)
        |> Map.put("project_number", project.project_code)
      else
        params
      end

    {:noreply, assign(socket, form_params: params)}
  end

  def handle_event("project_selected", _, socket), do: {:noreply, socket}

  def handle_event("edit", %{"id" => id}, socket) do
    report = Enum.find(socket.assigns.reports, &(&1.id == id))

    params =
      if report do
        Map.new(@fields, fn f -> {f, to_string(Map.get(report, String.to_atom(f)) || "")} end)
        |> Map.put("project_name", project_name_of(report))
        |> Map.put("project_number", project_number_of(report))
      else
        %{}
      end

    params = if report, do: Map.put(params, "status", to_string(report.status)), else: params

    vehicles =
      if report && report.vehicle &&
           not Enum.any?(socket.assigns.vehicles, &(&1.id == report.vehicle_id)) do
        [report.vehicle | socket.assigns.vehicles]
      else
        socket.assigns.vehicles
      end

    {:noreply,
     assign(socket,
       editing: report,
       vehicles: vehicles,
       selected_vehicle: report && report.vehicle,
       form_params: params,
       form_errors: []
     )}
  end

  def handle_event("cancel", _, socket),
    do: {:noreply, assign(socket, editing: nil, selected_vehicle: nil, form_params: %{}, form_errors: [])}

  def handle_event("validate", %{"report" => params}, socket),
    do: {:noreply, assign(socket, form_params: params)}

  def handle_event("validate", _params, socket), do: {:noreply, socket}

  def handle_event("cancel_upload", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :photos, ref)}

  def handle_event("save", %{"report" => raw_params}, socket) do
    o = opts(socket)
    params = raw_params |> clean(@fields) |> resolve_project(socket.assigns.projects)
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == params["vehicle_id"]))

    errors =
      []
      |> add_error(blank?(params["vehicle_id"]), gettext("Please select a vehicle"))
      |> add_error(blank?(params["title"]), gettext("Please enter the fault description"))
      |> add_error(
        String.length(params["title"] || "") > 100,
        gettext("Fault description is too long (100 characters max); put details below")
      )
      |> add_error(
        String.length(params["description"] || "") > 1000,
        gettext("Details are too long (1000 characters max)")
      )
      |> add_error(
        photo_upload_errors(socket) != [],
        gettext("A photo could not be uploaded; remove it or choose a smaller image")
      )

    if errors != [] do
      {:noreply,
       socket
       |> assign(form_params: raw_params, form_errors: errors)
       |> put_flash(:error, Enum.join(errors, " · "))}
    else
      params =
        params
        |> Map.put(
          "plate_number",
          params["plate_number"] ||
            (socket.assigns.editing && socket.assigns.editing.plate_number) ||
            (vehicle && vehicle.license_plate)
        )
        |> Map.put("date_reported", DateTime.utc_now() |> DateTime.truncate(:second))
        |> Map.put(
          "photo_urls",
          ((socket.assigns.editing && socket.assigns.editing.photo_urls) || []) ++
            consume_photos(socket)
        )

      result =
        if socket.assigns.editing do
          socket.assigns.editing
          |> Ash.Changeset.for_update(:update_breakdown, Map.delete(params, "date_reported"), o)
          |> Ash.update()
        else
          params = Map.put(params, "reported_by_id", socket.assigns.current_user.id)

          Issue
          |> Ash.Changeset.for_create(:create_breakdown, params, o)
          |> Ash.create()
        end

      case result do
        {:ok, saved} ->
          if socket.assigns.editing && raw_params["status"] &&
               raw_params["status"] != to_string(socket.assigns.editing.status) &&
               maintenance?(socket.assigns.current_user) do
            saved
            |> Ash.Changeset.for_update(:change_status, %{"status" => raw_params["status"]}, o)
            |> Ash.update()
          end

          unless socket.assigns.editing do
            Fleetms.Notifications.breakdown_event(
              socket.assigns.tenant,
              socket.assigns.current_user,
              saved,
              :created
            )
          end

          {:noreply,
           socket
           |> assign(editing: nil, form_params: %{}, form_errors: [])
           |> load()
           |> put_flash(:info, gettext("Saved successfully"))}

        {:error, error} ->
          msg = friendly_error(error)

          {:noreply,
           socket
           |> assign(form_params: raw_params, form_errors: [msg])
           |> put_flash(:error, msg)}
      end
    end
  end

  def handle_event("change_status", %{"report_id" => id, "status" => status}, socket) do
    o = opts(socket)
    report = Enum.find(socket.assigns.reports, &(&1.id == id))

    result =
      report &&
        report
        |> Ash.Changeset.for_update(:change_status, %{"status" => status}, o)
        |> Ash.update()

    case result do
      {:ok, updated} ->
        kind =
          if to_string(updated.status) == "Ready for Collection",
            do: :ready,
            else: :status_changed

        Fleetms.Notifications.breakdown_event(
          socket.assigns.tenant,
          socket.assigns.current_user,
          updated,
          kind,
          report && report.status
        )

        {:noreply, socket |> load() |> put_flash(:info, gettext("Status updated"))}

      _ ->
        {:noreply, put_flash(socket, :error, gettext("You do not have permission"))}
    end
  end

  def handle_event("validate_import", _params, socket), do: {:noreply, socket}

  def handle_event("preview_import", _params, socket) do
    result =
      consume_uploaded_entries(socket, :import_file, fn %{path: path}, entry ->
        {:ok, Fleetms.BreakdownImport.parse(entry.client_name, File.read!(path))}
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

  def handle_event("cancel_import", _params, socket),
    do: {:noreply, assign(socket, import_preview: nil)}

  def handle_event("confirm_import", _params, socket) do
    %{tenant: tenant, current_user: actor, import_preview: rows} = socket.assigns

    if rows do
      lookups = %{
        vehicles: socket.assigns.vehicles,
        projects: socket.assigns.projects,
        cities: socket.assigns.cities,
        drivers: socket.assigns.drivers,
        workshops: socket.assigns.workshops
      }

      result = Fleetms.BreakdownImport.import_rows(rows, tenant, actor, lookups)

      {:noreply,
       socket
       |> assign(import_preview: nil, import_result: result)
       |> load()
       |> put_flash(:info, gettext("Import finished"))}
    else
      {:noreply, socket}
    end
  end

  defp blank?(v), do: v in [nil, ""]
  defp add_error(list, true, msg), do: list ++ [msg]
  defp add_error(list, false, _msg), do: list

  defp photo_upload_errors(socket) do
    upload = socket.assigns.uploads.photos

    Phoenix.Component.upload_errors(upload) ++
      Enum.flat_map(upload.entries, &Phoenix.Component.upload_errors(upload, &1))
  end

  def upload_error_text(:too_large), do: gettext("Photo is too large (8 MB max)")
  def upload_error_text(:not_accepted), do: gettext("Only JPG, PNG or WebP photos are accepted")
  def upload_error_text(:too_many_files), do: gettext("Maximum 5 photos")
  def upload_error_text(_), do: gettext("Photo could not be uploaded")

  defp friendly_error(error) do
    msg = error_message(error)

    cond do
      String.contains?(msg, "Forbidden") -> gettext("You do not have permission")
      String.contains?(msg, "title") -> gettext("Please enter the fault description")
      String.contains?(msg, "vehicle") -> gettext("Please select a vehicle")
      true -> gettext("Could not save the report; check the fields and try again")
    end
  end

  # Fill name/number from a chosen project; link a typed name/number to a
  # defined project when it matches; otherwise keep the typed text as-is.
  defp resolve_project(params, projects) do
    name = String.trim(params["project_name"] || "")
    number = String.trim(params["project_number"] || "")
    chosen = Enum.find(projects, &(&1.id == params["project_id"]))

    cond do
      chosen && (blank?(name) || name == chosen.name) &&
          (blank?(number) || number == chosen.project_code) ->
        params
        |> Map.put("project_name", chosen.name)
        |> Map.put("project_number", chosen.project_code)

      true ->
        match =
          Enum.find(projects, fn p ->
            (number != "" && String.downcase(p.project_code) == String.downcase(number)) ||
              (name != "" && String.downcase(p.name) == String.downcase(name))
          end)

        params
        |> Map.put("project_id", match && match.id)
        |> Map.put(
          "project_name",
          cond do
            name == "" -> match && match.name
            match && String.downcase(match.name) == String.downcase(name) -> match.name
            true -> name
          end
        )
        |> Map.put(
          "project_number",
          cond do
            number == "" ->
              match && match.project_code

            match && String.downcase(match.project_code) == String.downcase(number) ->
              match.project_code

            true ->
              number
          end
        )
    end
  end

  defp consume_photos(socket) do
    consume_uploaded_entries(socket, :photos, fn %{path: path}, entry ->
      data = File.read!(path)
      mime = entry.client_type || "image/jpeg"
      {:ok, "data:#{mime};base64," <> Base.encode64(data)}
    end)
  rescue
    _ -> []
  end

  def filtered(reports, filters) do
    q = String.downcase(filters["q"] || "")

    Enum.filter(reports, fn r ->
      (filters["status"] in [nil, ""] or to_string(r.status) == filters["status"]) and
        (filters["vehicle_id"] in [nil, ""] or r.vehicle_id == filters["vehicle_id"]) and
        (q == "" or
           String.contains?(
             String.downcase(
               "#{r.issue_number} #{r.title} #{r.plate_number} #{r.description} #{r.project_name} #{r.project_number}"
             ),
             q
           ))
    end)
  end

  def field_value(params, editing, field) do
    if Map.has_key?(params || %{}, to_string(field)),
      do: (params || %{})[to_string(field)] || "",
      else: (editing && Map.get(editing, field)) || ""
  end

  def driver_name(vehicle) do
    case vehicle && Map.get(vehicle, :driver) do
      %Fleetms.FleetOps.Driver{name: name} -> name
      _ -> nil
    end
  end

  def project_name_of(report) do
    report.project_name ||
      case report.project do
        %Fleetms.FleetOps.Project{name: name} -> name
        _ -> ""
      end
  end

  def project_number_of(report) do
    report.project_number ||
      case report.project do
        %Fleetms.FleetOps.Project{project_code: code} -> code
        _ -> ""
      end
  end
end

defmodule FleetmsWeb.FleetOpsLive.Workshops do
  @moduledoc "Workshops with computed repair stats (stage 3)."
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage3Helpers

  alias Fleetms.FleetOps.{City, Invoice, Workshop}
  alias Fleetms.VehicleIssues.Issue

  @fields ~w(name contact_person phone email address city_id)
  @open_statuses [
    :New,
    :Reviewed,
    :"Sent to Workshop",
    :"Under Repair",
    :"Waiting for Parts",
    :"Waiting for Insurance Approval",
    :"Ready for Collection",
    :Open
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(active_link: :workshops, editing: nil, search: "", form_values: %{})
     |> load()}
  end

  defp load(socket) do
    o = opts(socket)

    assign(socket,
      workshops: safe_read(Workshop, o, [:city]),
      cities: safe_read(City, o),
      reports: safe_read(Issue, o),
      invoices: safe_read(Invoice, o),
      form: to_form(%{}, as: "record")
    )
  end

  @impl true
  def handle_event("search", %{"q" => q}, socket), do: {:noreply, assign(socket, search: q)}

  def handle_event("edit", %{"id" => id}, socket),
    do:
      {:noreply,
       assign(socket,
         editing: Enum.find(socket.assigns.workshops, &(&1.id == id)),
         form_values: %{}
       )}

  def handle_event("cancel", _, socket),
    do: {:noreply, assign(socket, editing: nil, form_values: %{})}

  def handle_event("save", %{"record" => params}, socket) do
    o = opts(socket)
    params = clean(params, @fields)

    result =
      if socket.assigns.editing do
        socket.assigns.editing |> Ash.Changeset.for_update(:update, params, o) |> Ash.update()
      else
        Workshop |> Ash.Changeset.for_create(:create, params, o) |> Ash.create()
      end

    case result do
      {:ok, saved} ->
        _ = saved

        {:noreply,
         socket
         |> assign(editing: nil, form_values: %{})
         |> load()
         |> put_flash(:info, gettext("Saved successfully"))}

      {:error, e} ->
        {:noreply,
         socket |> assign(form_values: params) |> put_flash(:error, error_message(e, params))}
    end
  end

  def stats(workshop, reports, invoices) do
    mine = Enum.filter(reports, &(&1.workshop_id == workshop.id))
    my_invoices = Enum.filter(invoices, &(&1.workshop_id == workshop.id))

    completed =
      Enum.filter(
        mine,
        &(&1.status in [:Closed, :Resolved] and &1.actual_completion_date &&
            &1.workshop_entry_date)
      )

    avg_days =
      if completed == [] do
        nil
      else
        completed
        |> Enum.map(&Date.diff(&1.actual_completion_date, &1.workshop_entry_date))
        |> Enum.sum()
        |> Kernel./(length(completed))
        |> Float.round(1)
      end

    %{
      vehicles: mine |> Enum.map(& &1.vehicle_id) |> Enum.uniq() |> length(),
      open: Enum.count(mine, &(&1.status in @open_statuses)),
      completed: Enum.count(mine, &(&1.status in [:Closed, :Resolved])),
      total_cost:
        Enum.reduce(
          my_invoices,
          Decimal.new(0),
          &Decimal.add(&2, &1.total_amount || Decimal.new(0))
        ),
      avg_days: avg_days
    }
  end

  def field_value(values, record, field) do
    if Map.has_key?(values || %{}, to_string(field)),
      do: (values || %{})[to_string(field)] || "",
      else: (record && Map.get(record, field)) || ""
  end
end

defmodule FleetmsWeb.FleetOpsLive.Invoices do
  @moduledoc "Invoice tracking (stage 3). Maintenance/Admin only (Ash policies)."
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage3Helpers

  alias Fleetms.FleetOps.{Invoice, Workshop}
  alias Fleetms.VehicleIssues.Issue
  alias Fleetms.VehicleManagement.Vehicle

  @fields ~w(invoice_number plate_number project_name project_number invoice_date amount vat
             status attachment_url payment_date notes vehicle_id workshop_id breakdown_id)

  def statuses, do: Fleetms.Enums.invoice_statuses()

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       active_link: :invoices,
       editing: nil,
       form_values: %{},
       filters: %{"q" => "", "status" => ""}
     )
     |> load()}
  end

  defp load(socket) do
    o = opts(socket)

    assign(socket,
      invoices: safe_read(Invoice, o, [:vehicle, :workshop, :breakdown]),
      vehicles: safe_read(Vehicle, o, [:project]),
      workshops: safe_read(Workshop, o),
      reports: safe_read(Issue, o, [:project]),
      projects: safe_read(Fleetms.FleetOps.Project, o),
      form: to_form(%{}, as: "record")
    )
  end

  @impl true
  def handle_event("filter", params, socket),
    do: {:noreply, assign(socket, filters: Map.take(params, ["q", "status"]))}

  def handle_event("edit", %{"id" => id}, socket) do
    invoice = Enum.find(socket.assigns.invoices, &(&1.id == id))

    values =
      if invoice do
        {name, number} = project_of(socket, invoice.breakdown_id, invoice.vehicle_id)

        %{
          "project_name" => invoice.project_name || name || "",
          "project_number" => invoice.project_number || number || ""
        }
      else
        %{}
      end

    {:noreply, assign(socket, editing: invoice, form_values: values)}
  end

  def handle_event("cancel", _, socket),
    do: {:noreply, assign(socket, editing: nil, form_values: %{})}

  # Picking a breakdown report or vehicle fills project name/number.
  def handle_event("autofill_project", %{"record" => params}, socket) do
    {name, number} = project_of(socket, params["breakdown_id"], params["vehicle_id"])

    values =
      socket.assigns.form_values
      |> Map.merge(Map.take(params, @fields))
      |> Map.put("project_name", name || params["project_name"] || "")
      |> Map.put("project_number", number || params["project_number"] || "")

    {:noreply, assign(socket, form_values: values)}
  end

  def handle_event("autofill_project", _, socket), do: {:noreply, socket}

  def handle_event("save", %{"record" => params}, socket) do
    o = opts(socket)
    params = clean(params, @fields)
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == params["vehicle_id"]))

    params =
      Map.put(
        params,
        "plate_number",
        params["plate_number"] || (socket.assigns.editing && socket.assigns.editing.plate_number) ||
          (vehicle && vehicle.license_plate)
      )

    {proj_name, proj_number} = project_of(socket, params["breakdown_id"], params["vehicle_id"])

    params =
      params
      |> Map.put("project_name", params["project_name"] || proj_name)
      |> Map.put("project_number", params["project_number"] || proj_number)

    result =
      if socket.assigns.editing do
        socket.assigns.editing |> Ash.Changeset.for_update(:update, params, o) |> Ash.update()
      else
        Invoice |> Ash.Changeset.for_create(:create, params, o) |> Ash.create()
      end

    case result do
      {:ok, saved} ->
        old =
          socket.assigns.editing &&
            %{
              "status" => to_string(socket.assigns.editing.status),
              "total" => to_string(socket.assigns.editing.total_amount)
            }

        Fleetms.Notifications.invoice_event(
          socket.assigns.tenant,
          socket.assigns.current_user,
          saved,
          if(socket.assigns.editing, do: :updated, else: :created),
          old
        )

        {:noreply,
         socket
         |> assign(editing: nil, form_values: %{})
         |> load()
         |> put_flash(:info, gettext("Saved successfully"))}

      {:error, e} ->
        {:noreply,
         socket |> assign(form_values: params) |> put_flash(:error, error_message(e, params))}
    end
  end

  def filtered(invoices, filters) do
    q = String.downcase(filters["q"] || "")

    Enum.filter(invoices, fn i ->
      (filters["status"] in [nil, ""] or to_string(i.status) == filters["status"]) and
        (q == "" or
           String.contains?(
             String.downcase(
               "#{i.invoice_number} #{i.plate_number} #{i.project_name} #{i.project_number}"
             ),
             q
           ))
    end)
  end

  def field_value(values, record, field) do
    if Map.has_key?(values || %{}, to_string(field)),
      do: (values || %{})[to_string(field)] || "",
      else: (record && Map.get(record, field)) || ""
  end

  # Project name/number from the linked breakdown first, else the vehicle.
  defp project_of(socket, breakdown_id, vehicle_id) do
    report = Enum.find(socket.assigns.reports, &(&1.id == breakdown_id))
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == vehicle_id))

    cond do
      report && (report.project_name || report.project) ->
        {report.project_name || report.project.name,
         report.project_number || (report.project && report.project.project_code)}

      vehicle && vehicle.project ->
        {vehicle.project.name, vehicle.project.project_code}

      true ->
        {nil, nil}
    end
  end

  def project_name_of(invoice) do
    invoice.project_name ||
      case invoice.breakdown do
        %Fleetms.VehicleIssues.Issue{project_name: name} -> name
        _ -> ""
      end
  end

  def project_number_of(invoice) do
    invoice.project_number ||
      case invoice.breakdown do
        %Fleetms.VehicleIssues.Issue{project_number: number} -> number
        _ -> ""
      end
  end
end

defmodule FleetmsWeb.FleetOpsLive.VehicleHistory do
  @moduledoc "Complete vehicle history (stage 3)."
  use FleetmsWeb, :live_view
  require Ash.Query
  import FleetmsWeb.FleetOpsLive.Stage3Helpers

  alias Fleetms.FleetOps.Invoice
  alias Fleetms.VehicleIssues.Issue
  alias Fleetms.VehicleMaintenance.WorkOrder
  alias Fleetms.VehicleManagement.Vehicle

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    o = opts(socket)

    vehicle =
      Vehicle
      |> Ash.Query.filter(id == ^id)
      |> Ash.read!(o)
      |> List.first()
      |> case do
        nil -> nil
        v -> Ash.load!(v, [:project, :city, :driver], o)
      end

    reports =
      Issue
      |> safe_read(o, [:workshop, :project])
      |> Enum.filter(&(&1.vehicle_id == id))
      |> Enum.sort_by(& &1.created_at, {:desc, DateTime})

    invoices =
      Invoice |> safe_read(o, [:workshop]) |> Enum.filter(&(&1.vehicle_id == id))

    work_orders =
      WorkOrder |> safe_read(o) |> Enum.filter(&(Map.get(&1, :vehicle_id) == id))

    {:ok,
     assign(socket,
       active_link: :fleet_vehicles,
       vehicle: vehicle,
       reports: reports,
       accidents: Enum.filter(reports, &(&1.fault_category == :Accident)),
       invoices: invoices,
       work_orders: work_orders,
       total_cost:
         Enum.reduce(
           invoices,
           Decimal.new(0),
           &Decimal.add(&2, &1.total_amount || Decimal.new(0))
         )
     )}
  rescue
    _ ->
      {:ok,
       assign(socket,
         active_link: :fleet_vehicles,
         vehicle: nil,
         reports: [],
         accidents: [],
         invoices: [],
         work_orders: [],
         total_cost: Decimal.new(0)
       )}
  end
end
