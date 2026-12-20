defmodule FleetmsWeb.FleetOpsLive.Stage4Helpers do
  @moduledoc false
  def tenant(socket), do: socket.assigns.tenant

  # Render passes the assigns map, mount passes the socket; accept both.
  def ar?(%Phoenix.LiveView.Socket{assigns: assigns}), do: ar?(assigns)
  def ar?(assigns) when is_map(assigns), do: (assigns[:locale] || "ar") != "en"
  def title(assigns, n), do: if(ar?(assigns), do: n.title_ar, else: n.title_en)
  def body(assigns, n), do: if(ar?(assigns), do: n.body_ar, else: n.body_en)
end

defmodule FleetmsWeb.FleetOpsLive.Notifications do
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage4Helpers

  def mount(_, _, socket), do: {:ok, socket |> assign(active_link: :notifications) |> load()}

  defp load(socket) do
    user = socket.assigns.current_user

    notifications = Fleetms.Notifications.list_for_user(tenant(socket), user)

    assign(socket,
      notifications: notifications,
      total: length(notifications),
      unread: Enum.count(notifications, &is_nil(&1.read_at))
    )
  end

  def handle_event("mark_read", %{"id" => id}, socket) do
    Fleetms.Notifications.mark_read(tenant(socket), socket.assigns.current_user, id)
    {:noreply, load(socket)}
  end

  def handle_event("mark_all_read", _, socket) do
    Fleetms.Notifications.mark_all_read(tenant(socket), socket.assigns.current_user)
    {:noreply, load(socket)}
  end

  def render(assigns) do
    ~H"""
    <div class="p-4 sm:p-6" dir={if ar?(assigns), do: "rtl", else: "ltr"}>
      <div class="flex items-center justify-between mb-4">
        <h1 class="text-2xl font-bold text-red-700">
          <%= gettext("Notifications") %> — <%= @unread %> <%= gettext("unread") %> / <%= @total %> <%= gettext("total") %>
        </h1>
        <button phx-click="mark_all_read" class="px-4 py-2 rounded-lg bg-red-600 text-white">
          <%= gettext("Mark all as read") %>
        </button>
      </div>
      <div class="space-y-3">
        <div
          :for={n <- @notifications}
          class={[
            "p-4 rounded-xl border bg-white dark:bg-gray-800",
            !n.read_at && "border-red-500 border-2"
          ]}
        >
          <div class="flex justify-between gap-3">
            <div>
              <p class="font-bold"><%= title(assigns, n) %></p>
              <p class="text-sm text-gray-600 dark:text-gray-300"><%= body(assigns, n) %></p>
              <p class="text-xs text-gray-400"><%= n.inserted_at %></p>
            </div>
            <button
              :if={!n.read_at}
              phx-click="mark_read"
              phx-value-id={n.id}
              class="h-fit px-3 py-1 rounded bg-gray-100 dark:bg-gray-700 text-sm"
            >
              <%= gettext("Mark as read") %>
            </button>
          </div>
        </div>
        <p :if={@notifications == []} class="text-gray-500"><%= gettext("No notifications") %></p>
      </div>
    </div>
    """
  end
end

