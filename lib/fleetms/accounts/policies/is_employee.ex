defmodule Fleetms.Accounts.User.Policies.IsEmployee do
  @moduledoc "Any authenticated company user (Employee and above)"
  use Ash.Policy.SimpleCheck
  alias Fleetms.Accounts.{Roles, User}
  @impl true
  def describe(_opts), do: "actor is an Employee or above"
  @impl true
  def match?(%User{roles: roles}, _ctx, _opts), do: Roles.employee?(roles)
  def match?(_actor, _ctx, _opts), do: false
end
