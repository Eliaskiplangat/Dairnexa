defmodule DairnexaWeb.FarmControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.Accounts

  setup %{conn: conn} do
    user = user_fixture()
    {:ok, user: user, conn: log_in(conn, user)}
  end

  describe "POST /api/farms" do
    test "creates a farm owned by the user", %{conn: conn} do
      resp =
        conn
        |> post("/api/farms", %{name: "Kiplangat Dairy", location: "Dairnexa"})
        |> json_response(201)

      assert %{
               "farm" => %{
                 "name" => "Kiplangat Dairy",
                 "location" => "Dairnexa",
                 "role" => "owner"
               }
             } = resp
    end

    test "returns validation errors", %{conn: conn} do
      resp = conn |> post("/api/farms", %{name: ""}) |> json_response(422)
      assert %{"errors" => %{"name" => ["can't be blank"]}} = resp
    end

    test "requires a token", %{conn: conn} do
      conn = conn |> delete_req_header("authorization") |> post("/api/farms", %{name: "No Auth"})
      assert json_response(conn, 401)
    end
  end

  describe "GET /api/farms" do
    test "lists only the user's farms, with roles", %{conn: conn, user: user} do
      farm_fixture(user, %{name: "B Farm"})
      farm_fixture(user, %{name: "A Farm"})
      _someone_elses = farm_fixture()

      %{"farms" => farms} = conn |> get("/api/farms") |> json_response(200)
      assert Enum.map(farms, & &1["name"]) == ["A Farm", "B Farm"]
      assert Enum.all?(farms, &(&1["role"] == "owner"))
    end
  end

  describe "GET /api/farms/:farm_id" do
    test "returns the farm to a member", %{conn: conn, user: user} do
      farm = farm_fixture(user)
      resp = conn |> get("/api/farms/#{farm.id}") |> json_response(200)
      assert resp["farm"]["id"] == farm.id
    end

    test "shows a worker's role", %{conn: conn, user: user} do
      farm = farm_fixture()
      {:ok, _} = Accounts.add_member(farm, user, :worker)

      resp = conn |> get("/api/farms/#{farm.id}") |> json_response(200)
      assert resp["farm"]["role"] == "worker"
    end

    test "404 for a farm the user does not belong to", %{conn: conn} do
      other = farm_fixture()
      assert conn |> get("/api/farms/#{other.id}") |> json_response(404)
    end

    test "404 for an unknown farm id", %{conn: conn} do
      assert conn |> get("/api/farms/#{Ecto.UUID.generate()}") |> json_response(404)
    end

    test "404 for a malformed farm id", %{conn: conn} do
      assert conn |> get("/api/farms/not-a-uuid") |> json_response(404)
    end

    test "401 without a token", %{conn: conn, user: user} do
      farm = farm_fixture(user)
      conn = conn |> delete_req_header("authorization") |> get("/api/farms/#{farm.id}")
      assert json_response(conn, 401)
    end
  end
end