defmodule FleetmsWeb.FleetOpsLive.NotificationSettings do
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage4Helpers

  def mount(_, _, socket) do
    admin? = Fleetms.Accounts.Roles.company_admin?(socket.assigns.current_user.roles)

    {:ok,
     assign(socket,
       active_link: :notification_settings,
       admin?: admin?,
       settings: Fleetms.Notifications.settings(tenant(socket)),
       deliveries: Fleetms.Notifications.deliveries(tenant(socket), socket.assigns.current_user),
       email_configured?: Fleetms.Notifications.email_configured?(),
       whatsapp_configured?: Fleetms.Notifications.whatsapp_configured?(),
       test_results: nil
     )}
  end

  def handle_event("save", %{"settings" => params}, socket) do
    case Fleetms.Notifications.save_settings(tenant(socket), socket.assigns.current_user, params) do
      :ok ->
        {:noreply,
         socket
         |> assign(settings: Fleetms.Notifications.settings(tenant(socket)))
         |> put_flash(:info, gettext("Saved successfully"))}

      _ ->
        {:noreply, put_flash(socket, :error, gettext("You do not have permission"))}
    end
  end

  def handle_event("send_test_whatsapp", _, socket) do
    if socket.assigns.admin? do
      case Fleetms.Notifications.send_test_whatsapp(tenant(socket), socket.assigns.current_user) do
        {:ok, results} ->
          sent = Enum.count(results, &(&1.status == "sent"))

          failures =
            results
            |> Enum.reject(&(&1.status == "sent"))
            |> Enum.map(fn r -> "#{r.recipient}: #{r.error || r.status}" end)
            |> Enum.join(" | ")
            |> String.slice(0, 1200)

          flash =
            if sent == length(results),
              do: {:info, gettext("WhatsApp test message sent successfully")},
              else:
                {:error,
                 gettext("WhatsApp test message failed for some recipients; see the delivery log") <>
                   if(failures == "", do: "", else: " — " <> failures)}

          {:noreply,
           socket
           |> assign(
             test_results: results,
             deliveries:
               Fleetms.Notifications.deliveries(tenant(socket), socket.assigns.current_user)
           )
           |> put_flash(elem(flash, 0), elem(flash, 1))}

        {:error, :no_recipients} ->
          {:noreply,
           put_flash(
             socket,
             :error,
             gettext("Add a maintenance WhatsApp number and save before sending a test")
           )}

        _ ->
          {:noreply, put_flash(socket, :error, gettext("You do not have permission"))}
      end
    else
      {:noreply, put_flash(socket, :error, gettext("You do not have permission"))}
    end
  end

  def render(assigns) do
    ~H"""
    <div class="p-4 sm:p-6" dir={if ar?(assigns), do: "rtl", else: "ltr"}>
      <h1 class="text-2xl font-bold text-red-700 mb-4"><%= gettext("Notification Settings") %></h1>
      <p :if={!@admin?} class="text-gray-500"><%= gettext("You do not have permission") %></p>
      <form
        :if={@admin?}
        phx-submit="save"
        class="space-y-4 max-w-2xl bg-white dark:bg-gray-800 p-5 rounded-xl border"
      >
        <label class="flex gap-2 items-center">
          <input
            type="checkbox"
            name="settings[email_enabled]"
            value="true"
            checked={@settings.email_enabled}
          /> <%= gettext("Enable email notifications") %>
        </label>
        <p class="text-sm text-gray-500">
          <%= if @email_configured?,
            do: gettext("Email server is configured"),
            else: gettext("Email server is not configured yet (SMTP environment variables)") %>
        </p>
        <label class="block">
          <%= gettext("From email") %><input
            name="settings[email_from]"
            value={@settings.email_from}
            class="w-full border rounded-lg p-2 dark:bg-gray-700"
          />
        </label>
        <label class="block">
          <%= gettext("Maintenance emails (comma separated)") %><textarea
            name="settings[maintenance_emails]"
            class="w-full border rounded-lg p-2 dark:bg-gray-700"
          ><%= @settings.maintenance_emails %></textarea>
        </label>
        <label class="flex gap-2 items-center">
          <input
            type="checkbox"
            name="settings[whatsapp_enabled]"
            value="true"
            checked={@settings.whatsapp_enabled}
          /> <%= gettext("Enable WhatsApp notifications") %>
        </label>
        <p class="text-sm text-gray-500">
          <%= if @whatsapp_configured?,
            do: gettext("WhatsApp API is configured"),
            else: gettext("WhatsApp API is not configured yet (environment variables)") %>
        </p>
        <label class="block">
          <%= gettext("Maintenance WhatsApp numbers (comma separated, international format)") %><textarea
            name="settings[whatsapp_maintenance_numbers]"
            class="w-full border rounded-lg p-2 dark:bg-gray-700"
          ><%= @settings.whatsapp_maintenance_numbers %></textarea>
        </label>
        <label class="block">
          <%= gettext("Notification language") %>
          <select name="settings[locale]" class="w-full border rounded-lg p-2 dark:bg-gray-700">
            <option value="ar" selected={@settings.locale == "ar"}>العربية</option>
            <option value="en" selected={@settings.locale == "en"}>English</option>
          </select>
        </label>
        <div class="flex flex-wrap gap-3">
          <button class="px-5 py-2 rounded-lg bg-red-600 text-white"><%= gettext("Save") %></button>
          <button
            type="button"
            phx-click="send_test_whatsapp"
            phx-disable-with={gettext("Sending...")}
            class="px-5 py-2 rounded-lg bg-green-600 text-white"
          >
            <%= gettext("Send WhatsApp test message") %>
          </button>
        </div>
        <p class="text-sm text-gray-500">
          <%= gettext(
            "Saudi numbers starting with 05 are converted automatically to international format (9665...). Save settings before testing."
          ) %>
        </p>
        <div :if={@test_results} class="rounded-lg border p-3 space-y-1">
          <p class="font-bold"><%= gettext("WhatsApp test result") %></p>
          <p :for={r <- @test_results} class="text-sm break-words">
            <%= r.recipient %>: <%= r.status %> <span class="text-red-600"><%= r.error %></span>
          </p>
        </div>
      </form>
      <h2 :if={@admin?} class="text-xl font-bold mt-8 mb-3"><%= gettext("Delivery log") %></h2>
      <div :if={@admin?} class="overflow-x-auto bg-white dark:bg-gray-800 rounded-xl border">
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b">
              <th class="p-2 text-start"><%= gettext("Channel") %></th>
              <th class="p-2 text-start"><%= gettext("Event") %></th>
              <th class="p-2 text-start"><%= gettext("Recipient") %></th>
              <th class="p-2 text-start"><%= gettext("Status") %></th>
              <th class="p-2 text-start"><%= gettext("Date") %></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={d <- @deliveries} class="border-b">
              <td class="p-2"><%= d.channel %></td>
              <td class="p-2"><%= d.event_type %></td>
              <td class="p-2"><%= d.recipient %></td>
              <td class="p-2 break-words">
                <%= d.status %> <span class="text-red-600"><%= d.error %></span>
              </td>
              <td class="p-2"><%= d.inserted_at %></td>
            </tr>
          </tbody>
        </table>
        <div :if={length(@rows) > @per_page} class="flex items-center justify-between p-3 text-sm dark:text-gray-200">
          <button phx-click="page" phx-value-page={@page - 1} disabled={@page <= 1} class="px-3 py-1.5 rounded border disabled:opacity-40"><%= gettext("Previous") %></button>
          <span><%= gettext("Page") %> <%= @page %> / <%= ceil(length(@rows) / @per_page) %> — <%= length(@rows) %> <%= gettext("records") %></span>
          <button phx-click="page" phx-value-page={@page + 1} disabled={@page >= ceil(length(@rows) / @per_page)} class="px-3 py-1.5 rounded border disabled:opacity-40"><%= gettext("Next") %></button>
        </div>
      </div>
    </div>
    """
  end
