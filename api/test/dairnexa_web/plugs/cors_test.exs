defmodule DairnexaWeb.Plugs.CorsTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias DairnexaWeb.Plugs.Cors

  @allowed "https://app.example.test"

  setup do
    previous = Application.get_env(:dairnexa, :cors_origins)
    Application.put_env(:dairnexa, :cors_origins, [@allowed, "http://localhost:5173"])

    on_exit(fn ->
      if previous,
        do: Application.put_env(:dairnexa, :cors_origins, previous),
        else: Application.delete_env(:dairnexa, :cors_origins)
    end)
  end

  defp call(conn), do: Cors.call(conn, Cors.init([]))

  defp preflight(origin) do
    conn(:options, "/api/farms")
    |> put_req_header("origin", origin)
    |> put_req_header("access-control-request-method", "POST")
    |> call()
  end

  test "an allowed origin gets the allow-origin header on a normal request" do
    conn = conn(:get, "/api/me") |> put_req_header("origin", @allowed) |> call()

    assert get_resp_header(conn, "access-control-allow-origin") == [@allowed]
    assert get_resp_header(conn, "vary") == ["origin"]
    refute conn.halted
  end

  test "an allowed origin's preflight is answered with 204 and the allowed methods and headers" do
    conn = preflight(@allowed)

    assert conn.status == 204
    assert conn.halted
    assert get_resp_header(conn, "access-control-allow-origin") == [@allowed]
    assert [methods] = get_resp_header(conn, "access-control-allow-methods")
    assert methods =~ "PATCH" and methods =~ "DELETE" and methods =~ "PUT"
    assert [headers] = get_resp_header(conn, "access-control-allow-headers")
    assert headers =~ "authorization" and headers =~ "content-type"
    assert get_resp_header(conn, "access-control-max-age") == ["86400"]
  end

  test "the local dev server origin is allowed" do
    conn = preflight("http://localhost:5173")
    assert conn.status == 204
  end

  test "an unlisted origin gets no CORS headers, on normal and preflight requests" do
    conn = conn(:get, "/api/me") |> put_req_header("origin", "https://evil.example") |> call()
    assert get_resp_header(conn, "access-control-allow-origin") == []

    conn = preflight("https://evil.example")
    assert get_resp_header(conn, "access-control-allow-origin") == []
    refute conn.status == 204
    refute conn.halted
  end

  test "origins must match exactly, not by prefix" do
    conn = preflight(@allowed <> ".evil.example")
    assert get_resp_header(conn, "access-control-allow-origin") == []
  end

  test "requests without an Origin header are left alone" do
    conn = conn(:get, "/api/me") |> call()
    assert get_resp_header(conn, "access-control-allow-origin") == []
    assert get_resp_header(conn, "vary") == []
    refute conn.halted
  end

  test "an OPTIONS request that is not a preflight is passed through" do
    conn = conn(:options, "/api/me") |> put_req_header("origin", @allowed) |> call()
    assert get_resp_header(conn, "access-control-allow-origin") == [@allowed]
    refute conn.halted
  end

  test "nothing is allowed when no origins are configured" do
    Application.delete_env(:dairnexa, :cors_origins)
    conn = preflight(@allowed)
    assert get_resp_header(conn, "access-control-allow-origin") == []
  end
end
