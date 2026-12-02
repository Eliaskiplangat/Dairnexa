defmodule DairnexaWeb.ExpenseControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.Accounts
  alias Dairnexa.Finance.Expense

  setup %{conn: conn} do
    owner = user_fixture()
    farm = farm_fixture(owner)
    {:ok, conn: log_in(conn, owner), farm: farm}
  end

  defp api(farm, suffix), do: "/api/farms/#{farm.id}" <> suffix

  defp expense_params(extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      category: "vet",
      spent_on: "2026-11-10",
      amount_cents: 50_000
    })
  end

  describe "POST /expenses" do
    test "records an expense", %{conn: conn, farm: farm} do
      resp =
        conn
        |> post(api(farm, "/expenses"), expense_params(%{description: "Deworming"}))
        |> json_response(201)

      assert %{
               "expense" => %{
                 "category" => "vet",
                 "amount_cents" => 50_000,
                 "description" => "Deworming"
               }
             } = resp
    end

    test "a retry with the same id creates one expense", %{conn: conn, farm: farm} do
      params = expense_params()
      assert conn |> post(api(farm, "/expenses"), params) |> json_response(201)
      assert conn |> post(api(farm, "/expenses"), params) |> json_response(201)
      assert Dairnexa.Repo.aggregate(Expense, :count) == 1
    end

    test "rejects a zero amount", %{conn: conn, farm: farm} do
      resp =
        conn
        |> post(api(farm, "/expenses"), expense_params(%{amount_cents: 0}))
        |> json_response(422)

      assert %{"errors" => %{"amount_cents" => _}} = resp
    end

    test "rejects an unknown category", %{conn: conn, farm: farm} do
      resp =
        conn
        |> post(api(farm, "/expenses"), expense_params(%{category: "pets"}))
        |> json_response(422)

      assert %{"errors" => %{"category" => _}} = resp
    end
  end

  describe "POST /feed-purchases" do
    test "is always recorded as feed, with item details", %{conn: conn, farm: farm} do
      params =
        expense_params(%{
          category: "other",
          amount_cents: 120_000,
          item: "Dairy meal",
          quantity: "50",
          unit: "kg"
        })

      resp = conn |> post(api(farm, "/feed-purchases"), params) |> json_response(201)

      assert %{"expense" => %{"category" => "feed", "item" => "Dairy meal", "unit" => "kg"}} =
               resp

      assert Decimal.equal?(Decimal.new(resp["expense"]["quantity"]), Decimal.new(50))
    end
  end

  describe "GET /expenses" do
    test "lists a range with totals by category", %{conn: conn, farm: farm} do
      assert conn
             |> post(api(farm, "/feed-purchases"), expense_params(%{amount_cents: 100_000}))
             |> json_response(201)

      assert conn
             |> post(api(farm, "/feed-purchases"), expense_params(%{amount_cents: 20_000}))
             |> json_response(201)

      assert conn |> post(api(farm, "/expenses"), expense_params()) |> json_response(201)

      assert conn
             |> post(api(farm, "/expenses"), expense_params(%{spent_on: "2026-10-31"}))
             |> json_response(201)

      resp =
        conn
        |> get(api(farm, "/expenses"), %{from: "2026-11-01", to: "2026-11-30"})
        |> json_response(200)

      assert length(resp["expenses"]) == 3
      assert resp["total_cents"] == 170_000
      assert resp["by_category"] == %{"feed" => 120_000, "vet" => 50_000}
    end
  end

  describe "DELETE /expenses/:id" do
    test "removes the expense", %{conn: conn, farm: farm} do
      params = expense_params()
      assert conn |> post(api(farm, "/expenses"), params) |> json_response(201)
      assert conn |> delete(api(farm, "/expenses/#{params.id}")) |> response(204)

      resp =
        conn
        |> get(api(farm, "/expenses"), %{from: "2026-11-01", to: "2026-11-30"})
        |> json_response(200)

      assert resp["expenses"] == []
    end

    test "404 for an unknown or malformed id", %{conn: conn, farm: farm} do
      assert conn |> delete(api(farm, "/expenses/#{Ecto.UUID.generate()}")) |> json_response(404)
      assert conn |> delete(api(farm, "/expenses/not-a-uuid")) |> json_response(404)
    end
  end

  describe "access" do
    test "workers cannot record or view expenses", %{farm: farm} do
      user = user_fixture()
      {:ok, _} = Accounts.add_member(farm, user, :worker)
      conn = log_in(build_conn(), user)

      assert conn |> get(api(farm, "/expenses")) |> json_response(403)
      assert conn |> post(api(farm, "/expenses"), expense_params()) |> json_response(403)
      assert conn |> post(api(farm, "/feed-purchases"), expense_params()) |> json_response(403)
    end

    test "no token gets 401", %{farm: farm} do
      assert build_conn() |> get(api(farm, "/expenses")) |> json_response(401)
    end
  end
end
