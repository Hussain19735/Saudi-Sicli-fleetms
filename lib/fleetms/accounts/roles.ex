defmodule Fleetms.Accounts.Roles do
  @moduledoc """
  Saudi Sicli role model (stage 1), mapped onto legacy roles for compatibility:

  - Company Admin: `:company_admin` (legacy `:admin`)
  - Maintenance Team: `:maintenance_team` (legacy `:fleet_manager`, `:technician`)
  - Employee/User: `:employee` (legacy `:driver`, `:viewer`)
  """

  def company_admin?(roles), do: any?(roles, [:company_admin, :admin])

  def maintenance_team?(roles),
    do: company_admin?(roles) or any?(roles, [:maintenance_team, :fleet_manager, :technician])

  def employee?(roles),
    do: maintenance_team?(roles) or any?(roles, [:employee, :driver, :viewer])

  defp any?(roles, wanted) when is_list(roles), do: Enum.any?(wanted, &(&1 in roles))
  defp any?(_, _), do: false
end
