defmodule DairnexaWeb.BudgetControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Finance}

  setup %{conn: conn} do
    owner = user_fixture()
    farm = farm_fixture(owner)
    {:ok, conn: log_in(conn, owner), farm: farm}
  end

  defp api(farm, suffix), do: "/api/farms/#{farm.id}" <> suffix

  describe "PUT /budgets" do
    test "sets a budget; the month can be YYYY-MM", %{conn: conn, farm: farm} do
      resp =
        conn
        |> put(api(farm, "/budgets"), %{
          month: "2026-11",
          category: "feed",
          planned_cents: 500_000
        })
        |> json_response(200)

      assert %{
               "budget" => %{
                 "month" => "2026-11-01",
                 "category" => "feed",
                 "planned_cents" => 500_000
               }
             } = resp
    end

    test "setting it again replaces the amount", %{conn: conn, farm: farm} do
      assert conn
             |> put(api(farm, "/budgets"), %{
               month: "2026-11",
               category: "feed",
               planned_cents: 500_000
             })
             |> json_response(200)

      assert conn
             |> put(api(farm, "/budgets"), %{
               month: "2026-11-15",
               category: "feed",
               planned_cents: 600_000
             })
             |> json_response(200)

      resp = conn |> get(api(farm, "/budgets"), %{month: "2026-11"}) |> json_response(200)
      assert [%{"category" => "feed", "planned_cents" => 600_000}] = resp["categories"]
    end

    test "rejects a negative amount, unknown category and bad month", %{conn: conn, farm: farm} do
      path = api(farm, "/budgets")

      assert %{"errors" => %{"planned_cents" => _}} =
               conn
               |> put(path, %{month: "2026-11", category: "feed", planned_cents: -1})
               |> json_response(422)

      assert %{"errors" => %{"category" => _}} =
               conn
               |> put(path, %{month: "2026-11", category: "pets", planned_cents: 100})
               |> json_response(422)

      assert %{"errors" => %{"month" => _}} =
               conn
               |> put(path, %{month: "november", category: "feed", planned_cents: 100})
               |> json_response(422)
    end
  end

  describe "GET /budgets" do
    test "shows planned against actual spending", %{conn: conn, farm: farm} do
      assert conn
             |> put(api(farm, "/budgets"), %{
               month: "2026-11",
               category: "feed",
               planned_cents: 500_000
             })
             |> json_response(200)

      {:ok, _} =
        Finance.record_expense(farm.id, %{
          id: Ecto.UUID.generate(),
          category: :feed,
          spent_on: ~D[2026-11-05],
          amount_cents: 320_000
        })

      {:ok, _} =
        Finance.record_expense(farm.id, %{
          id: Ecto.UUID.generate(),
          category: :vet,
          spent_on: ~D[2026-11-06],
          amount_cents: 40_000
        })

      resp = conn |> get(api(farm, "/budgets"), %{month: "2026-11"}) |> json_response(200)
      assert resp["month"] == "2026-11-01"

      feed = Enum.find(resp["categories"], &(&1["category"] == "feed"))

      assert %{
               "planned_cents" => 500_000,
               "actual_cents" => 320_000,
               "remaining_cents" => 180_000
             } = feed

      vet = Enum.find(resp["categories"], &(&1["category"] == "vet"))
      assert %{"planned_cents" => 0, "actual_cents" => 40_000, "remaining_cents" => -40_000} = vet
    end
  end

  describe "access" do
    test "workers cannot view or set budgets", %{farm: farm} do
      user = user_fixture()
      {:ok, _} = Accounts.add_member(farm, user, :worker)
      conn = log_in(build_conn(), user)

      assert conn |> get(api(farm, "/budgets")) |> json_response(403)

      assert conn
             |> put(api(farm, "/budgets"), %{month: "2026-11", category: "feed", planned_cents: 1})
             |> json_response(403)
    end
  end
end
