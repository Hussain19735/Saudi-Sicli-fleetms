defmodule Fleetms.FleetOps do
  @moduledoc "Saudi Sicli fleet operations: cities, projects, drivers (stage 2)."
  use Ash.Domain, extensions: [AshAdmin.Domain]

  resources do
    resource Fleetms.FleetOps.City
    resource Fleetms.FleetOps.Project
    resource Fleetms.FleetOps.Driver
    resource Fleetms.FleetOps.Workshop
    resource Fleetms.FleetOps.Invoice
  end

  authorization do
    authorize :always
  end

  admin do
    show? true
  end
end
