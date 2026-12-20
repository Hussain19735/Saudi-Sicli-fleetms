defmodule FleetmsWeb.PageController do
  require Ash.Query
  use FleetmsWeb, :controller
  use AshAuthentication.Phoenix.Controller


  def home(conn, _params) do
    # The home page is often custom made,
    # so skip the default app layout.
    render(conn, :home)
  end

  def about(conn, _params) do
    organization =
      case conn.assigns[:current_user] do
        %{organization: org} -> org
        _ -> nil
      end

    render(conn, :about, organization: organization)
  end

  def privacy(conn, _params) do
    render(conn, :privacy, locale: conn.assigns[:locale] || "ar")
  end

  def demo_signin(conn, _params) do
    user =
      Fleetms.Accounts.User
      |> Ash.Query.new()
      |> Ash.Query.filter(email == "demo_user@fleetms.com")
      |> Ash.Query.set_context(%{private: %{ash_authentication?: true}})
      |> Ash.read_one()
      |> case do
        {:ok, %{} = user} -> Ash.load(user, :organization) |> elem(1)
        _ -> nil
      end

    if user && user.organization do
      Fleetms.FeatureFlags.enable_all(user.organization)

      conn
      |> delete_session(:return_to)
      |> store_in_session(user)
      |> maybe_put_tenant_in_session(user)
      |> assign(:current_user, user)
      |> redirect(to: ~p"/dashboard")
    else
      conn
      |> put_flash(:error, gettext("Demo account is not available on this server. Please sign in."))
      |> redirect(to: ~p"/sign-in")
    end
  end

  defp maybe_put_tenant_in_session(conn, nil), do: conn

  defp maybe_put_tenant_in_session(conn, user) do
    put_session(conn, :tenant, Ash.ToTenant.to_tenant(user.organization, user.organization))
  end
end
