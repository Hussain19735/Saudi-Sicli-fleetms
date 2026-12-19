defmodule Fleetms.RolesBrandingTest do
  use ExUnit.Case, async: true
  alias Fleetms.Accounts.Roles
  alias Fleetms.Branding

  test "role hierarchy with legacy mapping" do
    assert Roles.company_admin?([:company_admin])
    assert Roles.company_admin?([:admin])
    assert Roles.maintenance_team?([:maintenance_team])
    assert Roles.maintenance_team?([:technician])
    refute Roles.maintenance_team?([:employee])
    assert Roles.employee?([:employee])
    assert Roles.employee?([:driver])
    refute Roles.employee?([])
  end

  test "role values are normalized (strings, case, spacing, aliases)" do
    assert Roles.company_admin?(["admin"])
    assert Roles.company_admin?(["Company Admin"])
    assert Roles.maintenance_team?(["maintenance"])
    assert Roles.maintenance_team?(["Fleet Manager"])
    assert Roles.employee?(["Employee"])
    assert Roles.normalize([:admin, "admin", " Company-Admin "]) == [:admin, :company_admin]
    refute Roles.maintenance_team?(["employee"])
    refute Roles.company_admin?([])
    refute Roles.employee?(nil)
  end

  test "branding defaults and admin-editable credit" do
    assert Branding.company_name("ar") == "سيكلي السعودية"
    assert Branding.company_name("en") == "Saudi Sicli"
    assert Branding.credit(nil, "ar") =~ "حسين باشيخ"
    assert Branding.credit(%{developer_credit_en: "Custom"}, "en") == "Custom"
    assert Branding.logo_available?()
  end
end
