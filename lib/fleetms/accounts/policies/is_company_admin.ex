defmodule Fleetms.Accounts.User.Policies.IsCompanyAdmin do
  @moduledoc "Company Admin (legacy :admin included)"
  use Ash.Policy.SimpleCheck
  alias Fleetms.Accounts.{Roles, User}
  @impl true
  def describe(_opts), do: "actor is Company Admin"
  @impl true
  def match?(%User{roles: roles}, _ctx, _opts), do: Roles.company_admin?(roles)
  def match?(_actor, _ctx, _opts), do: false
end
