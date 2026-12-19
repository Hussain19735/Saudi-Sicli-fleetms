defmodule Fleetms.Accounts.User.Policies.IsMaintenanceTeam do
  @moduledoc "Maintenance Team or Company Admin (legacy fleet_manager/technician included)"
  use Ash.Policy.SimpleCheck
  alias Fleetms.Accounts.{Roles, User}
  @impl true
  def describe(_opts), do: "actor is Maintenance Team or Company Admin"
  @impl true
  def match?(%User{roles: roles}, _ctx, _opts), do: Roles.maintenance_team?(roles)
  def match?(_actor, _ctx, _opts), do: false
end
