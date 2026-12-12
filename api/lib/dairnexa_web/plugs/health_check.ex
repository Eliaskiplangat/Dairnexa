defmodule DairnexaWeb.Plugs.HealthCheck do
  @moduledoc """
  GET /health, for the host's health checks and uptime pingers.

  Answers 200 when the database responds and 503 when it does not. It runs in the
  endpoint, before the router, so it needs no login and is not part of the API
  description.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(%Plug.Conn{method: method, request_path: "/health"} = conn, _opts)
      when method in ["GET", "HEAD"] do
    {status, body} =
      if database_up?(),
        do: {200, ~s({"status":"ok"})},
        else: {503, ~s({"status":"database_unavailable"})}

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
    |> halt()
  end

  def call(conn, _opts), do: conn

  defp database_up? do
    match?({:ok, _}, Ecto.Adapters.SQL.query(Dairnexa.Repo, "SELECT 1", []))
  rescue
    _ -> false
  catch
    :exit, _ -> false
  end
end
