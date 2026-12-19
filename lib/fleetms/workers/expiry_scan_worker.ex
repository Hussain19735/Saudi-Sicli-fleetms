defmodule Fleetms.Workers.ExpiryScanWorker do
  @moduledoc """
  Daily document-expiry scan (istimara / insurance / inspection).
  Preparation only: counts vehicles expiring within 30/15 days per tenant
  and logs the counts. It sends nothing; email/WhatsApp delivery is a
  later stage and must be enabled explicitly by the company admin.
  """
  use Oban.Worker, queue: :expiry_alerts, max_attempts: 3
  require Logger

  def perform(_job) do
    for schema <- Fleetms.Repo.all_tenants() do
      counts = scan(schema)
      Logger.info("expiry_scan tenant=#{schema} counts=#{inspect(counts)}")
    end

    :ok
  rescue
    e ->
      Logger.error("expiry_scan failed: #{Exception.message(e)}")
      {:error, e}
  end

  defp scan(schema) do
    sql = """
    SELECT
      count(*) FILTER (WHERE registration_expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 30),
      count(*) FILTER (WHERE insurance_expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 30),
      count(*) FILTER (WHERE inspection_expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 30),
      count(*) FILTER (WHERE registration_expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 15),
      count(*) FILTER (WHERE insurance_expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 15),
      count(*) FILTER (WHERE inspection_expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 15)
    FROM "#{schema}".vehicles
    """

    case Ecto.Adapters.SQL.query(Fleetms.Repo, sql, [], timeout: 10_000) do
      {:ok, %{rows: [[r30, i30, f30, r15, i15, f15]]}} ->
        %{
          registration_30d: r30,
          insurance_30d: i30,
          inspection_30d: f30,
          registration_15d: r15,
          insurance_15d: i15,
          inspection_15d: f15
        }

      _ ->
        %{error: "scan_failed"}
    end
  end
end
