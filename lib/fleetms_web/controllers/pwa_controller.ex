defmodule FleetmsWeb.PwaController do
  @moduledoc """
  Serves the PWA icon PNGs.

  The icons are generated from the existing company logo and stored as
  base64 text (`priv/static/images/pwa/*.png.b64`) so they can travel with
  the repository like the logo SVG wrapper. They are public branding assets;
  no private data is involved.
  """
  use FleetmsWeb, :controller

  @icons %{
    "icon-192.png" => "icon-192.png.b64",
    "icon-512.png" => "icon-512.png.b64",
    "icon-maskable-512.png" => "icon-maskable-512.png.b64",
    "apple-touch-icon.png" => "apple-touch-icon.png.b64"
  }

  def icon(conn, %{"file" => file}) do
    case Map.fetch(@icons, file) do
      {:ok, b64_file} -> send_icon(conn, b64_file)
      :error -> send_resp(conn, 404, "Not found")
    end
  end

  def apple_touch_icon(conn, _params), do: send_icon(conn, @icons["apple-touch-icon.png"])

  defp send_icon(conn, b64_file) do
    path =
      :fleetms
      |> Application.app_dir("priv/static/images/pwa")
      |> Path.join(b64_file)

    with {:ok, encoded} <- File.read(path),
         {:ok, png} <- Base.decode64(String.replace(encoded, ~r/\s/, "")) do
      conn
      |> put_resp_content_type("image/png")
      |> put_resp_header("cache-control", "public, max-age=604800, immutable")
      |> send_resp(200, png)
    else
      _ -> send_resp(conn, 404, "Not found")
    end
  end
end
