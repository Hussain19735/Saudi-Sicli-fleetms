defmodule FleetmsWeb.AdminPasswordResetController do
  use FleetmsWeb, :controller
  require Ash.Query
  require Logger
  alias Fleetms.Accounts.User

  @table :admin_password_reset_attempts
  @window_seconds 900
  @max_attempts 5

  def new(conn, _params) do
    if enabled?(), do: render_form(conn, nil), else: not_found(conn)
  end

  def create(conn, params) do
    cond do
      not enabled?() ->
        not_found(conn)

      rate_limited?(conn) ->
        conn |> put_status(429) |> render_form("Too many attempts. Try again later.")

      not valid_token?(params["token"]) ->
        record_attempt(conn)
        render_form(conn, "Invalid reset token.")

      true ->
        reset(conn, params)
    end
  end

  defp reset(conn, params) do
    email = params["email"] |> to_string() |> String.trim() |> String.downcase()
    password = to_string(params["password"] || "")
    confirmation = to_string(params["password_confirmation"] || "")

    cond do
      email == "" or password == "" ->
        render_form(conn, "Email and new password are required.")

      password != confirmation ->
        render_form(conn, "Password confirmation does not match.")

      true ->
        case find_admin(email) do
          nil ->
            record_attempt(conn)
            render_form(conn, "No existing admin account was found for that email.")

          user ->
            case Ash.update(
                   user,
                   %{new_password: password, new_password_confirmation: confirmation},
                   action: :admin_password_reset,
                   authorize?: false
                 ) do
              {:ok, updated} ->
                Logger.warning("admin_password_reset_completed user_id=#{updated.id}")

                render_form(
                  conn,
                  "Password reset successfully. Sign in, then remove ADMIN_RESET_TOKEN from the server environment.",
                  :success
                )

              {:error, _} ->
                record_attempt(conn)

                render_form(
                  conn,
                  "Password was not accepted. Use 8-32 characters with uppercase, lowercase, a number, and one of @#$-_+."
                )
            end
        end
    end
  end

  defp find_admin(email) do
    User
    |> Ash.Query.filter(email == ^email)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %User{roles: roles} = user} ->
        if Enum.any?(roles || [], &(&1 in [:admin, :company_admin])), do: user, else: nil

      _ ->
        nil
    end
  end

  defp enabled? do
    case System.get_env("ADMIN_RESET_TOKEN") do
      token when is_binary(token) -> byte_size(token) >= 32
      _ -> false
    end
  end

  def valid_token?(provided) when is_binary(provided) do
    expected = System.get_env("ADMIN_RESET_TOKEN") || ""

    byte_size(expected) >= 32 and
      Plug.Crypto.secure_compare(:crypto.hash(:sha256, provided), :crypto.hash(:sha256, expected))
  end

  def valid_token?(_), do: false

  defp rate_limited?(conn) do
    ensure_table()
    now = System.system_time(:second)

    attempts =
      :ets.lookup(@table, ip(conn))
      |> Enum.map(&elem(&1, 1))
      |> Enum.filter(&(&1 > now - @window_seconds))

    length(attempts) >= @max_attempts
  end

  defp record_attempt(conn) do
    ensure_table()
    :ets.insert(@table, {ip(conn), System.system_time(:second)})
  end

  defp ensure_table do
    if :ets.whereis(@table) == :undefined do
      try do
        :ets.new(@table, [:named_table, :public, :bag])
      rescue
        ArgumentError -> :ok
      end
    end
  end

  defp ip(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()

  defp not_found(conn), do: conn |> put_status(404) |> text("Not found")

  defp render_form(conn, message, kind \\ :error) do
    csrf = Plug.CSRFProtection.get_csrf_token()
    color = if kind == :success, do: "#067647", else: "#b42318"

    notice =
      if message,
        do: ~s(<p style="color:#{color}">#{Plug.HTML.html_escape(message)}</p>),
        else: ""

    html(conn, """
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Admin password reset</title></head><body style="font-family:system-ui;max-width:520px;margin:40px auto;padding:20px">
    <h1>Admin password reset</h1><p>One-time recovery for an existing admin account.</p>#{notice}
    <form method="post" action="/admin-password-reset">
    <input type="hidden" name="_csrf_token" value="#{csrf}">
    <label>Admin email<br><input name="email" type="email" required autocomplete="username" style="width:100%;padding:10px"></label><br><br>
    <label>Reset token<br><input name="token" type="password" required autocomplete="off" style="width:100%;padding:10px"></label><br><br>
    <label>New password<br><input name="password" type="password" required autocomplete="new-password" style="width:100%;padding:10px"></label><br><br>
    <label>Confirm new password<br><input name="password_confirmation" type="password" required autocomplete="new-password" style="width:100%;padding:10px"></label><br><br>
    <button type="submit" style="padding:12px 20px">Reset password</button></form></body></html>
    """)
  end
end
