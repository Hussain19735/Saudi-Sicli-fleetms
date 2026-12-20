defmodule Fleetms.Dashboard.KpiStats do
  @moduledoc """
  Saudi Sicli dashboard KPIs computed with SQL aggregates in the tenant
  schema (performance hardening): counts/sums/group-bys run in PostgreSQL
  with the performance indexes instead of loading every row into Elixir.
  Employees only see their own reports; maintenance/admin see all.
  Lists are capped at 50 rows.
  """

  @closed ["Closed", "Cancelled", "Resolved"]

  def get(tenant, actor) do
    own_key =
      if Fleetms.Accounts.Roles.maintenance_team?(actor && actor.roles),
        do: :all,
        else: actor && actor.id

    key = {__MODULE__, to_string(tenant), own_key}
    now = System.monotonic_time(:second)

    case :persistent_term.get(key, nil) do
      {at, value} when now - at < 20 ->
        value

      _ ->
        value = compute(tenant, actor)
        :persistent_term.put(key, {now, value})
        value
    end
  end

  defp compute(tenant, actor) do
    schema = to_string(tenant)
    own? = not Fleetms.Accounts.Roles.maintenance_team?(actor && actor.roles)
    issue_filter = if own?, do: "WHERE reported_by_id = $1", else: ""
    issue_params = if own?, do: [actor.id], else: []

    %{
      total_vehicles: scalar(schema, "SELECT count(*) FROM vehicles"),
      fire_trucks: scalar(schema, "SELECT count(*) FROM vehicles WHERE type='Fire Truck'"),
      active_vehicles: scalar(schema, "SELECT count(*) FROM vehicles WHERE status='Active'"),
      under_maintenance:
        scalar(schema, "SELECT count(*) FROM vehicles WHERE status='Maintenance'"),
      open_reports:
        scalar(
          schema,
          "SELECT count(*) FROM issues #{join_filter(issue_filter, "status <> ALL($#{length(issue_params) + 1})")}",
          issue_params ++ [@closed]
        ),
      total_maintenance_cost: maintenance_total(schema, issue_filter, issue_params),
      pending_invoices:
        scalar(
          schema,
          "SELECT count(*) FROM invoices WHERE status IN ('Pending','Under Review')"
        ),
      new_reports:
        issue_list(
          schema,
          issue_filter,
          issue_params,
          "status NOT IN ('Closed','Cancelled','Resolved')"
        ),
      high_priority:
        issue_list(
          schema,
          issue_filter,
          issue_params,
          "priority='High' AND status NOT IN ('Closed','Cancelled','Resolved')"
        ),
      waiting_parts: issue_list(schema, issue_filter, issue_params, "status='Waiting for Parts'"),
      waiting_insurance:
        issue_list(schema, issue_filter, issue_params, "status='Waiting for Insurance Approval'"),
      ready_for_collection:
        issue_list(
          schema,
          issue_filter,
          issue_params,
          "status IN ('Ready for Collection','Resolved')"
        ),
      expiring_registration: expiring(schema, "registration_expiry_date"),
      expiring_insurance: expiring(schema, "insurance_expiry_date"),
      expiring_inspection: expiring(schema, "inspection_expiry_date"),
      monthly_cost: monthly_cost(schema),
      reports_by_status:
        pairs(
          schema,
          "SELECT coalesce(status,'Open'), count(*) FROM issues #{issue_filter} GROUP BY 1 ORDER BY 2 DESC",
          issue_params
        ),
      reports_by_category:
        pairs(
          schema,
          "SELECT coalesce(fault_category,'Other'), count(*) FROM issues #{issue_filter} GROUP BY 1 ORDER BY 2 DESC",
          issue_params
        ),
      vehicles_by_project:
        pairs(schema, """
        SELECT coalesce(p.name,'—'), count(*) FROM vehicles v
        LEFT JOIN projects p ON p.id = v.project_id GROUP BY 1 ORDER BY 2 DESC
        """),
      vehicles_by_city:
        pairs(schema, """
        SELECT coalesce(c.name_ar,'—'), count(*) FROM vehicles v
        LEFT JOIN cities c ON c.id = v.city_id GROUP BY 1 ORDER BY 2 DESC
        """),
      workshop_performance: workshop_performance(schema)
    }
  rescue
    _ -> empty()
  end

  defp empty do
    %{
      total_vehicles: 0,
      fire_trucks: 0,
      active_vehicles: 0,
      under_maintenance: 0,
      open_reports: 0,
      total_maintenance_cost: Decimal.new(0),
      pending_invoices: 0,
      new_reports: [],
      high_priority: [],
      waiting_parts: [],
      waiting_insurance: [],
      ready_for_collection: [],
      expiring_registration: [],
      expiring_insurance: [],
      expiring_inspection: [],
      monthly_cost: [],
      reports_by_status: [],
      reports_by_category: [],
      vehicles_by_project: [],
      vehicles_by_city: [],
      workshop_performance: []
    }
  end

  defp join_filter("", cond), do: "WHERE #{cond}"
  defp join_filter(filter, cond), do: "#{filter} AND #{cond}"

  defp query(schema, sql, params \\ []) do
    sql =
      String.replace(
        sql,
        ~r/\b(vehicles|issues|invoices|projects|cities|workshops|work_orders)\b/,
        "\"#{schema}\".\\1"
      )

    case Ecto.Adapters.SQL.query(Fleetms.Repo, sql, params, timeout: 10_000) do
      {:ok, %{rows: rows}} -> rows
      _ -> []
    end
  end

  defp scalar(schema, sql, params \\ []) do
    case query(schema, sql, params) do
      [[n]] -> n || 0
      _ -> 0
    end
  end

  defp pairs(schema, sql, params \\ []) do
    Enum.map(query(schema, sql, params), fn [k, v] -> {to_string(k), v} end)
  end

  defp issue_list(schema, filter, params, cond) do
    sql =
      "SELECT id::text, issue_number, title, status FROM issues " <>
        join_filter(filter, cond) <> " ORDER BY created_at DESC LIMIT 10"

    Enum.map(query(schema, sql, params), fn [id, num, title, status] ->
      %{id: id, issue_number: num, title: title, status: status}
    end)
  end

  defp expiring(schema, field) do
    sql = """
    SELECT id::text, vehicle_number, license_plate, name, #{field} FROM vehicles
    WHERE #{field} IS NOT NULL AND #{field} <= CURRENT_DATE + 30
    ORDER BY #{field} LIMIT 5
    """

    Enum.map(query(schema, sql), fn [id, num, plate, name, date] ->
      %{id: id, vehicle_number: num, license_plate: plate, name: name}
      |> Map.put(String.to_atom(field), date)
    end)
  end

  defp maintenance_total(schema, filter, params) do
    invoice_total = scalar(schema, "SELECT coalesce(sum(total_amount),0) FROM invoices")

    if Decimal.compare(to_decimal(invoice_total), 0) == :gt do
      to_decimal(invoice_total)
    else
      breakdown =
        scalar(schema, "SELECT coalesce(sum(maintenance_cost),0) FROM issues #{filter}", params)

      to_decimal(breakdown)
    end
  end

  defp monthly_cost(schema) do
    rows =
      query(schema, """
      SELECT to_char(coalesce(invoice_date, created_at::date), 'YYYY-MM'), sum(total_amount)
      FROM invoices GROUP BY 1 ORDER BY 1 DESC LIMIT 6
      """)

    rows
    |> Enum.map(fn [m, v] -> {m, to_decimal(v)} end)
    |> Enum.reverse()
  end

  defp workshop_performance(schema) do
    query(schema, """
    SELECT w.name, count(DISTINCT i.id), coalesce(sum(inv.total_amount),0)
    FROM workshops w
    LEFT JOIN issues i ON i.workshop_id = w.id
    LEFT JOIN invoices inv ON inv.workshop_id = w.id
    GROUP BY w.name ORDER BY 2 DESC LIMIT 10
    """)
    |> Enum.map(fn [name, count, cost] -> {name, count, to_decimal(cost)} end)
  end

  @doc "Bar width percentage for simple CSS charts."
  def bar_pct(_value, max) when max in [0, nil], do: 0

  def bar_pct(value, max) do
    v = value |> to_decimal() |> Decimal.to_float()
    m = max |> to_decimal() |> Decimal.to_float()
    if m == 0, do: 0, else: Float.round(v / m * 100, 1)
  end

  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(n) when is_number(n), do: Decimal.new(to_string(n))
  defp to_decimal(_), do: Decimal.new(0)

  def max_value(pairs) do
    pairs
    |> Enum.map(fn
      {_k, v} -> v
      {_k, v, _} -> v
    end)
    |> Enum.max_by(&to_decimal/1, fn -> 0 end)
  end
end
