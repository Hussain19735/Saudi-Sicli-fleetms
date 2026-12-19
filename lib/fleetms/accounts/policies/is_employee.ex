defmodule Fleetms.Accounts.User.Policies.IsEmployee do
  @moduledoc """
  Any authenticated company user (Employee and above).

  Every signed-in user belongs to a company/tenant and may submit a
  breakdown report and read basic lookups, even if their account predates
  the stage-1 roles and holds a legacy, differently-formatted, or empty
  role list. Higher privileges (maintenance decisions, status changes,
  financials, admin settings) remain gated by IsMaintenanceTeam /
  IsCompanyAdmin.
  """
  use Ash.Policy.SimpleCheck
  alias Fleetms.Accounts.User
  @impl true
  def describe(_opts), do: "actor is an authenticated company user"
  @impl true
  def match?(%User{}, _ctx, _opts), do: true
  def match?(_actor, _ctx, _opts), do: false
end
