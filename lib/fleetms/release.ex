defmodule Fleetms.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :fleetms

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    # Fresh databases have no users and registration flag defaults off,
    # which leaves no way to create the first account. Enable it.
    {:ok, _} = Application.ensure_all_started(:fleetms)
    Fleetms.FeatureFlags.Accounts.enable_user_registration()
    Fleetms.FeatureFlags.Accounts.enable_user_management()
    migrate_existing_tenants()
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  # Apply pending tenant migrations to already-provisioned tenants
  # (new tenants get them at creation via AshPostgres manage_tenant).
  defp migrate_existing_tenants do
    path =
      Fleetms.Repo.config()[:tenant_migrations_path] ||
        :fleetms |> :code.priv_dir() |> Path.join("repo/tenant_migrations")

    for tenant <- Fleetms.Repo.all_tenants() do
      Ecto.Migrator.run(Fleetms.Repo, path, :up, all: true, prefix: tenant)
    end
  rescue
    e ->
      require Logger
      Logger.warning("Tenant migration skipped: #{inspect(e)}")
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
