defmodule DairnexaWeb.HealthCheckTest do
  use Dairnexa.DataCase, async: true

  import Phoenix.ConnTest
  @endpoint DairnexaWeb.Endpoint

  test "answers 200 with no login while the database is up" do
    conn = get(build_conn(), "/health")
    assert %{"status" => "ok"} = json_response(conn, 200)
  end

  test "a pinger that uses HEAD gets the same answer" do
    conn = head(build_conn(), "/health")
    assert conn.status == 200
  end
end
