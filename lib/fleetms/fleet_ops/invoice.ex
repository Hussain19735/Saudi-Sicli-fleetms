defmodule Fleetms.FleetOps.Invoice do
  @moduledoc "Maintenance invoice tracking (stage 3). Financial: Maintenance/Admin only."
  use Ash.Resource,
    domain: Fleetms.FleetOps,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Fleetms.Accounts.User.Policies.{IsCompanyAdmin, IsMaintenanceTeam}

  attributes do
    uuid_primary_key :id

    attribute :invoice_number, :string do
      public? true
      allow_nil? false
    end

    attribute :plate_number, :string do
      public? true
    end

    # Free-text project name/number as entered on the invoice; auto-filled
    # from the linked breakdown report or vehicle when left blank.
    attribute :project_name, :string do
      public? true
    end

    attribute :project_number, :string do
      public? true
    end

    attribute :invoice_date, :date do
      public? true
    end

    attribute :amount, :decimal do
      public? true
      allow_nil? false
      default Decimal.new(0)
    end

    attribute :vat, :decimal do
      public? true
      allow_nil? false
      default Decimal.new(0)
    end

    attribute :total_amount, :decimal do
      public? true
      allow_nil? false
      default Decimal.new(0)
    end

    attribute :status, :atom do
      public? true
      allow_nil? false
      default :Pending
      constraints one_of: Fleetms.Enums.invoice_statuses()
    end

    attribute :attachment_url, :string do
      public? true
    end

    attribute :payment_date, :date do
      public? true
    end

    attribute :notes, :string do
      public? true
    end

    create_timestamp :created_at
    update_timestamp :updated_at
  end

  relationships do
    belongs_to :vehicle, Fleetms.VehicleManagement.Vehicle do
      allow_nil? true
      public? true
    end

    belongs_to :workshop, Fleetms.FleetOps.Workshop do
      allow_nil? true
      public? true
    end

    belongs_to :breakdown, Fleetms.VehicleIssues.Issue do
      allow_nil? true
      public? true
      source_attribute :breakdown_id
    end
  end

  postgres do
    table "invoices"
    repo Fleetms.Repo
  end

  policies do
    policy action_type(:read) do
      authorize_if IsMaintenanceTeam
    end

    policy action_type([:create, :update]) do
      authorize_if IsMaintenanceTeam
    end

    policy action_type(:destroy) do
      authorize_if IsCompanyAdmin
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept :*

      change fn changeset, _ ->
        amount = Ash.Changeset.get_attribute(changeset, :amount) || Decimal.new(0)
        vat = Ash.Changeset.get_attribute(changeset, :vat) || Decimal.new(0)
        Ash.Changeset.change_attribute(changeset, :total_amount, Decimal.add(amount, vat))
      end
    end

    update :update do
      primary? true
      require_atomic? false
      accept :*

      change fn changeset, _ ->
        amount = Ash.Changeset.get_attribute(changeset, :amount) || Decimal.new(0)
        vat = Ash.Changeset.get_attribute(changeset, :vat) || Decimal.new(0)
        Ash.Changeset.change_attribute(changeset, :total_amount, Decimal.add(amount, vat))
      end
    end
  end

  identities do
    identity :unique_invoice_number, [:invoice_number]
  end

  multitenancy do
    strategy :context
  end
end
