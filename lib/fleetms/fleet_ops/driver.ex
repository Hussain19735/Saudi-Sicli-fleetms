defmodule Fleetms.FleetOps.Driver do
  @moduledoc "Saudi Sicli fleet operations resource (stage 2)."
  use Ash.Resource,
    domain: Fleetms.FleetOps,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Fleetms.Accounts.User.Policies.{IsCompanyAdmin, IsEmployee, IsMaintenanceTeam}

  attributes do
    uuid_primary_key :id
    attribute :name, :string do
      public? true
      allow_nil? false
    end
    attribute :employee_number, :string do
      public? true
      allow_nil? true
    end
    attribute :mobile, :string do
      public? true
      allow_nil? true
    end

    create_timestamp :created_at
    update_timestamp :updated_at
  end

  relationships do
    belongs_to :city, Fleetms.FleetOps.City do
      allow_nil? true
      public? true
    end

    belongs_to :project, Fleetms.FleetOps.Project do
      allow_nil? true
      public? true
    end

    belongs_to :vehicle, Fleetms.VehicleManagement.Vehicle do
      allow_nil? true
      public? true
    end

  end

  postgres do
    table "drivers"
    repo Fleetms.Repo
  end

  policies do
    policy action_type(:read) do
      authorize_if IsEmployee
    end

    policy action_type([:create, :update]) do
      authorize_if IsMaintenanceTeam
    end

    policy action_type(:destroy) do
      authorize_if IsCompanyAdmin
    end
  end

  actions do
    defaults [:read, :destroy, create: :*, update: :*]

  end

  identities do
    identity :unique_employee_number, [:employee_number]
  end

  multitenancy do
    strategy :context
  end
end
