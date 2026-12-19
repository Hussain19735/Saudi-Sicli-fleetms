defmodule Fleetms.FleetOps.Workshop do
  @moduledoc "Maintenance workshop (stage 3)."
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

    attribute :contact_person, :string do
      public? true
    end

    attribute :phone, :string do
      public? true
    end

    attribute :email, :string do
      public? true
    end

    attribute :address, :string do
      public? true
    end

    create_timestamp :created_at
    update_timestamp :updated_at
  end

  relationships do
    belongs_to :city, Fleetms.FleetOps.City do
      allow_nil? true
      public? true
    end

    has_many :breakdowns, Fleetms.VehicleIssues.Issue do
      destination_attribute :workshop_id
    end

    has_many :invoices, Fleetms.FleetOps.Invoice do
      destination_attribute :workshop_id
    end
  end

  postgres do
    table "workshops"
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

  multitenancy do
    strategy :context
  end
end
