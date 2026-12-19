defmodule Fleetms.Workers.EmailDeliveryWorker do
  @moduledoc "Sends one queued email via Swoosh; safely skips when unconfigured."
  use Oban.Worker, queue: :mailers, max_attempts: 3
  import Swoosh.Email

  def perform(%Oban.Job{args: %{"tenant" => tenant, "delivery_id" => id}}) do
    case Fleetms.Notifications.delivery(tenant, id) do
      nil ->
        :ok

      %{status: "sent"} ->
        :ok

      d ->
        s = Fleetms.Notifications.settings(tenant)

        cond do
          not s.email_enabled ->
            Fleetms.Notifications.mark_delivery(tenant, id, "skipped", "email_disabled")
            :ok

          not Fleetms.Notifications.email_configured?() ->
            Fleetms.Notifications.mark_delivery(tenant, id, "skipped", "email_not_configured")
            :ok

          true ->
            from = s.email_from || System.get_env("MAIL_FROM") || System.get_env("SMTP_USERNAME")

            email =
              new()
              |> to(d.recipient)
              |> from(from)
              |> subject(d.subject || "Saudi Sicli Fleet")
              |> text_body(d.body || "")

            case Fleetms.Mailer.deliver(email) do
              {:ok, _} ->
                Fleetms.Notifications.mark_delivery(tenant, id, "sent")
                :ok

              {:error, reason} ->
                Fleetms.Notifications.mark_delivery(tenant, id, "failed", inspect(reason))
                {:error, reason}
            end
        end
    end
  end
end

defmodule Fleetms.Workers.WhatsAppDeliveryWorker do
  @moduledoc """
  Sends one queued WhatsApp message via the official WhatsApp Business
  Cloud API. Token/phone-number-id come only from environment variables;
  safely skips when disabled or unconfigured. No message is sent without
  admin enablement + environment configuration.
  """
  use Oban.Worker, queue: :notifications, max_attempts: 3
  require Logger

  def perform(%Oban.Job{args: %{"tenant" => tenant, "delivery_id" => id}}),
    do: perform_delivery(tenant, id)

  @doc "Attempt one WhatsApp delivery now (used by the admin test button)."
  def perform_delivery(tenant, id) do
    case Fleetms.Notifications.delivery(tenant, id) do
      nil ->
        :ok

      %{status: "sent"} ->
        :ok

      d ->
        s = Fleetms.Notifications.settings(tenant)
        recipient = Fleetms.Notifications.normalize_phone(d.recipient)

        cond do
          not s.whatsapp_enabled ->
            Fleetms.Notifications.mark_delivery(tenant, id, "skipped", "whatsapp_disabled")
            :ok

          not Fleetms.Notifications.whatsapp_configured?() ->
            Fleetms.Notifications.mark_delivery(tenant, id, "skipped", "whatsapp_not_configured")
            :ok

          true ->
            token = System.get_env("WHATSAPP_ACCESS_TOKEN")
            phone_id = System.get_env("WHATSAPP_PHONE_NUMBER_ID")
            template = System.get_env("WHATSAPP_TEMPLATE_NAME")

            payload =
              if template not in [nil, ""] do
                %{
                  "messaging_product" => "whatsapp",
                  "to" => recipient,
                  "type" => "template",
                  "template" => %{
                    "name" => template,
                    "language" => %{"code" => System.get_env("WHATSAPP_TEMPLATE_LANG") || "ar"},
                    "components" => [
                      %{
                        "type" => "body",
                        "parameters" => [
                          %{"type" => "text", "text" => String.slice(d.body || "", 0, 900)}
                        ]
                      }
                    ]
                  }
                }
              else
                %{
                  "messaging_product" => "whatsapp",
                  "to" => recipient,
                  "type" => "text",
                  "text" => %{"body" => "#{d.subject}\n#{d.body}"}
                }
              end

            req =
              Finch.build(
                :post,
                "https://graph.facebook.com/v21.0/#{phone_id}/messages",
                [{"authorization", "Bearer #{token}"}, {"content-type", "application/json"}],
                Jason.encode!(payload)
              )

            case Finch.request(req, Fleetms.Finch) do
              {:ok, %{status: status}} when status in 200..299 ->
                Fleetms.Notifications.mark_delivery(tenant, id, "sent")
                :ok

              {:ok, %{status: status, body: body}} ->
                error = format_meta_error(status, body, token)

                Logger.warning(
                  "WhatsApp delivery failed delivery_id=#{id} recipient_suffix=#{recipient_suffix(recipient)} #{error}"
                )

                Fleetms.Notifications.mark_delivery(tenant, id, "failed", error)
                {:error, {:whatsapp_http_error, status, error}}

              {:error, reason} ->
                error =
                  "WhatsApp transport error: #{inspect(reason)}"
                  |> redact_secret(token)
                  |> String.slice(0, 1000)

                Logger.warning(
                  "WhatsApp delivery failed delivery_id=#{id} recipient_suffix=#{recipient_suffix(recipient)} #{error}"
                )

                Fleetms.Notifications.mark_delivery(tenant, id, "failed", error)
                {:error, reason}
            end
        end
    end
  end

  @doc """
  Format Meta's exact WhatsApp error code/message for the admin UI and
  delivery log. The access token is redacted if it ever appears in a body.
  """
  def format_meta_error(status, body, token \\ nil) do
    body = body |> to_string() |> redact_secret(token)

    case Jason.decode(body) do
      {:ok, %{"error" => error}} when is_map(error) ->
        code = error["code"]
        subcode = error["error_subcode"]
        message = error["message"]
        details = get_in(error, ["error_data", "details"])
        type = error["type"]
        trace = error["fbtrace_id"]

        [
          "Meta error#{if code, do: " #{code}", else: ""}#{if subcode, do: " (subcode #{subcode})", else: ""}",
          message,
          details,
          if(type, do: "type=#{type}"),
          "HTTP #{status}",
          if(trace, do: "fbtrace_id=#{trace}")
        ]
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.join(": ")
        |> redact_secret(token)
        |> String.slice(0, 1000)

      _ ->
        "Meta HTTP #{status}: #{String.slice(body, 0, 900)}"
    end
  end

  defp redact_secret(text, token) when is_binary(text) and is_binary(token) and token != "" do
    String.replace(text, token, "[redacted]")
  end

  defp redact_secret(text, _token), do: to_string(text)

  defp recipient_suffix(recipient) do
    recipient = to_string(recipient)
    if String.length(recipient) > 4, do: String.slice(recipient, -4, 4), else: recipient
  end
end
