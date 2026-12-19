defmodule Fleetms.Repo.Migrations.AddDeveloperCreditToOrganizations do
  @moduledoc """
  Adds admin-editable developer credit (Arabic/English) to organizations.
  """
  use Ecto.Migration

  def up do
    alter table(:organizations) do
      add :developer_credit_ar, :text,
        default: "تم تصميم وتطوير هذا التطبيق بواسطة المهندس حسين باشيخ"

      add :developer_credit_en, :text,
        default: "Designed and Developed by Engineer Hussain Bashaik"
    end
  end

  def down do
    alter table(:organizations) do
      remove :developer_credit_en
      remove :developer_credit_ar
    end
  end
end
