defmodule Fleetms.Reports do
  @moduledoc """
  Report datasets (vehicles / breakdowns / invoices / workshops / expiries)
  as {headers, rows} from tenant SQL with optional status/search filters.
  Used by the reports page, CSV/Excel export and print view.
  """

  @types ~w(vehicles breakdowns invoices workshops expiries project_cost)

  def types, do: @types

  def data(type, tenant, actor, filters \\ %{})

  def data(type, tenant, actor, filters) when type in @types do
    schema = to_string(tenant)
    q = filters["q"] || ""
    status = filters["status"] || ""

    {headers, sql, params} = spec(type, actor, filters)
    rows = query(schema, sql, params)

    rows =
      Enum.filter(rows, fn row ->
        (status == "" or Enum.any?(row, &(to_string(&1) == status))) and
          (q == "" or
             Enum.any?(row, &String.contains?(String.downcase(to_string(&1)), String.downcase(q))))
      end)

    {headers, Enum.take(rows, 5000)}
  end

  def data(_, _, _, _), do: {[], []}

  defp spec("vehicles", _actor, _filters) do
    {[
       "Vehicle Number",
       "Plate",
       "Manufacturer",
       "Model",
       "Year",
       "Status",
       "Project",
       "City",
       "Driver",
       "Odometer",
       "Insurance Expiry",
       "Registration Expiry",
       "Inspection Expiry"
     ],
     """
     SELECT v.vehicle_number, v.license_plate, v.manufacturer, v.model_code, v.year, v.status,
            p.name, c.name_ar, d.name, v.mileage, v.insurance_expiry_date,
            v.registration_expiry_date, v.inspection_expiry_date
     FROM vehicles v
     LEFT JOIN projects p ON p.id = v.project_id
     LEFT JOIN cities c ON c.id = v.city_id
     LEFT JOIN drivers d ON d.id = v.driver_id
     ORDER BY v.vehicle_number
     """, []}
  end

  defp spec("breakdowns", actor, _filters) do
    own? = not Fleetms.Accounts.Roles.maintenance_team?(actor && actor.roles)
    filter = if own?, do: "WHERE i.reported_by_id = $1", else: ""
    params = if own?, do: [actor.id], else: []

    {[
       "Report ID",
       "Date",
       "Vehicle",
       "Plate",
       "Project Name",
       "Project Number",
       "City",
       "Fault Category",
       "Priority",
       "Drivable",
       "Tow Truck Required?",
       "Status",
       "Workshop",
       "Maintenance Cost"
     ],
     """
     SELECT i.issue_number, i.created_at::date, v.vehicle_number, i.plate_number,
            coalesce(i.project_name, p.name), coalesce(i.project_number, p.project_code),
            c.name_ar, i.fault_category, i.priority,
            CASE WHEN i.is_drivable THEN 'Yes' ELSE 'No' END,
            CASE WHEN i.tow_truck_required THEN 'Yes' ELSE 'No' END,
            i.status, w.name, i.maintenance_cost
     FROM issues i
     LEFT JOIN vehicles v ON v.id = i.vehicle_id
     LEFT JOIN projects p ON p.id = i.project_id
     LEFT JOIN cities c ON c.id = i.city_id
     LEFT JOIN workshops w ON w.id = i.workshop_id
     #{filter}
     ORDER BY i.created_at DESC
     """, params}
  end

  defp spec("invoices", _actor, _filters) do
    {[
       "Invoice Number",
       "Date",
       "Vehicle",
       "Plate",
       "Project Name",
       "Project Number",
       "Workshop",
       "Amount",
       "VAT",
       "Total",
       "Status",
       "Payment Date"
     ],
     """
     SELECT inv.invoice_number, inv.invoice_date, v.vehicle_number, inv.plate_number,
            coalesce(inv.project_name, i.project_name, p.name),
            coalesce(inv.project_number, i.project_number, p.project_code),
            w.name, inv.amount, inv.vat, inv.total_amount, inv.status, inv.payment_date
     FROM invoices inv
     LEFT JOIN vehicles v ON v.id = inv.vehicle_id
     LEFT JOIN issues i ON i.id = inv.breakdown_id
     LEFT JOIN projects p ON p.id = coalesce(i.project_id, v.project_id)
     LEFT JOIN workshops w ON w.id = inv.workshop_id
     ORDER BY inv.invoice_date DESC NULLS LAST
     """, []}
  end

  defp spec("workshops", _actor, _filters) do
    {[
       "Workshop",
       "City",
       "Contact",
       "Phone",
       "Email",
       "Open Repairs",
       "Completed Repairs",
       "Total Cost"
     ],
     """
     SELECT w.name, c.name_ar, w.contact_person, w.phone, w.email,
            count(i.id) FILTER (WHERE i.status NOT IN ('Closed','Cancelled','Resolved')),
            count(i.id) FILTER (WHERE i.status IN ('Closed','Resolved')),
            coalesce((SELECT sum(total_amount) FROM invoices WHERE workshop_id = w.id), 0)
     FROM workshops w
     LEFT JOIN cities c ON c.id = w.city_id
     LEFT JOIN issues i ON i.workshop_id = w.id
     GROUP BY w.id, w.name, c.name_ar, w.contact_person, w.phone, w.email
     ORDER BY w.name
     """, []}
  end

  defp spec("expiries", _actor, _filters) do
    {["Vehicle Number", "Plate", "Project", "City", "Document", "Expiry Date", "Days Remaining"],
     """
     SELECT vehicle_number, license_plate, project_name, city_name, document, expiry,
            (expiry - CURRENT_DATE)
     FROM (
       SELECT v.vehicle_number, v.license_plate, p.name AS project_name, c.name_ar AS city_name,
              'Registration' AS document, v.registration_expiry_date AS expiry
       FROM vehicles v LEFT JOIN projects p ON p.id=v.project_id LEFT JOIN cities c ON c.id=v.city_id
       UNION ALL
       SELECT v.vehicle_number, v.license_plate, p.name, c.name_ar, 'Insurance', v.insurance_expiry_date
       FROM vehicles v LEFT JOIN projects p ON p.id=v.project_id LEFT JOIN cities c ON c.id=v.city_id
       UNION ALL
       SELECT v.vehicle_number, v.license_plate, p.name, c.name_ar, 'Inspection', v.inspection_expiry_date
       FROM vehicles v LEFT JOIN projects p ON p.id=v.project_id LEFT JOIN cities c ON c.id=v.city_id
     ) e
     WHERE expiry IS NOT NULL AND expiry <= CURRENT_DATE + 90
     ORDER BY expiry
     """, []}
  end

  # Maintenance cost by project: totals, vehicle/report counts, average per
  # vehicle, plus per-vehicle breakdown rows. Optional project + period filters.
  defp spec("project_cost", _actor, filters) do
    project = filters["project"] || ""
    from = filters["from"] || ""
    to = filters["to"] || ""

    {[
       "Project Number",
       "Project Name",
       "Vehicles",
       "Breakdown Reports",
       "Total Maintenance Cost",
       "Average Cost per Vehicle",
       "Vehicle",
       "Plate",
       "Workshop",
       "Fault Category",
       "Vehicle Cost"
     ],
     """
     SELECT coalesce(p.project_code, i.project_number, '—'),
            coalesce(p.name, i.project_name, '—'),
            (SELECT count(*) FROM vehicles v2 WHERE v2.project_id = p.id),
            count(i.id),
            coalesce(sum(i.maintenance_cost), 0),
            CASE WHEN (SELECT count(*) FROM vehicles v3 WHERE v3.project_id = p.id) > 0
                 THEN coalesce(sum(i.maintenance_cost),0) / (SELECT count(*) FROM vehicles v3 WHERE v3.project_id = p.id)
                 ELSE 0 END,
            v.vehicle_number, v.license_plate, w.name, i.fault_category,
            coalesce(sum(i.maintenance_cost), 0)
     FROM issues i
     LEFT JOIN projects p ON p.id = i.project_id
     LEFT JOIN vehicles v ON v.id = i.vehicle_id
     LEFT JOIN workshops w ON w.id = i.workshop_id
     WHERE ($1 = '' OR coalesce(p.project_code, i.project_number) = $1 OR coalesce(p.name, i.project_name) ILIKE '%' || $1 || '%')
       AND ($2 = '' OR i.created_at::date >= $2::date)
       AND ($3 = '' OR i.created_at::date <= $3::date)
     GROUP BY p.id, p.project_code, p.name, i.project_number, i.project_name,
              v.vehicle_number, v.license_plate, w.name, i.fault_category
     ORDER BY 5 DESC
     """, [project, from, to]}
  end

  defp query(schema, sql, params) do
    sql =
      String.replace(
        sql,
        ~r/\b(vehicles|issues|invoices|projects|cities|workshops|drivers)\b/,
        "\"#{schema}\".\\1"
      )

    case Ecto.Adapters.SQL.query(Fleetms.Repo, sql, params, timeout: 15_000) do
      {:ok, %{rows: rows}} -> rows
      _ -> []
    end
  end

  @doc "CSV with UTF-8 BOM so Excel opens Arabic correctly."
  def to_csv(headers, rows) do
    lines =
      [headers | rows]
      |> Enum.map(fn row -> Enum.map_join(row, ",", &csv_cell/1) end)
      |> Enum.join("\r\n")

    "\uFEFF" <> lines <> "\r\n"
  end

  defp csv_cell(nil), do: ""

  defp csv_cell(value) do
    s = to_string(value)

    if String.contains?(s, [",", "\"", "\n"]),
      do: "\"" <> String.replace(s, "\"", "\"\"") <> "\"",
      else: s
  end
end
