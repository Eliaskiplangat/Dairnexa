defmodule DairnexaWeb.ReproductionControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import Ecto.Query, only: [from: 2]
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Herd}
  alias Dairnexa.Reproduction.Reminder

  setup %{conn: conn} do
    owner = user_fixture()
    farm = farm_fixture(owner)
    cow = animal_fixture(farm, %{tag: "A001", name: "Chepkoech"})
    {:ok, conn: log_in(conn, owner), farm: farm, cow: cow}
  end

  defp api(farm, suffix), do: "/api/farms/#{farm.id}" <> suffix

  defp member(farm, role) do
    user = user_fixture()
    {:ok, _} = Accounts.add_member(farm, user, role)
    user
  end

  defp insemination_params(cow, extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      animal_id: cow.id,
      inseminated_on: "2026-01-01",
      method: "ai"
    })
  end

  defp inseminate(conn, farm, cow) do
    params = insemination_params(cow)
    assert conn |> post(api(farm, "/inseminations"), params) |> json_response(201)
    params
  end

  defp kinds(conn, farm, until) do
    resp = conn |> get(api(farm, "/reminders"), %{until: until}) |> json_response(200)
    Enum.map(resp["reminders"], & &1["kind"])
  end

  describe "POST /heat-events" do
    test "records a heat event", %{conn: conn, farm: farm, cow: cow} do
      params = %{id: Ecto.UUID.generate(), animal_id: cow.id, observed_on: "2026-01-01"}
      resp = conn |> post(api(farm, "/heat-events"), params) |> json_response(201)
      assert %{"heat_event" => %{"animal_id" => animal_id, "observed_on" => "2026-01-01"}} = resp
      assert animal_id == cow.id
    end

    test "rejects another farm's cow", %{conn: conn, farm: farm} do
      other_cow = animal_fixture(farm_fixture())
      params = %{id: Ecto.UUID.generate(), animal_id: other_cow.id, observed_on: "2026-01-01"}
      resp = conn |> post(api(farm, "/heat-events"), params) |> json_response(422)
      assert %{"errors" => %{"animal_id" => ["does not belong to this farm"]}} = resp
    end
  end

  describe "POST /inseminations" do
    test "records it and returns the expected calving date", %{conn: conn, farm: farm, cow: cow} do
      resp =
        conn
        |> post(
          api(farm, "/inseminations"),
          insemination_params(cow, %{sire: "Bull 42", technician: "Dr Kip"})
        )
        |> json_response(201)

      assert %{
               "insemination" => %{
                 "method" => "ai",
                 "sire" => "Bull 42",
                 "expected_calving_on" => "2026-10-11"
               }
             } = resp
    end

    test "schedules reminders, and a retry adds no duplicates", %{
      conn: conn,
      farm: farm,
      cow: cow
    } do
      params = insemination_params(cow)
      assert conn |> post(api(farm, "/inseminations"), params) |> json_response(201)
      assert conn |> post(api(farm, "/inseminations"), params) |> json_response(201)
      assert Dairnexa.Repo.aggregate(Reminder, :count) == 4
    end

    test "rejects a missing method", %{conn: conn, farm: farm, cow: cow} do
      params = insemination_params(cow) |> Map.delete(:method)
      resp = conn |> post(api(farm, "/inseminations"), params) |> json_response(422)
      assert %{"errors" => %{"method" => _}} = resp
    end

    test "rejects another farm's cow", %{conn: conn, farm: farm} do
      other_cow = animal_fixture(farm_fixture())

      resp =
        conn
        |> post(api(farm, "/inseminations"), insemination_params(other_cow))
        |> json_response(422)

      assert %{"errors" => %{"animal_id" => _}} = resp
    end
  end

  describe "GET /reminders" do
    test "lists pending reminders due by a date, oldest first, with the animal", %{
      conn: conn,
      farm: farm,
      cow: cow
    } do
      inseminate(conn, farm, cow)

      resp = conn |> get(api(farm, "/reminders"), %{until: "2026-03-02"}) |> json_response(200)

      assert Enum.map(resp["reminders"], & &1["kind"]) == ["return_to_heat", "pregnancy_check"]
      assert hd(resp["reminders"])["animal"]["tag"] == "A001"
      assert kinds(conn, farm, "2026-01-21") == []
    end

    test "defaults to the next two weeks", %{conn: conn, farm: farm} do
      resp = conn |> get(api(farm, "/reminders")) |> json_response(200)
      assert is_list(resp["reminders"])
      assert is_binary(resp["until"])
    end

    test "rejects a malformed date", %{conn: conn, farm: farm} do
      resp = conn |> get(api(farm, "/reminders"), %{until: "soon"}) |> json_response(422)
      assert %{"errors" => %{"until" => _}} = resp
    end
  end

  describe "POST /pregnancy-checks" do
    test "a positive check updates the timeline", %{conn: conn, farm: farm, cow: cow} do
      ins = inseminate(conn, farm, cow)

      params = %{
        id: Ecto.UUID.generate(),
        insemination_id: ins.id,
        checked_on: "2026-03-02",
        result: "pregnant",
        method: "ultrasound"
      }

      resp = conn |> post(api(farm, "/pregnancy-checks"), params) |> json_response(201)
      assert %{"pregnancy_check" => %{"result" => "pregnant", "animal_id" => animal_id}} = resp
      assert animal_id == cow.id

      assert kinds(conn, farm, "2026-12-31") == ["dry_off", "expected_calving"]
    end

    test "a negative check clears the timeline", %{conn: conn, farm: farm, cow: cow} do
      ins = inseminate(conn, farm, cow)

      params = %{
        id: Ecto.UUID.generate(),
        insemination_id: ins.id,
        checked_on: "2026-03-02",
        result: "not_pregnant"
      }

      assert conn |> post(api(farm, "/pregnancy-checks"), params) |> json_response(201)

      assert kinds(conn, farm, "2026-12-31") == []
    end

    test "rejects an unknown insemination", %{conn: conn, farm: farm} do
      params = %{
        id: Ecto.UUID.generate(),
        insemination_id: Ecto.UUID.generate(),
        checked_on: "2026-03-02",
        result: "pregnant"
      }

      resp = conn |> post(api(farm, "/pregnancy-checks"), params) |> json_response(422)
      assert %{"errors" => %{"insemination_id" => ["not found on this farm"]}} = resp
    end
  end

  describe "POST /calvings" do
    test "completes the pregnancy and schedules rebreeding", %{conn: conn, farm: farm, cow: cow} do
      ins = inseminate(conn, farm, cow)

      check = %{
        id: Ecto.UUID.generate(),
        insemination_id: ins.id,
        checked_on: "2026-03-02",
        result: "pregnant"
      }

      assert conn |> post(api(farm, "/pregnancy-checks"), check) |> json_response(201)
      {:ok, _} = Herd.update_animal(cow, %{status: :dry})

      calving = %{
        id: Ecto.UUID.generate(),
        animal_id: cow.id,
        insemination_id: ins.id,
        calved_on: "2026-10-11",
        calf_sex: "female"
      }

      resp = conn |> post(api(farm, "/calvings"), calving) |> json_response(201)
      assert %{"calving" => %{"outcome" => "live", "calf_sex" => "female"}} = resp

      assert kinds(conn, farm, "2027-01-31") == ["ready_to_rebreed"]
      assert Herd.get_animal(farm.id, cow.id).status == :active
    end

    test "rejects another farm's cow", %{conn: conn, farm: farm} do
      other_cow = animal_fixture(farm_fixture())
      params = %{id: Ecto.UUID.generate(), animal_id: other_cow.id, calved_on: "2026-10-11"}
      resp = conn |> post(api(farm, "/calvings"), params) |> json_response(422)
      assert %{"errors" => %{"animal_id" => _}} = resp
    end
  end

  describe "POST /reminders/:id/complete" do
    test "marks a reminder done", %{conn: conn, farm: farm, cow: cow} do
      inseminate(conn, farm, cow)

      %{"reminders" => [reminder]} =
        conn |> get(api(farm, "/reminders"), %{until: "2026-01-22"}) |> json_response(200)

      assert reminder["kind"] == "return_to_heat"

      resp =
        conn |> post(api(farm, "/reminders/#{reminder["id"]}/complete")) |> json_response(200)

      assert %{"reminder" => %{"status" => "done"}} = resp

      assert kinds(conn, farm, "2026-01-22") == []
    end

    test "404 for another farm's, unknown and malformed ids", %{conn: conn, farm: farm} do
      other_farm = farm_fixture()
      other_cow = animal_fixture(other_farm)

      {:ok, _} =
        Dairnexa.Reproduction.record_insemination(other_farm.id, %{
          id: Ecto.UUID.generate(),
          animal_id: other_cow.id,
          inseminated_on: ~D[2026-01-01],
          method: :ai
        })

      other_reminder =
        Dairnexa.Repo.one(from r in Reminder, where: r.farm_id == ^other_farm.id, limit: 1)

      assert conn
             |> post(api(farm, "/reminders/#{other_reminder.id}/complete"))
             |> json_response(404)

      assert conn
             |> post(api(farm, "/reminders/#{Ecto.UUID.generate()}/complete"))
             |> json_response(404)

      assert conn |> post(api(farm, "/reminders/not-a-uuid/complete")) |> json_response(404)
    end
  end

  describe "role permissions" do
    test "a vet can record reproduction events and see reminders", %{farm: farm, cow: cow} do
      conn = log_in(build_conn(), member(farm, :vet))

      assert conn
             |> post(api(farm, "/inseminations"), insemination_params(cow))
             |> json_response(201)

      assert conn |> get(api(farm, "/reminders")) |> json_response(200)
    end

    test "a worker can record heat", %{farm: farm, cow: cow} do
      conn = log_in(build_conn(), member(farm, :worker))
      params = %{id: Ecto.UUID.generate(), animal_id: cow.id, observed_on: "2026-01-01"}
      assert conn |> post(api(farm, "/heat-events"), params) |> json_response(201)
    end

    test "a co-op officer can do nothing here", %{farm: farm, cow: cow} do
      conn = log_in(build_conn(), member(farm, :coop_officer))

      assert conn
             |> post(api(farm, "/inseminations"), insemination_params(cow))
             |> json_response(403)

      assert conn |> get(api(farm, "/reminders")) |> json_response(403)
    end

    test "a non-member gets 404 and no token gets 401", %{farm: farm} do
      assert build_conn()
             |> log_in(user_fixture())
             |> get(api(farm, "/reminders"))
             |> json_response(404)

      assert build_conn() |> get(api(farm, "/reminders")) |> json_response(401)
    end
  end
end
