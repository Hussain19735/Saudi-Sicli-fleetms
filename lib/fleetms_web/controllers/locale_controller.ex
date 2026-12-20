defmodule FleetmsWeb.LocaleController do
  use FleetmsWeb, :controller

  def update(conn, %{"locale" => locale}) when locale in ["ar", "en"] do
    return_to =
      case get_req_header(conn, "referer") do
        [referer | _] ->
          (URI.parse(referer).path || "/") <>
            if(URI.parse(referer).query, do: "?" <> URI.parse(referer).query, else: "")

        _ ->
          if(conn.assigns[:current_user], do: "/dashboard", else: "/")
      end

    conn
    |> put_session(:locale, locale)
    |> put_resp_cookie(FleetmsWeb.Plugs.SetLocale.cookie_name(), locale,
      max_age: 365 * 24 * 60 * 60,
      http_only: false,
      same_site: "Lax",
      path: "/"
    )
    |> redirect(to: return_to)
  end

  def update(conn, _params), do: redirect(conn, to: "/")
end
