defmodule FleetmsWeb.LiveUserAuth do
  @moduledoc """
  Helpers for authenticating users in liveviews
  """

  import Phoenix.Component
  use FleetmsWeb, :verified_routes
  alias Fleetms.FeatureFlags

  def on_mount(:require_authenticated_user, _params, session, socket) do
    socket = put_locale(socket, session)
    if user = socket.assigns[:current_user] do
      current_user = Ash.load!(user, :organization)
      socket =
        socket
        |> assign(:current_user, current_user)
        |> assign(:tenant, socket.assigns[:current_tenant])

      {:cont, socket}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/sign-in")}
    end
  end

  def on_mount(:user_optional, _params, session, socket) do
    socket = put_locale(socket, session)
    if user = socket.assigns[:current_user] do
      current_user = Ash.load!(user, :organization)
      socket =
        socket
        |> assign(:current_user, current_user)
        |> assign(:tenant, socket.assigns[:current_tenant])

      {:cont, socket}
    else
      {:cont, assign(socket, :current_user, nil)}
    end
  end

  def on_mount(:redirect_if_authenticated, _params, session, socket) do
    socket = put_locale(socket, session)
    if socket.assigns[:current_user] do
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    else
      {:cont, socket}
    end
  end

  def on_mount(:vehicles_module, _params, _session, socket) do
    if FeatureFlags.VehicleManagement.module_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:inspections_module, _params, _session, socket) do
    if FeatureFlags.VehicleInspections.module_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:issues_module, _params, _session, socket) do
    if FeatureFlags.VehicleIssues.module_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:service_module, _params, _session, socket) do
    if FeatureFlags.VehicleMaintenance.module_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:inventory_module, _params, _session, socket) do
    if FeatureFlags.Inventory.module_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:fuel_tracking_module, _params, _session, socket) do
    if FeatureFlags.FuelManagement.module_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:reports, _params, _session, socket) do
    if FeatureFlags.Common.reports_enabled?(socket.assigns.current_user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:user_management, _params, _session, socket) do
    user = socket.assigns.current_user

    if Fleetms.Accounts.Roles.company_admin?(user.roles) or
         FeatureFlags.Accounts.user_management_enabled?(user.organization) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end

  def on_mount(:user_registration, _params, _session, socket) do
    if registration_enabled?(socket) do
      {:cont, socket}
    else
      socket = LiveToast.put_toast(socket, :error, "Feature Disabled")
      {:halt, Phoenix.LiveView.redirect(socket, to: "/")}
    end
  end
  defp registration_enabled?(socket) do
    case socket.assigns[:current_user] do
      %{organization: %Fleetms.Accounts.Organization{} = org} ->
        FeatureFlags.Accounts.user_registration_enabled?(org)

      _ ->
        FeatureFlags.Accounts.user_registration_enabled?()
    end
  end

  # Gettext locale is process-local. The disconnected render (plug, cookie)
  # and the connected LiveView (session) could disagree, and any callback
  # running after a reconnect/async could render in the default locale, so
  # the UI flipped language across LiveViews and pagination. Resolve once
  # from connect params (cookie) -> session, store in assigns, and re-apply
  # before every LiveView callback via hooks.
  defp put_locale(socket, session) do
    connect_locale =
      case Phoenix.LiveView.get_connect_params(socket) do
        %{"locale" => locale} -> locale
        _ -> nil
      end

    locale =
      Enum.find([connect_locale, session["locale"]], &(&1 in ["ar", "en"])) || "ar"

    Gettext.put_locale(FleetmsWeb.Gettext, locale)

    socket
    |> assign(locale: locale, dir: if(locale == "ar", do: "rtl", else: "ltr"))
    |> attach_locale_hooks()
  end

  defp attach_locale_hooks(socket) do
    if socket.assigns[:locale_hooks_attached?] do
      socket
    else
      socket = assign(socket, locale_hooks_attached?: true)

      socket
      |> Phoenix.LiveView.attach_hook(:locale_handle_event, :handle_event, fn _e, _p, socket ->
        {:cont, reapply_locale(socket)}
      end)
      |> Phoenix.LiveView.attach_hook(:locale_handle_params, :handle_params, fn _p, _u, socket ->
        {:cont, reapply_locale(socket)}
      end)
      |> Phoenix.LiveView.attach_hook(:locale_handle_info, :handle_info, fn _msg, socket ->
        {:cont, reapply_locale(socket)}
      end)
      |> Phoenix.LiveView.attach_hook(:locale_handle_async, :handle_async, fn _n, _r, socket ->
        {:cont, reapply_locale(socket)}
      end)
    end
  end

  defp reapply_locale(socket) do
    locale = if socket.assigns[:locale] in ["ar", "en"], do: socket.assigns[:locale], else: "ar"
    Gettext.put_locale(FleetmsWeb.Gettext, locale)
    assign(socket, locale: locale, dir: if(locale == "ar", do: "rtl", else: "ltr"))
  end
end
