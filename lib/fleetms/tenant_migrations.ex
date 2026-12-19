defmodule Fleetms.TenantMigrations do
  @moduledoc """
  Pre-compiles tenant migration files at application startup.

  AshPostgres compiles tenant migrations lazily inside
  `AshPostgres.MigrationCompileCache`, an Agent whose
  `get_and_update/2` call uses the default 5 second GenServer
  timeout. The initial tenant migration is large (2k+ lines), so
  on small/free-tier CPUs compiling it during the first sign-up
  request exceeds that timeout and registration fails with a 500.

  Warming the cache here — synchronously, before the application
  finishes booting, with an infinite timeout — means the first
  tenant creation hits a warm cache and never compiles at request
  time. The cache state format (`%{file => compiled_modules}`)
  mirrors `AshPostgres.MigrationCompileCache`.
  """

  require Logger

  def warm_cache! do
    files = tenant_migration_files()

    if files != [] do
      # Started lazily by AshPostgres on first use; start it now so
      # we can populate it. Ignore {:error, {:already_started, _}}.
      _ = AshPostgres.MigrationCompileCache.start_link()

      Code.compiler_options(ignore_module_conflict: true)

      try do
        Agent.get_and_update(
          AshPostgres.MigrationCompileCache,
          fn state ->
            new_state =
              Enum.reduce(files, state, fn file, acc ->
                if Map.has_key?(acc, file) do
                  acc
                else
                  Map.put(acc, file, Code.compile_file(file))
                end
              end)

            {:ok, new_state}
          end,
          :infinity
        )
      after
        Code.compiler_options(ignore_module_conflict: false)
      end

      Logger.info("Pre-compiled #{length(files)} tenant migration file(s)")
    end

    :ok
  end

  defp tenant_migration_files do
    path =
      Fleetms.Repo.config()[:tenant_migrations_path] ||
        :fleetms
        |> :code.priv_dir()
        |> Path.join("repo")
        |> Path.join("tenant_migrations")

    [path, "**", "*.exs"]
    |> Path.join()
    |> Path.wildcard()
    |> Enum.sort()
  end
end
