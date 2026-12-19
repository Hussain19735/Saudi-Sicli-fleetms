defmodule Fleetms.Workers.ExpiryScanWorker do
  @moduledoc """
  Daily document-expiry scan (istimara / insurance / inspection).
  Creates in-app 30/15-day expiry notifications once per stage per tenant
  and queues email/WhatsApp only when the admin enabled them and the
  environment is configured.
  """
  use Oban.Worker, queue: :expiry_alerts, max_attempts: 3
  require Logger

  def perform(_job) do
    for schema <- Fleetms.Repo.all_tenants() do
      created = Fleetms.Notifications.scan_expiry(schema)
      Logger.info("expiry_scan tenant=#{schema} created=#{created}")
    end

    :ok
  rescue
    e ->
      Logger.error("expiry_scan failed: #{Exception.message(e)}")
      {:error, e}
  end
end
