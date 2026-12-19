defmodule Fleetms.FleetOps.City do
  @moduledoc "Saudi Sicli fleet operations resource (stage 2)."
  use Ash.Resource,
    domain: Fleetms.FleetOps,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Fleetms.Accounts.User.Policies.{IsCompanyAdmin, IsEmployee}

  attributes do
    uuid_primary_key :id
    attribute :name_ar, :string do
      public? true
      allow_nil? false
    end
    attribute :name_en, :string do
      public? true
      allow_nil? false
    end
    attribute :code, :string do
      public? true
      allow_nil? true
    end

    create_timestamp :created_at
    update_timestamp :updated_at
  end

  relationships do
    has_many :projects, Fleetms.FleetOps.Project
    has_many :drivers, Fleetms.FleetOps.Driver
    has_many :vehicles, Fleetms.VehicleManagement.Vehicle

  end

  postgres do
    table "cities"
    repo Fleetms.Repo
  end

  policies do
    policy action_type(:read) do
      authorize_if IsEmployee
    end

    policy action_type([:create, :update]) do
      authorize_if IsCompanyAdmin
    end

    policy action_type(:destroy) do
      authorize_if IsCompanyAdmin
    end
  end

  actions do
    defaults [:read, :destroy, create: :*, update: :*]

  end

  identities do
    identity :unique_name_en, [:name_en]
  end

  multitenancy do
    strategy :context
  end
end
