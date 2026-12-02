defmodule DairnexaWeb.Plugs.Authenticate do
  @moduledoc """
  Reads `Authorization: Bearer <token>`, finds the user, and assigns
  `:current_user` and `:session_token`. Otherwise responds 401 and halts.
  """
  import Plug.Conn
  alias Dairnexa.Auth

  def init(opts), do: opts

  def call(conn, _opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         %Dairnexa.Accounts.User{} = user <- Auth.get_user_by_session_token(token) do
      conn
      |> assign(:current_user, user)
      |> assign(:session_token, token)
    else
      _ ->
        conn
        |> put_status(:unauthorized)
        |> Phoenix.Controller.json(%{error: "unauthorized"})
        |> halt()
    end
  end
end
