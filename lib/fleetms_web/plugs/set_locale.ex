defmodule FleetmsWeb.Plugs.SetLocale do
  @moduledoc "Sets UI locale (ar RTL / en LTR) from session or cookie."
  import Plug.Conn

  @locales ["ar", "en"]
  @cookie "fleetms_locale"

  def init(opts), do: opts

  def call(conn, _opts) do
    conn = fetch_cookies(conn)

    locale =
      [get_session(conn, :locale), conn.cookies[@cookie]]
      |> Enum.find(&(&1 in @locales)) || "ar"

    Gettext.put_locale(FleetmsWeb.Gettext, locale)

    conn
    |> assign(:locale, locale)
    |> assign(:dir, if(locale == "ar", do: "rtl", else: "ltr"))
    |> put_session(:locale, locale)
  end

  def locales, do: @locales
  def cookie_name, do: @cookie
end
