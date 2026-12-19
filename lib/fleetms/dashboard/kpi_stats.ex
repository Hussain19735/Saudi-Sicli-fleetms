defmodule Fleetms.Dashboard.KpiStats do
  @moduledoc """
  Saudi Sicli dashboard KPIs (stage 2), computed from real tenant data:
  vehicles, issues (breakdown reports) and work orders (maintenance cost).
  Invoices/workshops arrive in later stages, so pending invoices is 0
  and workshop performance is grouped by assigned technician/vendor labels
  only when present in work-order data.
  """

  alias Fleetms.VehicleIssues.Issue
  alias Fleetms.VehicleMaintenance.WorkOrder
  alias Fleetms.VehicleManagement.Vehicle
  alias Fleetms.FleetOps.{Invoice, Workshop}

  def get(tenant, actor) do
    opts = [tenant: tenant, actor: actor]
    vehicles = safe(fn -> Vehicle |> Ash.read!(opts) |> Ash.load!([:project, :city], opts) end)
    issues = safe(fn -> Issue |> Ash.read!(opts) |> Ash.load!([:vehicle], opts) end)

    work_orders =
      safe(fn -> WorkOrder |> Ash.read!(opts) |> Ash.load!([:total_cost_parts], opts) end)

    invoices = safe(fn -> Invoice |> Ash.read!(opts) end)
    workshops = safe(fn -> Workshop |> Ash.read!(opts) end)
    today = Date.utc_today()
    closed_statuses = [:Closed, :Cancelled, :Resolved]
    open_issues = Enum.reject(issues, &(&1.status in closed_statuses))

    %{
      total_vehicles: length(vehicles),
      active_vehicles: count_status(vehicles, :Active),
      under_maintenance: count_status(vehicles, :Maintenance),
      open_reports: length(open_issues),
      total_maintenance_cost: maintenance_total(work_orders, issues, invoices),
      pending_invoices: Enum.count(invoices, &(&1.status in [:Pending, :"Under Review"])),
      new_reports:
        open_issues |> Enum.sort_by(& &1.created_at, {:desc, DateTime}) |> Enum.take(5),
      high_priority: Enum.filter(open_issues, &(&1.priority == :High)),
      waiting_parts: Enum.filter(open_issues, &(&1.status == :"Waiting for Parts")),
      waiting_insurance:
        Enum.filter(open_issues, &(&1.status == :"Waiting for Insurance Approval")),
      ready_for_collection:
        Enum.filter(issues, &(&1.status in [:"Ready for Collection", :Resolved])),
      expiring_registration: expiring(vehicles, :registration_expiry_date, today),
      expiring_insurance: expiring(vehicles, :insurance_expiry_date, today),
      expiring_inspection: expiring(vehicles, :inspection_expiry_date, today),
      monthly_cost: monthly_cost_invoices(invoices, work_orders),
      reports_by_status: group_count(issues, &to_string(&1.status || "Open")),
      reports_by_category: group_count(issues, &category/1),
      vehicles_by_project: group_count(vehicles, &((&1.project && &1.project.name) || "—")),
      vehicles_by_city: group_count(vehicles, &((&1.city && &1.city.name_ar) || "—")),
      workshop_performance: workshop_performance(workshops, issues, invoices)
    }
  end

  defp safe(fun) do
    fun.()
  rescue
    _ -> []
  end

  defp count_status(vehicles, status), do: Enum.count(vehicles, &(&1.status == status))

  defp total_cost(work_orders) do
    Enum.reduce(work_orders, Decimal.new(0), fn wo, acc ->
      Decimal.add(acc, wo.total_cost_parts || Decimal.new(0))
    end)
  end

  defp expiring(vehicles, field, today) do
    vehicles
    |> Enum.filter(fn v ->
      date = Map.get(v, field)
      date && Date.diff(date, today) <= 30
    end)
    |> Enum.sort_by(&Map.get(&1, field), Date)
    |> Enum.take(5)
  end

  defp monthly_cost(work_orders) do
    work_orders
    |> Enum.group_by(fn wo ->
      date = wo.date_and_time_completed || wo.created_at
      if date, do: Calendar.strftime(date, "%Y-%m"), else: "—"
    end)
    |> Enum.map(fn {month, wos} -> {month, total_cost(wos)} end)
    |> Enum.sort()
    |> Enum.take(-6)
  end

  defp category(issue) do
    cond do
      issue.fault_category ->
        to_string(issue.fault_category)

      true ->
        (issue.labels || [])
        |> Enum.find("Other", fn l ->
          String.downcase(l) in ~w(engine transmission brakes electrical ac tires battery body accident other)
        end)
    end
  end

  # Real maintenance total: invoice totals when invoices exist (they are the
  # financial record), otherwise work-order parts + breakdown costs.
  defp maintenance_total(work_orders, issues, invoices) do
    if invoices == [] do
      breakdown_costs =
        Enum.reduce(
          issues,
          Decimal.new(0),
          &Decimal.add(&2, &1.maintenance_cost || Decimal.new(0))
        )

      Decimal.add(total_cost(work_orders), breakdown_costs)
    else
      Enum.reduce(invoices, Decimal.new(0), &Decimal.add(&2, &1.total_amount || Decimal.new(0)))
    end
  end

  defp monthly_cost_invoices([], work_orders), do: monthly_cost(work_orders)

  defp monthly_cost_invoices(invoices, _work_orders) do
    invoices
    |> Enum.group_by(fn i ->
      date = i.invoice_date || (i.created_at && DateTime.to_date(i.created_at))
      if date, do: Calendar.strftime(date, "%Y-%m"), else: "—"
    end)
    |> Enum.map(fn {month, invs} ->
      {month,
       Enum.reduce(invs, Decimal.new(0), &Decimal.add(&2, &1.total_amount || Decimal.new(0)))}
    end)
    |> Enum.sort()
    |> Enum.take(-6)
  end

  defp group_count(items, fun) do
    items
    |> Enum.group_by(fun)
    |> Enum.map(fn {k, v} -> {k, length(v)} end)
    |> Enum.sort_by(&elem(&1, 1), :desc)
  end

  defp workshop_performance([], _issues, _invoices), do: []

  defp workshop_performance(workshops, issues, invoices) do
    Enum.map(workshops, fn w ->
      mine = Enum.filter(issues, &(&1.workshop_id == w.id))

      cost =
        invoices
        |> Enum.filter(&(&1.workshop_id == w.id))
        |> Enum.reduce(Decimal.new(0), &Decimal.add(&2, &1.total_amount || Decimal.new(0)))

      {w.name, length(mine), cost}
    end)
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
