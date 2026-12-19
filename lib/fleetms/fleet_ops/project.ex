defmodule Fleetms.FleetOps.Project do
  @moduledoc "Saudi Sicli fleet operations resource (stage 2)."
  use Ash.Resource,
    domain: Fleetms.FleetOps,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Fleetms.Accounts.User.Policies.{IsCompanyAdmin, IsEmployee, IsMaintenanceTeam}

  attributes do
    uuid_primary_key :id
    attribute :project_code, :string do
      public? true
      allow_nil? false
    end
    attribute :name, :string do
      public? true
      allow_nil? false
    end
    attribute :contact_person, :string do
      public? true
      allow_nil? true
    end
    attribute :email, :string do
      public? true
      allow_nil? true
    end
    attribute :mobile, :string do
      public? true
      allow_nil? true
    end
    attribute :status, :atom do
      public? true
      allow_nil? false
      default :active
      constraints one_of: [:active, :on_hold, :completed, :cancelled]
    end

    create_timestamp :created_at
    update_timestamp :updated_at
  end

  relationships do
    belongs_to :city, Fleetms.FleetOps.City do
      allow_nil? true
      public? true
    end

    has_many :vehicles, Fleetms.VehicleManagement.Vehicle
    has_many :drivers, Fleetms.FleetOps.Driver

  end

  postgres do
    table "projects"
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
    identity :unique_project_code, [:project_code]
  end

  multitenancy do
    strategy :context
  end
end
