defmodule FleetmsWeb.FleetOpsLive.Reports do
  @moduledoc "Reports center: vehicles/breakdowns/invoices/workshops/expiries with filters, Excel (CSV) export and print/PDF view."
  use FleetmsWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       active_link: :reports,
       type: "vehicles",
       filters: %{"q" => "", "status" => "", "project" => "", "from" => "", "to" => ""}
     )
     |> load()}
  end

  defp load(socket) do
    {headers, rows} =
      Fleetms.Reports.data(
        socket.assigns.type,
        socket.assigns.tenant,
        socket.assigns.current_user,
        socket.assigns.filters
      )

    assign(socket, headers: headers, rows: rows)
  end

  @impl true
  def handle_event("filter", params, socket) do
    type =
      if params["type"] in Fleetms.Reports.types(), do: params["type"], else: socket.assigns.type

    {:noreply,
     socket
     |> assign(
       type: type,
       filters: %{
         "q" => params["q"] || "",
         "status" => params["status"] || "",
         "project" => params["project"] || "",
         "from" => params["from"] || "",
         "to" => params["to"] || ""
       }
     )
     |> load()}
  end

  def export_url(type, filters), do: export_path("/reports/export.csv", type, filters)
  def pdf_url(type, filters), do: export_path("/reports/export.pdf", type, filters)

  defp export_path(path, type, filters) do
    query =
      URI.encode_query(
        Map.merge(%{"type" => type}, Map.take(filters, ["q", "status", "project", "from", "to"]))
      )

    path <> "?" <> query
  end

  def type_label("vehicles"), do: gettext("Vehicles")
  def type_label("breakdowns"), do: gettext("Breakdown Reports")
  def type_label("invoices"), do: gettext("Invoices")
  def type_label("workshops"), do: gettext("Workshops")
  def type_label("expiries"), do: gettext("Document Expiries")
  def type_label("project_cost"), do: gettext("Maintenance Cost by Project")
  def type_label(_), do: gettext("Reports")
end
