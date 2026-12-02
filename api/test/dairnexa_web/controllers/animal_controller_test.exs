defmodule DairnexaWeb.AnimalControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Herd}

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

  defp animals_path(farm, suffix \\ ""), do: "/api/farms/#{farm.id}/animals" <> suffix

  describe "as the owner" do
    test "creates and lists animals", %{conn: conn, owner: owner, farm: farm} do
      conn = log_in(conn, owner)

      resp =
        conn
        |> post(animals_path(farm), %{
          tag: "A001",
          name: "Chepkoech",
          breed: "Friesian",
          date_of_birth: "2022-03-01"
        })
        |> json_response(201)

      assert %{
               "animal" => %{
                 "tag" => "A001",
                 "status" => "active",
                 "date_of_birth" => "2022-03-01"
               }
             } = resp

      assert %{"animals" => [%{"tag" => "A001"}]} =
               conn |> get(animals_path(farm)) |> json_response(200)
    end

    test "accepts a client-generated id on create", %{conn: conn, owner: owner, farm: farm} do
      id = Ecto.UUID.generate()

      resp =
        conn
        |> log_in(owner)
        |> post(animals_path(farm), %{id: id, tag: "A001"})
        |> json_response(201)

      assert resp["animal"]["id"] == id
    end

    test "shows one animal", %{conn: conn, owner: owner, farm: farm} do
      animal = animal_fixture(farm)

      resp =
        conn |> log_in(owner) |> get(animals_path(farm, "/#{animal.id}")) |> json_response(200)

      assert resp["animal"]["id"] == animal.id
    end

    test "updates an animal but never its id", %{conn: conn, owner: owner, farm: farm} do
      animal = animal_fixture(farm)

      resp =
        conn
        |> log_in(owner)
        |> patch(animals_path(farm, "/#{animal.id}"), %{
          name: "Mama",
          status: "dry",
          id: Ecto.UUID.generate()
        })
        |> json_response(200)

      assert resp["animal"]["id"] == animal.id
      assert resp["animal"]["name"] == "Mama"
      assert resp["animal"]["status"] == "dry"
    end

    test "deletes an animal (soft) and then it is gone", %{conn: conn, owner: owner, farm: farm} do
      animal = animal_fixture(farm)
      conn = log_in(conn, owner)

      assert conn |> delete(animals_path(farm, "/#{animal.id}")) |> response(204)
      assert conn |> get(animals_path(farm, "/#{animal.id}")) |> json_response(404)
      assert Herd.list_animals(farm.id) == []
    end

    test "rejects a duplicate tag", %{conn: conn, owner: owner, farm: farm} do
      conn = log_in(conn, owner)
      assert conn |> post(animals_path(farm), %{tag: "A001"}) |> json_response(201)

      resp = conn |> post(animals_path(farm), %{tag: "A001"}) |> json_response(422)
      assert %{"errors" => %{"tag" => ["already used on this farm"]}} = resp
    end

    test "rejects a dam from another farm", %{conn: conn, owner: owner, farm: farm} do
      other_dam = animal_fixture(farm_fixture())

      conn =
        conn |> log_in(owner) |> post(animals_path(farm), %{tag: "C001", dam_id: other_dam.id})

      assert %{"errors" => %{"dam_id" => _}} = json_response(conn, 422)
    end

    test "404 for an animal on another farm", %{conn: conn, owner: owner, farm: farm} do
      other_animal = animal_fixture(farm_fixture())
      conn = conn |> log_in(owner) |> get(animals_path(farm, "/#{other_animal.id}"))
      assert json_response(conn, 404)
    end

    test "404 for a malformed animal id", %{conn: conn, owner: owner, farm: farm} do
      conn = conn |> log_in(owner) |> get(animals_path(farm, "/not-a-uuid"))
      assert json_response(conn, 404)
    end
  end

  describe "role permissions" do
    test "a worker can add and edit animals but not delete them", %{conn: conn, farm: farm} do
      conn = log_in(conn, member(farm, :worker))

      assert %{"animal" => %{"id" => id}} =
               conn |> post(animals_path(farm), %{tag: "W001"}) |> json_response(201)

      assert conn |> patch(animals_path(farm, "/#{id}"), %{name: "Edited"}) |> json_response(200)

      assert %{"error" => "forbidden"} =
               conn |> delete(animals_path(farm, "/#{id}")) |> json_response(403)
    end

    test "a vet can view the herd but not change it", %{conn: conn, farm: farm} do
      animal_fixture(farm)
      conn = log_in(conn, member(farm, :vet))

      assert conn |> get(animals_path(farm)) |> json_response(200)
      assert conn |> post(animals_path(farm), %{tag: "V001"}) |> json_response(403)
    end

    test "a co-op officer cannot see the herd", %{conn: conn, farm: farm} do
      conn = conn |> log_in(member(farm, :coop_officer)) |> get(animals_path(farm))
      assert json_response(conn, 403)
    end
  end

  describe "access" do
    test "a non-member gets 404", %{conn: conn, farm: farm} do
      conn = conn |> log_in(user_fixture()) |> get(animals_path(farm))
      assert json_response(conn, 404)
    end

    test "no token gets 401", %{conn: conn, farm: farm} do
      assert conn |> get(animals_path(farm)) |> json_response(401)
    end
  end
end
