defmodule FleetmsWeb.FleetOpsLive.Stage3Helpers do
  @moduledoc false
  def opts(socket), do: [tenant: socket.assigns.tenant, actor: socket.assigns.current_user]

  def safe_read(resource, opts, load \\ []) do
    resource |> Ash.read!(opts) |> Ash.load!(load, opts)
  rescue
    _ -> []
  end

  def clean(params, allowed) do
    params
    |> Map.take(allowed)
    |> Map.new(fn {k, v} -> {k, if(v == "", do: nil, else: v)} end)
  end

  def error_message(error) do
    msg = Exception.message(error)
    if String.contains?(msg, "Forbidden"), do: "You do not have permission", else: msg
  rescue
    _ -> "Could not save"
  end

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
             reported_by_contact authority replacement_vehicle_required vehicle_id
             project_id city_id driver_id workshop_id)

  def statuses, do: Fleetms.Enums.breakdown_statuses()
  def categories, do: Fleetms.Enums.fault_categories()

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(active_link: :breakdowns, editing: nil, filters: %{"q" => "", "status" => ""})
     |> allow_upload(:photos,
       accept: ~w(.jpg .jpeg .png .webp),
       max_entries: 5,
       max_file_size: 2_000_000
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
      form: to_form(%{}, as: "report")
    )
  end

  @impl true
  def handle_event("filter", params, socket),
    do: {:noreply, assign(socket, filters: Map.take(params, ["q", "status", "vehicle_id"]))}

  def handle_event("vehicle_selected", %{"report" => %{"vehicle_id" => vid}}, socket) do
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == vid))
    {:noreply, assign(socket, selected_vehicle: vehicle)}
  end

  def handle_event("vehicle_selected", _, socket), do: {:noreply, socket}

  def handle_event("edit", %{"id" => id}, socket) do
    {:noreply, assign(socket, editing: Enum.find(socket.assigns.reports, &(&1.id == id)))}
  end

  def handle_event("cancel", _, socket), do: {:noreply, assign(socket, editing: nil)}

  def handle_event("validate", _params, socket), do: {:noreply, socket}

  def handle_event("save", %{"report" => params}, socket) do
    o = opts(socket)
    params = clean(params, @fields)
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == params["vehicle_id"]))

    params =
      params
      |> Map.put_new("plate_number", vehicle && vehicle.license_plate)
      |> Map.put("date_reported", DateTime.utc_now() |> DateTime.truncate(:second))
      |> Map.put("photo_urls", consume_photos(socket))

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
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(editing: nil)
         |> load()
         |> put_flash(:info, gettext("Saved successfully"))}

      {:error, error} ->
        {:noreply, put_flash(socket, :error, error_message(error))}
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
      {:ok, _} -> {:noreply, socket |> load() |> put_flash(:info, gettext("Status updated"))}
      _ -> {:noreply, put_flash(socket, :error, gettext("You do not have permission"))}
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
             String.downcase("#{r.issue_number} #{r.title} #{r.plate_number} #{r.description}"),
             q
           ))
    end)
  end

  def field_value(nil, _), do: ""
  def field_value(record, field), do: Map.get(record, field) || ""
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
    {:ok, socket |> assign(active_link: :workshops, editing: nil, search: "") |> load()}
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
    do: {:noreply, assign(socket, editing: Enum.find(socket.assigns.workshops, &(&1.id == id)))}

  def handle_event("cancel", _, socket), do: {:noreply, assign(socket, editing: nil)}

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
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(editing: nil)
         |> load()
         |> put_flash(:info, gettext("Saved successfully"))}

      {:error, e} ->
        {:noreply, put_flash(socket, :error, error_message(e))}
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

  def field_value(nil, _), do: ""
  def field_value(record, field), do: Map.get(record, field) || ""
end

defmodule FleetmsWeb.FleetOpsLive.Invoices do
  @moduledoc "Invoice tracking (stage 3). Maintenance/Admin only (Ash policies)."
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage3Helpers

  alias Fleetms.FleetOps.{Invoice, Workshop}
  alias Fleetms.VehicleIssues.Issue
  alias Fleetms.VehicleManagement.Vehicle

  @fields ~w(invoice_number plate_number invoice_date amount vat status attachment_url
             payment_date notes vehicle_id workshop_id breakdown_id)

  def statuses, do: Fleetms.Enums.invoice_statuses()

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(active_link: :invoices, editing: nil, filters: %{"q" => "", "status" => ""})
     |> load()}
  end

  defp load(socket) do
    o = opts(socket)

    assign(socket,
      invoices: safe_read(Invoice, o, [:vehicle, :workshop, :breakdown]),
      vehicles: safe_read(Vehicle, o),
      workshops: safe_read(Workshop, o),
      reports: safe_read(Issue, o),
      form: to_form(%{}, as: "record")
    )
  end

  @impl true
  def handle_event("filter", params, socket),
    do: {:noreply, assign(socket, filters: Map.take(params, ["q", "status"]))}

  def handle_event("edit", %{"id" => id}, socket),
    do: {:noreply, assign(socket, editing: Enum.find(socket.assigns.invoices, &(&1.id == id)))}

  def handle_event("cancel", _, socket), do: {:noreply, assign(socket, editing: nil)}

  def handle_event("save", %{"record" => params}, socket) do
    o = opts(socket)
    params = clean(params, @fields)
    vehicle = Enum.find(socket.assigns.vehicles, &(&1.id == params["vehicle_id"]))
    params = Map.put_new(params, "plate_number", vehicle && vehicle.license_plate)

    result =
      if socket.assigns.editing do
        socket.assigns.editing |> Ash.Changeset.for_update(:update, params, o) |> Ash.update()
      else
        Invoice |> Ash.Changeset.for_create(:create, params, o) |> Ash.create()
      end

    case result do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(editing: nil)
         |> load()
         |> put_flash(:info, gettext("Saved successfully"))}

      {:error, e} ->
        {:noreply, put_flash(socket, :error, error_message(e))}
    end
  end

  def filtered(invoices, filters) do
    q = String.downcase(filters["q"] || "")

    Enum.filter(invoices, fn i ->
      (filters["status"] in [nil, ""] or to_string(i.status) == filters["status"]) and
        (q == "" or String.contains?(String.downcase("#{i.invoice_number} #{i.plate_number}"), q))
    end)
  end

  def field_value(nil, _), do: ""
  def field_value(record, field), do: Map.get(record, field) || ""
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
      |> safe_read(o, [:workshop])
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