end

defmodule FleetmsWeb.FleetOpsLive.AuditLog do
  use FleetmsWeb, :live_view
  import FleetmsWeb.FleetOpsLive.Stage4Helpers

  def mount(_, _, socket),
    do:
      {:ok,
       socket
       |> assign(active_link: :audit_log, filters: %{}, page: 1, per_page: 50, total: 0)
       |> load()}

  defp load(socket) do
    case Fleetms.Notifications.list_audit(
           tenant(socket),
           socket.assigns.current_user,
           socket.assigns.filters,
           socket.assigns.page,
           socket.assigns.per_page
         ) do
      {:ok, rows, total} ->
        total_pages = max(1, ceil(total / socket.assigns.per_page))

        if socket.assigns.page > total_pages do
          socket |> assign(page: total_pages) |> load()
        else
          assign(socket, rows: rows, total: total, total_pages: total_pages, forbidden?: false)
        end

      _ ->
        assign(socket, rows: [], total: 0, total_pages: 1, forbidden?: true)
    end
  end

  def handle_event("filter", params, socket),
    do: {:noreply, socket |> assign(page: 1, filters: Map.take(params, ["q", "from", "to"])) |> load()}

  def handle_event("page", %{"page" => page}, socket) do
    total_pages = socket.assigns[:total_pages] || 1
    page = page |> Integer.parse() |> elem(0) |> min(total_pages) |> max(1)
    {:noreply, socket |> assign(page: page) |> load()}
  rescue
    _ -> {:noreply, socket}
  end

  def render(assigns) do
    ~H"""
    <div class="p-4 sm:p-6" dir={if ar?(assigns), do: "rtl", else: "ltr"}>
      <h1 class="text-2xl font-bold text-red-700 mb-4"><%= gettext("Audit Log") %></h1>
      <p :if={@forbidden?} class="text-gray-500"><%= gettext("You do not have permission") %></p>
      <form :if={!@forbidden?} phx-change="filter" phx-debounce="350" class="flex flex-wrap gap-2 mb-4">
        <input
          id="audit-q"
          name="q"
          value={@filters["q"]}
          placeholder={gettext("Search")}
          class="border rounded-lg p-2 dark:bg-gray-700"
        />
        <input
          type="date"
          name="from"
          value={@filters["from"]}
          class="border rounded-lg p-2 dark:bg-gray-700"
        />
        <input
          type="date"
          name="to"
          value={@filters["to"]}
          class="border rounded-lg p-2 dark:bg-gray-700"
        />
      </form>
      <div :if={!@forbidden?} class="overflow-x-auto bg-white dark:bg-gray-800 rounded-xl border">
        <table class="w-full text-sm">
          <thead>
            <tr class="border-b">
              <th class="p-2 text-start"><%= gettext("Date") %></th>
              <th class="p-2 text-start"><%= gettext("User") %></th>
              <th class="p-2 text-start"><%= gettext("Action") %></th>
              <th class="p-2 text-start"><%= gettext("Record") %></th>
              <th class="p-2 text-start"><%= gettext("Old value") %></th>
              <th class="p-2 text-start"><%= gettext("New value") %></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={r <- @rows} class="border-b">
              <td class="p-2"><%= r.inserted_at %></td>
              <td class="p-2"><%= r.user_email %></td>
              <td class="p-2"><%= r.action %></td>
              <td class="p-2"><%= r.entity_type %> <%= r.entity_id %></td>
              <td class="p-2"><%= inspect(r.old_value) %></td>
              <td class="p-2"><%= inspect(r.new_value) %></td>
            </tr>
          </tbody>
        </table>
        <div :if={@total > @per_page} class="flex items-center justify-between p-3 text-sm dark:text-gray-200">
          <button phx-click="page" phx-value-page={@page - 1} disabled={@page <= 1} class="px-3 py-1.5 rounded border disabled:opacity-40"><%= gettext("Previous") %></button>
          <span><%= gettext("Page") %> <%= @page %> / <%= @total_pages %> — <%= @total %> <%= gettext("records") %></span>
          <button phx-click="page" phx-value-page={@page + 1} disabled={@page >= @total_pages} class="px-3 py-1.5 rounded border disabled:opacity-40"><%= gettext("Next") %></button>
        </div>
      </div>
    </div>
    """
  end
end
