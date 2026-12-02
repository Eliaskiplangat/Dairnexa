defmodule DairnexaWeb.SyncControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Herd, Milk}

  setup %{conn: conn} do
    owner = user_fixture()
    farm = farm_fixture(owner)
    {:ok, conn: log_in(conn, owner), farm: farm}
  end

  defp api(farm, suffix), do: "/api/farms/#{farm.id}" <> suffix

  defp member(farm, role) do
    user = user_fixture()
    {:ok, _} = Accounts.add_member(farm, user, role)
    user
  end

  describe "GET /sync/pull" do
    test "returns changes, a cursor and has_more", %{conn: conn, farm: farm} do
      animal_fixture(farm, %{tag: "A001"})

      resp = conn |> get(api(farm, "/sync/pull")) |> json_response(200)

      assert [%{"table" => "animals", "op" => "upsert", "record" => %{"tag" => "A001"}}] =
               resp["changes"]

      assert is_integer(resp["cursor"])
      assert resp["has_more"] == false

      again =
        conn |> get(api(farm, "/sync/pull"), %{cursor: resp["cursor"]}) |> json_response(200)

      assert again["changes"] == []
      assert again["cursor"] == resp["cursor"]
    end

    test "pages with limit", %{conn: conn, farm: farm} do
      for _ <- 1..3, do: animal_fixture(farm)

      resp = conn |> get(api(farm, "/sync/pull"), %{limit: 1}) |> json_response(200)
      assert length(resp["changes"]) == 1
      assert resp["has_more"] == true
    end

    test "rejects a bad cursor or limit", %{conn: conn, farm: farm} do
      path = api(farm, "/sync/pull")

      assert %{"errors" => %{"cursor" => _}} =
               conn |> get(path, %{cursor: "abc"}) |> json_response(422)

      assert %{"errors" => %{"cursor" => _}} =
               conn |> get(path, %{cursor: "-1"}) |> json_response(422)

      assert %{"errors" => %{"limit" => _}} =
               conn |> get(path, %{limit: "0"}) |> json_response(422)

      assert %{"errors" => %{"limit" => _}} =
               conn |> get(path, %{limit: "501"}) |> json_response(422)
    end

    test "a co-op officer only receives milk records", %{farm: farm} do
      animal_fixture(farm)

      {:ok, _} =
        Milk.record_milk(farm.id, %{
          id: Ecto.UUID.generate(),
          recorded_on: ~D[2026-11-25],
          session: :morning,
          litres: "5"
        })

      conn = log_in(build_conn(), member(farm, :coop_officer))
      resp = conn |> get(api(farm, "/sync/pull")) |> json_response(200)

      assert Enum.map(resp["changes"], & &1["table"]) == ["milk_records"]
    end
  end

  describe "POST /sync/push" do
    test "applies mutations, and the changes come back through pull", %{conn: conn, farm: farm} do
      animal_id = Ecto.UUID.generate()
      milk_id = Ecto.UUID.generate()

      body = %{
        mutations: [
          %{table: "animals", op: "upsert", id: animal_id, data: %{tag: "A001"}},
          %{
            table: "milk_records",
            op: "upsert",
            id: milk_id,
            data: %{
              animal_id: animal_id,
              recorded_on: "2026-11-25",
              session: "morning",
              litres: "12.5"
            }
          }
        ]
      }

      resp = conn |> post(api(farm, "/sync/push"), body) |> json_response(200)

      assert [
               %{"table" => "animals", "id" => ^animal_id, "status" => "ok"},
               %{"table" => "milk_records", "id" => ^milk_id, "status" => "ok"}
             ] = resp["results"]

      assert Herd.get_animal(farm.id, animal_id)

      pulled = conn |> get(api(farm, "/sync/pull")) |> json_response(200)
      assert Enum.map(pulled["changes"], & &1["table"]) == ["animals", "milk_records"]
    end

    test "reports per-mutation errors with HTTP 200", %{conn: conn, farm: farm} do
      good_id = Ecto.UUID.generate()

      body = %{
        mutations: [
          %{
            table: "milk_records",
            op: "upsert",
            id: Ecto.UUID.generate(),
            data: %{recorded_on: "2026-11-25", session: "morning", litres: "-1"}
          },
          %{table: "animals", op: "upsert", id: good_id, data: %{tag: "A001"}}
        ]
      }

      resp = conn |> post(api(farm, "/sync/push"), body) |> json_response(200)

      assert [
               %{"status" => "error", "code" => "validation", "errors" => %{"litres" => _}},
               %{"status" => "ok"}
             ] = resp["results"]

      assert Herd.get_animal(farm.id, good_id)
    end

    test "refuses what the role may not do, per mutation", %{farm: farm} do
      animal = animal_fixture(farm)
      conn = log_in(build_conn(), member(farm, :worker))

      body = %{mutations: [%{table: "animals", op: "delete", id: animal.id}]}
      resp = conn |> post(api(farm, "/sync/push"), body) |> json_response(200)

      assert [%{"status" => "error", "code" => "forbidden"}] = resp["results"]
      assert Herd.get_animal(farm.id, animal.id)
    end

    test "rejects more than 200 mutations", %{conn: conn, farm: farm} do
      mutations = for _ <- 1..201, do: %{table: "animals", op: "delete", id: Ecto.UUID.generate()}
      resp = conn |> post(api(farm, "/sync/push"), %{mutations: mutations}) |> json_response(422)
      assert %{"errors" => %{"mutations" => _}} = resp
    end

    test "rejects a missing or malformed mutations list", %{conn: conn, farm: farm} do
      path = api(farm, "/sync/push")

      assert %{"errors" => %{"mutations" => _}} = conn |> post(path, %{}) |> json_response(422)

      assert %{"errors" => %{"mutations" => _}} =
               conn |> post(path, %{mutations: "nope"}) |> json_response(422)
    end

    test "an empty list is fine", %{conn: conn, farm: farm} do
      assert %{"results" => []} =
               conn |> post(api(farm, "/sync/push"), %{mutations: []}) |> json_response(200)
    end
  end

  describe "access" do
    test "a non-member gets 404", %{farm: farm} do
      conn = log_in(build_conn(), user_fixture())
      assert conn |> get(api(farm, "/sync/pull")) |> json_response(404)
      assert conn |> post(api(farm, "/sync/push"), %{mutations: []}) |> json_response(404)
    end

    test "no token gets 401", %{farm: farm} do
      assert build_conn() |> get(api(farm, "/sync/pull")) |> json_response(401)
    end
  end
end
