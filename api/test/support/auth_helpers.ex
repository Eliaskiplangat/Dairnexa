defmodule DairnexaWeb.AuthHelpers do
  @moduledoc "Helpers for signing in within controller tests."
  import Plug.Conn

  def log_in(conn, user) do
    {token, _record} = Dairnexa.Auth.create_session_token(user)

    conn
    |> put_req_header("accept", "application/json")
    |> put_req_header("authorization", "Bearer " <> token)
  end
end
