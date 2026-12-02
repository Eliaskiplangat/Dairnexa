defmodule DairnexaWeb.MilkControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Clock, Milk}
  alias Dairnexa.Milk.MilkRecord

  setup %{conn: conn} do
    owner = user_fixture()
    farm = farm_fixture(owner)
    {:ok, conn: conn, owner: owner, farm: farm}
  end

  defp member(farm, role) do
    user = user_fixture()
    {:ok, _} = Accounts.add_member(farm, user, role)
    user
  end

  defp milk_path(farm, suffix \\ ""), do: "/api/farms/#{farm.id}/milk" <> suffix

  defp milk_params(extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      recorded_on: "2026-11-25",
      session: "morning",
      litres: "12.5"
    })
  end

  defp assert_litres(value, expected) do
    assert Decimal.equal?(Decimal.new(value), Decimal.new(expected))
  end

  describe "POST /milk" do
    test "records whole-herd milk", %{conn: conn, owner: owner, farm: farm} do
      resp = conn |> log_in(owner) |> post(milk_path(farm), milk_params()) |> json_response(201)

      assert %{"record" => %{"animal_id" => nil, "session" => "morning"}} = resp
      assert_litres(resp["record"]["litres"], "12.5")
    end

    test "records milk for one cow", %{conn: conn, owner: owner, farm: farm} do
      cow = animal_fixture(farm)

      resp =
        conn
        |> log_in(owner)
        |> post(milk_path(farm), milk_params(%{animal_id: cow.id}))
        |> json_response(201)

      assert resp["record"]["animal_id"] == cow.id
    end

    test "a retry with the same id creates one record", %{conn: conn, owner: owner, farm: farm} do
      conn = log_in(conn, owner)
      params = milk_params()

      assert conn |> post(milk_path(farm), params) |> json_response(201)
      assert conn |> post(milk_path(farm), params) |> json_response(201)
      assert Dairnexa.Repo.aggregate(MilkRecord, :count) == 1
    end

    test "rejects negative litres", %{conn: conn, owner: owner, farm: farm} do
      conn = conn |> log_in(owner) |> post(milk_path(farm), milk_params(%{litres: "-1"}))
      assert %{"errors" => %{"litres" => _}} = json_response(conn, 422)
    end

    test "rejects another farm's cow", %{conn: conn, owner: owner, farm: farm} do
      other_cow = animal_fixture(farm_fixture())

      conn =
        conn |> log_in(owner) |> post(milk_path(farm), milk_params(%{animal_id: other_cow.id}))

      assert %{"errors" => %{"animal_id" => ["does not belong to this farm"]}} =
               json_response(conn, 422)
    end
  end

  describe "GET /milk" do
    test "lists the day's records with a total", %{conn: conn, owner: owner, farm: farm} do
      conn = log_in(conn, owner)
      assert conn |> post(milk_path(farm), milk_params(%{litres: "10"})) |> json_response(201)

      assert conn
             |> post(milk_path(farm), milk_params(%{session: "evening", litres: "8.5"}))
             |> json_response(201)

      assert conn
             |> post(milk_path(farm), milk_params(%{recorded_on: "2026-11-24", litres: "99"}))
             |> json_response(201)

      resp = conn |> get(milk_path(farm), %{date: "2026-11-25"}) |> json_response(200)

      assert resp["date"] == "2026-11-25"
      assert length(resp["records"]) == 2
      assert_litres(resp["total_litres"], "18.5")
    end

    test "defaults to today in Kenya", %{conn: conn, owner: owner, farm: farm} do
      today = Date.to_iso8601(Clock.today())
      conn = log_in(conn, owner)

      assert conn
             |> post(milk_path(farm), milk_params(%{recorded_on: today}))
             |> json_response(201)

      resp = conn |> get(milk_path(farm)) |> json_response(200)
      assert resp["date"] == today
      assert length(resp["records"]) == 1
    end

    test "an empty day totals zero", %{conn: conn, owner: owner, farm: farm} do
      resp =
        conn |> log_in(owner) |> get(milk_path(farm), %{date: "2026-01-01"}) |> json_response(200)

      assert resp["records"] == []
      assert_litres(resp["total_litres"], "0")
    end

    test "rejects a malformed date", %{conn: conn, owner: owner, farm: farm} do
      conn = conn |> log_in(owner) |> get(milk_path(farm), %{date: "yesterday"})
      assert %{"errors" => %{"date" => _}} = json_response(conn, 422)
    end
  end

  describe "PATCH and DELETE /milk/:id" do
    setup %{farm: farm} do
      {:ok, record} =
        Milk.record_milk(farm.id, %{
          id: Ecto.UUID.generate(),
          recorded_on: ~D[2026-11-25],
          session: :morning,
          litres: "12.5"
        })

      {:ok, record: record}
    end

    test "corrects the litres", %{conn: conn, owner: owner, farm: farm, record: record} do
      resp =
        conn
        |> log_in(owner)
        |> patch(milk_path(farm, "/#{record.id}"), %{litres: "20"})
        |> json_response(200)

      assert resp["record"]["id"] == record.id
      assert_litres(resp["record"]["litres"], "20")
    end

    test "404 for a record on another farm", %{conn: conn, owner: owner, farm: farm} do
      other_farm = farm_fixture()

      {:ok, other_record} =
        Milk.record_milk(other_farm.id, %{
          id: Ecto.UUID.generate(),
          recorded_on: ~D[2026-11-25],
          session: :morning,
          litres: "5"
        })

      conn =
        conn |> log_in(owner) |> patch(milk_path(farm, "/#{other_record.id}"), %{litres: "99"})

      assert json_response(conn, 404)
    end

    test "the owner can delete a record", %{conn: conn, owner: owner, farm: farm, record: record} do
      conn = log_in(conn, owner)
      assert conn |> delete(milk_path(farm, "/#{record.id}")) |> response(204)

      resp = conn |> get(milk_path(farm), %{date: "2026-11-25"}) |> json_response(200)
      assert resp["records"] == []
    end

    test "a worker cannot delete a record", %{conn: conn, farm: farm, record: record} do
      conn = conn |> log_in(member(farm, :worker)) |> delete(milk_path(farm, "/#{record.id}"))
      assert %{"error" => "forbidden"} = json_response(conn, 403)
    end
  end

  describe "role permissions" do
    test "a worker can record milk", %{conn: conn, farm: farm} do
      conn = conn |> log_in(member(farm, :worker)) |> post(milk_path(farm), milk_params())
      assert json_response(conn, 201)
    end

    test "a vet cannot record or view milk", %{conn: conn, farm: farm} do
      conn = log_in(conn, member(farm, :vet))
      assert conn |> post(milk_path(farm), milk_params()) |> json_response(403)
      assert conn |> get(milk_path(farm)) |> json_response(403)
    end

    test "a co-op officer can view milk but not record it", %{conn: conn, farm: farm} do
      conn = log_in(conn, member(farm, :coop_officer))
      assert conn |> get(milk_path(farm)) |> json_response(200)
      assert conn |> post(milk_path(farm), milk_params()) |> json_response(403)
    end
  end

  describe "access" do
    test "a non-member gets 404", %{conn: conn, farm: farm} do
      conn = conn |> log_in(user_fixture()) |> get(milk_path(farm))
      assert json_response(conn, 404)
    end

    test "no token gets 401", %{conn: conn, farm: farm} do
      assert conn |> get(milk_path(farm)) |> json_response(401)
    end
  end
end
