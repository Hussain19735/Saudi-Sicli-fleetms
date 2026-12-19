defmodule Fleetms.VehicleIssues.Issue.Changes.SetIssueNumber do
  @moduledoc """
  Assigns the next breakdown number atomically: a single UPDATE ...
  RETURNING on the tenant sequence row, so concurrent submissions can
  never receive the same number (the previous read-then-increment raced).
  """
  use Ash.Resource.Change

  def change(changeset, _opts, %Ash.Resource.Change.Context{actor: actor, tenant: tenant}) do
    number = next_number(actor, tenant)
    Ash.Changeset.force_change_attribute(changeset, :issue_number, number)
  end

  defp next_number(actor, tenant) do
    schema = to_string(tenant)

    sql = """
    UPDATE "#{schema}".sequences
    SET current_count = current_count + 1
    WHERE resource_name = 'issue'
    RETURNING current_count - 1
    """

    case Ecto.Adapters.SQL.query(Fleetms.Repo, sql, []) do
      {:ok, %{rows: [[number]]}} ->
        number

      _ ->
        # No sequence row yet: create it starting at 1, then take number 1.
        Fleetms.Common.Sequence
        |> Ash.Changeset.for_create(:create, %{})
        |> Ash.Changeset.force_change_attribute(:resource_name, :issue)
        |> Ash.Changeset.force_change_attribute(:current_count, 2)
        |> Ash.create!(actor: actor, tenant: tenant)

        1
    end
  end
end
