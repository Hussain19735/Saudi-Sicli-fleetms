defmodule Fleetms.Accounts.Roles do
  @moduledoc """
  Saudi Sicli role model (stage 1), mapped onto legacy roles for compatibility:

  - Company Admin: `:company_admin` (legacy `:admin`)
  - Maintenance Team: `:maintenance_team` (legacy `:fleet_manager`, `:technician`)
  - Employee/User: `:employee` (legacy `:driver`, `:viewer`)

  Role values are normalized before checking: atoms and strings are both
  accepted, case/space/hyphen differences are ignored, and common aliases
  (e.g. `"maintenance"`, `"Company Admin"`) map to the canonical role.
  Accounts created before stage 1 may hold legacy or differently-formatted
  role values; normalization keeps those accounts working.
  """

  @aliases %{
    "companyadmin" => :company_admin,
    "company_admin" => :company_admin,
    "admin" => :admin,
    "maintenance" => :maintenance_team,
    "maintenance_team" => :maintenance_team,
    "maintenanceteam" => :maintenance_team,
    "fleet_manager" => :fleet_manager,
    "fleetmanager" => :fleet_manager,
    "technician" => :technician,
    "employee" => :employee,
    "user" => :employee,
    "driver" => :driver,
    "viewer" => :viewer
  }

  @doc "Normalize a list of role atoms/strings to canonical role atoms."
  def normalize(roles) when is_list(roles) do
    roles
    |> Enum.map(&normalize_one/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  def normalize(_), do: []

  defp normalize_one(role) when is_atom(role) and not is_nil(role),
    do: normalize_one(Atom.to_string(role))

  defp normalize_one(role) when is_binary(role) do
    key =
      role
      |> String.trim()
      |> String.downcase()
      |> String.replace([" ", "-"], "_")

    Map.get(@aliases, key) || Map.get(@aliases, String.replace(key, "_", ""))
  end

  defp normalize_one(_), do: nil

  def company_admin?(roles), do: any?(roles, [:company_admin, :admin])

  def maintenance_team?(roles),
    do: company_admin?(roles) or any?(roles, [:maintenance_team, :fleet_manager, :technician])

  def employee?(roles),
    do: maintenance_team?(roles) or any?(roles, [:employee, :driver, :viewer])

  defp any?(roles, wanted) do
    normalized = normalize(roles)
    Enum.any?(wanted, &(&1 in normalized))
  end
end
