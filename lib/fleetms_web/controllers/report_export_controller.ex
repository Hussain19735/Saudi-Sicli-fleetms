defmodule FleetmsWeb.ReportExportController do
  @moduledoc "Report exports: Excel-compatible CSV, server-generated PDF, vehicle import template."
  use FleetmsWeb, :controller

  def export(conn, params) do
    user = conn.assigns[:current_user]
    tenant = get_session(conn, :tenant) || (user && "fleetms_org_#{user.organization_id}")

    if user && tenant do
      type = params["type"] || "vehicles"
      {headers, rows} = Fleetms.Reports.data(type, tenant, user, params)
      csv = Fleetms.Reports.to_csv(headers, rows)

      conn
      |> put_resp_content_type("text/csv; charset=utf-8")
      |> put_resp_header(
        "content-disposition",
        ~s(attachment; filename="saudi-sicli-#{type}.csv")
      )
      |> send_resp(200, csv)
    else
      redirect(conn, to: "/sign-in")
    end
  end

  def pdf(conn, params) do
    user = conn.assigns[:current_user]
    tenant = get_session(conn, :tenant) || (user && "fleetms_org_#{user.organization_id}")

    if user && tenant do
      type = if params["type"] in Fleetms.Reports.types(), do: params["type"], else: "vehicles"
      {headers, rows} = Fleetms.Reports.data(type, tenant, user, params)
      locale = conn.assigns[:locale] || "ar"
      Gettext.put_locale(FleetmsWeb.Gettext, locale)

      title =
        Gettext.gettext(FleetmsWeb.Gettext, "Reports") <>
          " — " <> FleetmsWeb.FleetOpsLive.Reports.type_label(type)

      translated_headers = Enum.map(headers, &Gettext.gettext(FleetmsWeb.Gettext, &1))

      subtitle =
        "Saudi Sicli — " <>
          Calendar.strftime(DateTime.utc_now(), "%Y-%m-%d") <>
          " — " <>
          Integer.to_string(length(rows)) <> " " <> Gettext.gettext(FleetmsWeb.Gettext, "records")

      pdf =
        Fleetms.Reports.Pdf.build(title, translated_headers, rows,
          rtl: locale == "ar",
          subtitle: subtitle
        )

      conn
      |> put_resp_content_type("application/pdf")
      |> put_resp_header(
        "content-disposition",
        ~s(inline; filename="saudi-sicli-#{type}.pdf")
      )
      |> send_resp(200, pdf)
    else
      redirect(conn, to: "/sign-in")
    end
  end

  def template(conn, _params),
    do: send_template(conn, "vehicle", Fleetms.VehicleImport.template_csv())

  def breakdown_template(conn, _params),
    do: send_template(conn, "breakdown", Fleetms.BreakdownImport.template_csv())

  def driver_template(conn, _params),
    do: send_template(conn, "driver", Fleetms.DriverImport.template_csv())

  def project_template(conn, _params),
    do: send_template(conn, "project", Fleetms.ProjectImport.template_csv())

  defp send_template(conn, name, csv) do
    if conn.assigns[:current_user] do
      conn
      |> put_resp_content_type("text/csv; charset=utf-8")
      |> put_resp_header(
        "content-disposition",
        ~s(attachment; filename="#{name}-import-template.csv")
      )
      |> send_resp(200, csv)
    else
      redirect(conn, to: "/sign-in")
    end
  end
end
