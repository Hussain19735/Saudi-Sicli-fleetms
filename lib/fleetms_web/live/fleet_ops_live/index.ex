defmodule FleetmsWeb.FleetOpsLive.Index do
  @moduledoc """
  Stage 2 CRUD screens for Cities, Projects and Drivers (Saudi Sicli).
  One LiveView, three resources, role-gated server-side by Ash policies.
  """
  use FleetmsWeb, :live_view

  alias Fleetms.FleetOps.{City, Driver, Project}
  alias Fleetms.VehicleManagement.Vehicle

  @configs %{
    cities: %{
      resource: City,
      title: "Cities",
      fields: [
        {:name_ar, "City name (Arabic)", :text},
        {:name_en, "City name (English)", :text},
        {:code, "Code", :text}
      ],
      columns: [:name_ar, :name_en, :code]
    },
    projects: %{
      resource: Project,
      title: "Projects",
      fields: [
        {:project_code, "Project ID", :text},
        {:name, "Project Name", :text},
        {:city_id, "City", :city},
        {:contact_person, "Contact Person", :text},
        {:email, "Email", :email},
        {:mobile, "Mobile Number", :text},
        {:status, "Status", :project_status}
      ],
      columns: [:project_code, :name, :city, :contact_person, :mobile, :status]
    },
    drivers: %{
      resource: Driver,
      title: "Drivers",
      fields: [
        {:name, "Driver Name", :text},
        {:employee_number, "Employee Number", :text},
        {:mobile, "Mobile Number", :text},
        {:city_id, "City", :city},
        {:project_id, "Project", :project},
        {:vehicle_id, "Assigned Vehicle", :vehicle}
      ],
      columns: [:name, :employee_number, :mobile, :city, :project, :vehicle]
    }
  }

  def config(kind), do: @configs[kind]

  @impl true
  def mount(_params, _session, socket) do
    kind = socket.assigns.live_action

    {:ok,
     socket
     |> assign(
       kind: kind,
       active_link: kind,
       editing: nil,
       search: "",
       form_values: %{},
       import_preview: nil,
       import_result: nil
     )
     |> allow_upload(:import_file,
       accept: ~w(.csv .xlsx),
       max_entries: 1,
       max_file_size: 10_000_000
     )
     |> load()}
  end

  defp load(socket) do
    %{tenant: tenant, current_user: actor, kind: kind} = socket.assigns
    cfg = config(kind)
    opts = [tenant: tenant, actor: actor]

    records =
      cfg.resource
      |> Ash.Query.limit(100)
      |> Ash.read!(opts)
      |> Ash.load!([:city, :project, :vehicle] |> Enum.filter(&(&1 in loadable(kind))), opts)

    socket
    |> assign(
      records: records,
      cities: safe_read(City, opts),
      projects: safe_read(Project, opts),
      vehicles: safe_read(Vehicle, opts),
      form: to_form(%{}, as: "record"),
      import_form: to_form(%{}, as: "import"),
      can_import?:
        kind in [:drivers, :projects] and
          Fleetms.Accounts.Roles.maintenance_team?(actor && actor.roles)
    )
  end

  defp loadable(:projects), do: [:city]
  defp loadable(:drivers), do: [:city, :project, :vehicle]
  defp loadable(_), do: []

  defp safe_read(resource, opts) do
    resource |> Ash.Query.limit(100) |> Ash.read!(opts)
  rescue
    _ -> []
  end

  @impl true
  def handle_event("search", %{"q" => q}, socket), do: {:noreply, assign(socket, search: q)}

  def handle_event("edit", %{"id" => id}, socket) do
    record = Enum.find(socket.assigns.records, &(&1.id == id))
    {:noreply, assign(socket, editing: record, form_values: %{})}
  end

  def handle_event("cancel", _, socket),
    do: {:noreply, assign(socket, editing: nil, form_values: %{})}

  def handle_event("save", %{"record" => params}, socket) do
    %{tenant: tenant, current_user: actor, kind: kind, editing: editing} = socket.assigns
    cfg = config(kind)
    params = clean(params, cfg)

    result =
      if editing do
        editing
        |> Ash.Changeset.for_update(:update, params, tenant: tenant, actor: actor)
        |> Ash.update()
      else
        cfg.resource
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
    if socket.assigns.can_import? do
      result =
        consume_uploaded_entries(socket, :import_file, fn %{path: path}, entry ->
          {:ok, import_module(socket.assigns.kind).parse(entry.client_name, File.read!(path))}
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
    else
      {:noreply, put_flash(socket, :error, gettext("You do not have permission to import"))}
    end
  end

  def handle_event("confirm_import", _params, socket) do
    %{tenant: tenant, current_user: actor, import_preview: rows} = socket.assigns

    cond do
      not socket.assigns.can_import? ->
        {:noreply, put_flash(socket, :error, gettext("You do not have permission to import"))}

      rows ->
        opts = [tenant: tenant, actor: actor]

        # Vehicle lookup must cover the whole register (1,600+), not the
        # 100 shown in the form dropdown, or late vehicles never link.
        lookups =
          case socket.assigns.kind do
            :projects ->
              %{cities: socket.assigns.cities}

            _ ->
              # Vehicle lookup must cover the whole register (1,600+), not the
              # 100 shown in the form dropdown, or late vehicles never link.
              vehicles =
                Vehicle
                |> Ash.Query.select([:id, :vehicle_number, :license_plate, :name])
                |> Ash.read!(opts)

              %{
                cities: socket.assigns.cities,
                projects: socket.assigns.projects,
                vehicles: vehicles
              }
          end

        result = import_module(socket.assigns.kind).import_rows(rows, tenant, actor, lookups)

        {:noreply,
         socket
         |> assign(import_preview: nil, import_result: result)
         |> load()
         |> put_flash(:info, gettext("Import finished"))}

      true ->
        {:noreply, socket}
    end
  end

  def handle_event("import_csv", %{"import" => %{"csv" => csv}}, socket) do
    if socket.assigns.can_import? do
      case import_module(socket.assigns.kind).parse("import.csv", csv || "") do
        {:ok, rows} ->
          socket = assign(socket, import_preview: rows)
          handle_event("confirm_import", %{}, socket)

        {:error, msg} ->
          {:noreply,
           socket
           |> assign(import_result: %{created: 0, errors: [msg]})
           |> put_flash(:error, msg)}
      end
    else
      {:noreply, put_flash(socket, :error, gettext("You do not have permission to import"))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    %{tenant: tenant, current_user: actor} = socket.assigns
    record = Enum.find(socket.assigns.records, &(&1.id == id))

    case record && Ash.destroy(record, tenant: tenant, actor: actor) do
      :ok -> {:noreply, socket |> load() |> put_flash(:info, gettext("Deleted"))}
      {:ok, _} -> {:noreply, socket |> load() |> put_flash(:info, gettext("Deleted"))}
      _ -> {:noreply, put_flash(socket, :error, gettext("You do not have permission to delete"))}
    end
  end

  defp import_module(:projects), do: Fleetms.ProjectImport
  defp import_module(_), do: Fleetms.DriverImport

  defp clean(params, cfg) do
    allowed = Enum.map(cfg.fields, fn {f, _, _} -> Atom.to_string(f) end)

    params
    |> Map.take(allowed)
    |> Map.new(fn {k, v} -> {k, if(v == "", do: nil, else: v)} end)
  end

  def filtered(records, ""), do: records

  def filtered(records, q) do
    q = q |> to_string() |> String.trim() |> String.downcase()

    if q == "" do
      records
    else
      Enum.filter(records, fn r ->
        haystack =
          [
            r |> Map.from_struct() |> Map.values(),
            [cell(r, :city), cell(r, :project), cell(r, :vehicle)]
          ]
          |> List.flatten()
          |> Enum.map(fn
            v when is_binary(v) -> v
            v when is_atom(v) or is_number(v) -> to_string(v)
            _ -> ""
          end)
          |> Enum.join(" ")
          |> String.downcase()

        String.contains?(haystack, q)
      end)
    end
  end

  @column_labels %{
    name_ar: "City name (Arabic)",
    name_en: "City name (English)",
    code: "Code",
    project_code: "Project ID",
    name: "Name",
    city: "City",
    contact_person: "Contact Person",
    mobile: "Mobile Number",
    status: "Status",
    employee_number: "Employee Number",
    project: "Project",
    vehicle: "Assigned Vehicle"
  }
  def column_label(col),
    do:
      Map.get(
        @column_labels,
        col,
        col |> to_string() |> String.replace("_", " ") |> String.capitalize()
      )

  def cell(record, :city), do: rel_name(record, :city, :name_ar)
  def cell(record, :project), do: rel_name(record, :project, :name)

  def cell(record, :vehicle) do
    case Map.get(record, :vehicle) do
      %Fleetms.VehicleManagement.Vehicle{} = v ->
        v.vehicle_number || v.license_plate || v.name

      _ ->
        nil
    end
  end

  def cell(record, field), do: Map.get(record, field)

  # Relationships may be absent (City has no :city) or %Ash.NotLoaded{};
  # direct record.city access crashed cities search with KeyError.
  defp rel_name(record, rel, field) do
    case Map.get(record, rel) do
      %_{} = struct -> Map.get(struct, field)
      _ -> nil
    end
  end

  def field_value(values, record, field) do
    if Map.has_key?(values || %{}, to_string(field)),
      do: (values || %{})[to_string(field)] || "",
      else: (record && Map.get(record, field)) || ""
  end
end
