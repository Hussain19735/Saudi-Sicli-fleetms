defmodule FleetmsWeb.ReportExportController do
  @moduledoc "CSV (Excel-compatible, Arabic BOM) report export + vehicle import template."
  use FleetmsWeb, :controller

  def export(conn, params) do
    user = conn.assigns[:current_user]
    tenant = get_session(conn, :tenant)

    if user && tenant do
      type = params["type"] || "vehicles"
      {headers, rows} = Fleetms.Reports.data(type, tenant, user, params)
      csv = Fleetms.Reports.to_csv(headers, rows)

      conn
      |> put_resp_content_type("text/csv; charset=utf-8")
      |> put_resp_header("content-disposition", ~s(attachment; filename="saudi-sicli-#{type}.csv"))
      |> send_resp(200, csv)
    else
      redirect(conn, to: "/sign-in")
    end
  end

  def template(conn, _params) do
    if conn.assigns[:current_user] do
      conn
      |> put_resp_content_type("text/csv; charset=utf-8")
      |> put_resp_header("content-disposition", ~s(attachment; filename="vehicle-import-template.csv"))
      |> send_resp(200, Fleetms.VehicleImport.template_csv())
    else
      redirect(conn, to: "/sign-in")
    end
  end
end
