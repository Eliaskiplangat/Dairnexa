defmodule DairnexaWeb.Plugs.Cors do
  @moduledoc """
  Lets the browser app call the API from another origin.

  Only origins listed in `config :dairnexa, :cors_origins` are allowed (set
  `CORS_ORIGINS` in production, comma separated). Requests from any other origin
  get no CORS headers, so the browser blocks them. Authentication uses a bearer
  token, not cookies, so credentials are never shared across origins.

  This plug runs in the endpoint, before the router, because a browser's
  preflight (an OPTIONS request) matches no route.
  """
  import Plug.Conn

  @allowed_methods "GET, POST, PUT, PATCH, DELETE, OPTIONS"
  @allowed_headers "authorization, content-type, accept"
  @max_age "86400"

  def init(opts), do: opts

  def call(conn, _opts) do
    case get_req_header(conn, "origin") do
      [origin] -> handle(conn, origin)
      _ -> conn
    end
  end

  defp handle(conn, origin) do
    if origin in allowed_origins() do
      conn =
        conn
        |> put_resp_header("access-control-allow-origin", origin)
        |> put_resp_header("vary", "origin")

      if preflight?(conn) do
        conn
        |> put_resp_header("access-control-allow-methods", @allowed_methods)
        |> put_resp_header("access-control-allow-headers", @allowed_headers)
        |> put_resp_header("access-control-max-age", @max_age)
        |> send_resp(204, "")
        |> halt()
      else
        conn
      end
    else
      conn
    end
  end

  defp preflight?(conn) do
    conn.method == "OPTIONS" and get_req_header(conn, "access-control-request-method") != []
  end

  defp allowed_origins, do: Application.get_env(:dairnexa, :cors_origins, [])
end
