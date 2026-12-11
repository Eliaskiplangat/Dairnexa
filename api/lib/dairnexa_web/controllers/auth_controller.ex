defmodule DairnexaWeb.AuthController do
  use DairnexaWeb, :controller

  alias Dairnexa.{Accounts, Auth}
  alias DairnexaWeb.Errors

  def request_otp(conn, %{"phone" => phone}) do
    case Auth.request_otp(phone, client_ip(conn)) do
      {:ok, _phone} ->
        conn |> put_status(:accepted) |> json(%{status: "code_sent"})

      {:error, :invalid_phone} ->
        invalid_phone(conn)

      {:error, :rate_limited} ->
        conn
        |> put_status(:too_many_requests)
        |> json(%{
          error: "rate_limited",
          message: "Too many requests. Try again in a few minutes."
        })

      {:error, :sms_failed} ->
        conn
        |> put_status(:bad_gateway)
        |> json(%{error: "sms_failed", message: "Could not send the code. Please try again."})
    end
  end

  def request_otp(conn, _params), do: invalid_phone(conn)

  def verify_otp(conn, %{"phone" => phone, "code" => code} = params) do
    device =
      case params["device"] do
        d when is_binary(d) -> String.slice(d, 0, 100)
        _ -> nil
      end

    case Auth.verify_otp(phone, code, device) do
      {:ok, %{user: user, token: token, new_user: new_user}} ->
        json(conn, %{token: token, new_user: new_user, user: user_json(user)})

      {:error, :too_many_attempts} ->
        conn
        |> put_status(:too_many_requests)
        |> json(%{
          error: "too_many_attempts",
          message: "Too many wrong codes. Request a new code."
        })

      {:error, _} ->
        conn
        |> put_status(:unauthorized)
        |> json(%{error: "invalid_code", message: "That code is wrong or has expired."})
    end
  end

  def verify_otp(conn, _params) do
    conn
    |> put_status(:unauthorized)
    |> json(%{error: "invalid_code", message: "That code is wrong or has expired."})
  end

  def logout(conn, _params) do
    Auth.delete_session_token(conn.assigns.session_token)
    send_resp(conn, :no_content, "")
  end

  def me(conn, _params) do
    user = conn.assigns.current_user

    farms =
      user
      |> Accounts.list_farms_with_roles()
      |> Enum.map(fn {farm, role} ->
        %{id: farm.id, name: farm.name, location: farm.location, role: role}
      end)

    json(conn, %{user: user_json(user), farms: farms})
  end

  def update_me(conn, params) do
    case Accounts.update_user(conn.assigns.current_user, params) do
      {:ok, user} ->
        json(conn, %{user: user_json(user)})

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: Errors.changeset_errors(changeset)})
    end
  end

  # Behind a proxy we trust (Fly sets fly-client-ip) use its header, otherwise
  # the socket address. Never trust a forwarding header you do not control:
  # anyone could fake it and dodge the limit.
  defp client_ip(conn) do
    with header when is_binary(header) <- Application.get_env(:dairnexa, :client_ip_header),
         [value | _] <- get_req_header(conn, header) do
      value |> String.trim() |> String.slice(0, 45)
    else
      _ -> conn.remote_ip |> :inet.ntoa() |> to_string()
    end
  end

  defp invalid_phone(conn) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{error: "invalid_phone", message: "Enter a valid Kenyan phone number."})
  end

  defp user_json(user) do
    %{id: user.id, phone: user.phone, name: user.name, language: user.language}
  end
end
