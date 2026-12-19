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
end
