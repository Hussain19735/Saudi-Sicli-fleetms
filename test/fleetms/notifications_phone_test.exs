defmodule Fleetms.NotificationsPhoneTest do
  use ExUnit.Case, async: true
  alias Fleetms.Notifications

  test "Saudi local numbers normalize to international" do
    assert Notifications.normalize_phone("0565686007") == "966565686007"
    assert Notifications.normalize_phone("05 6568 6007") == "966565686007"
    assert Notifications.normalize_phone("565686007") == "966565686007"
    assert Notifications.normalize_phone("+966 56 568 6007") == "966565686007"
    assert Notifications.normalize_phone("00966565686007") == "966565686007"
    assert Notifications.normalize_phone("9660565686007") == "966565686007"
    assert Notifications.normalize_phone("٠٥٦٥٦٨٦٠٠٧") == "966565686007"
  end

  test "international numbers preserved" do
    assert Notifications.normalize_phone("+1 555-629-8220") == "15556298220"
    assert Notifications.normalize_phone("0044 20 7946 0958") == "442079460958"
    assert Notifications.normalize_phone("") == ""
    assert Notifications.normalize_phone(nil) == ""
  end

  test "test send is admin-only without touching external services" do
    assert {:error, :forbidden} =
             Notifications.send_test_whatsapp("tenant", %{roles: [:employee]})

    assert {:error, :forbidden} = Notifications.send_test_whatsapp("tenant", nil)
  end

  test "Meta WhatsApp error code and message are exact and token-redacted" do
    body =
      Jason.encode!(%{
        "error" => %{
          "message" => "(#131047) Re-engagement message",
          "type" => "OAuthException",
          "code" => 131_047,
          "error_subcode" => 123,
          "error_data" => %{
            "details" => "Message failed to send because more than 24 hours have passed"
          },
          "fbtrace_id" => "trace-1"
        }
      })

    assert Fleetms.Workers.WhatsAppDeliveryWorker.format_meta_error(400, body, "secret-token") ==
             "Meta error 131047 (subcode 123): (#131047) Re-engagement message: Message failed to send because more than 24 hours have passed: type=OAuthException: HTTP 400: fbtrace_id=trace-1"

    refute Fleetms.Workers.WhatsAppDeliveryWorker.format_meta_error(
             401,
             ~s({"error":{"message":"bad secret-token","code":190}}),
             "secret-token"
           ) =~ "secret-token"
  end
end
