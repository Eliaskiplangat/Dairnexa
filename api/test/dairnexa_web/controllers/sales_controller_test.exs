defmodule DairnexaWeb.SalesControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Clock, Sales}
  alias Dairnexa.Sales.MilkSale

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

  defp sale_params(extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      sold_on: "2026-11-10",
      litres: "100",
      price_cents: 4500
    })
  end

  defp create_sale(farm) do
    {:ok, sale} =
      Sales.record_sale(farm.id, %{
        id: Ecto.UUID.generate(),
        sold_on: ~D[2026-11-10],
        litres: "100",
        price_cents: 4500
      })

    sale
  end

  describe "buyers" do
    test "creates and lists buyers", %{conn: conn, farm: farm} do
      resp =
        conn
        |> post(api(farm, "/buyers"), %{name: "Dairnexa Co-op", kind: "cooperative"})
        |> json_response(201)

      assert %{"buyer" => %{"name" => "Dairnexa Co-op", "kind" => "cooperative"}} = resp

      assert %{"buyers" => [%{"name" => "Dairnexa Co-op"}]} =
               conn |> get(api(farm, "/buyers")) |> json_response(200)
    end

    test "rejects a blank name", %{conn: conn, farm: farm} do
      resp = conn |> post(api(farm, "/buyers"), %{name: ""}) |> json_response(422)
      assert %{"errors" => %{"name" => _}} = resp
    end
  end

  describe "POST /sales" do
    test "computes the amount on the server", %{conn: conn, farm: farm} do
      resp = conn |> post(api(farm, "/sales"), sale_params()) |> json_response(201)

      assert %{"sale" => %{"amount_cents" => 450_000, "paid_cents" => 0, "status" => "unpaid"}} =
               resp
    end

    test "attaches a buyer from the same farm", %{conn: conn, farm: farm} do
      {:ok, buyer} = Sales.create_buyer(farm.id, %{name: "Buyer One"})

      resp =
        conn
        |> post(api(farm, "/sales"), sale_params(%{buyer_id: buyer.id}))
        |> json_response(201)

      assert resp["sale"]["buyer_id"] == buyer.id
    end

    test "rejects another farm's buyer", %{conn: conn, farm: farm} do
      {:ok, other_buyer} = Sales.create_buyer(farm_fixture().id, %{name: "Other Buyer"})

      resp =
        conn
        |> post(api(farm, "/sales"), sale_params(%{buyer_id: other_buyer.id}))
        |> json_response(422)

      assert %{"errors" => %{"buyer_id" => ["does not belong to this farm"]}} = resp
    end

    test "rejects zero litres", %{conn: conn, farm: farm} do
      resp = conn |> post(api(farm, "/sales"), sale_params(%{litres: "0"})) |> json_response(422)
      assert %{"errors" => %{"litres" => _}} = resp
    end

    test "a retry with the same id creates one sale", %{conn: conn, farm: farm} do
      params = sale_params()
      assert conn |> post(api(farm, "/sales"), params) |> json_response(201)
      assert conn |> post(api(farm, "/sales"), params) |> json_response(201)
      assert Dairnexa.Repo.aggregate(MilkSale, :count) == 1
    end
  end

  describe "POST /sales/:id/payments" do
    test "tracks partial then full payment", %{conn: conn, farm: farm} do
      sale = create_sale(farm)

      resp =
        conn
        |> post(api(farm, "/sales/#{sale.id}/payments"), %{amount_cents: 100_000})
        |> json_response(200)

      assert %{"sale" => %{"paid_cents" => 100_000, "status" => "partial"}} = resp

      resp =
        conn
        |> post(api(farm, "/sales/#{sale.id}/payments"), %{amount_cents: 350_000})
        |> json_response(200)

      assert %{"sale" => %{"paid_cents" => 450_000, "status" => "paid"}} = resp
    end

    test "accepts the amount as a numeric string", %{conn: conn, farm: farm} do
      sale = create_sale(farm)

      resp =
        conn
        |> post(api(farm, "/sales/#{sale.id}/payments"), %{amount_cents: "100000"})
        |> json_response(200)

      assert resp["sale"]["paid_cents"] == 100_000
    end

    test "rejects overpayment", %{conn: conn, farm: farm} do
      sale = create_sale(farm)

      resp =
        conn
        |> post(api(farm, "/sales/#{sale.id}/payments"), %{amount_cents: 450_001})
        |> json_response(422)

      assert %{"errors" => %{"paid_cents" => _}} = resp
    end

    test "rejects zero, junk and missing amounts", %{conn: conn, farm: farm} do
      sale = create_sale(farm)
      path = api(farm, "/sales/#{sale.id}/payments")

      assert %{"errors" => %{"amount_cents" => _}} =
               conn |> post(path, %{amount_cents: 0}) |> json_response(422)

      assert %{"errors" => %{"amount_cents" => _}} =
               conn |> post(path, %{amount_cents: "abc"}) |> json_response(422)

      assert %{"errors" => %{"amount_cents" => _}} = conn |> post(path, %{}) |> json_response(422)
    end

    test "404 for another farm's sale", %{conn: conn, farm: farm} do
      other_sale = create_sale(farm_fixture())
      conn = post(conn, api(farm, "/sales/#{other_sale.id}/payments"), %{amount_cents: 1000})
      assert json_response(conn, 404)
    end
  end

  describe "GET /sales" do
    test "lists sales in a range with totals", %{conn: conn, farm: farm} do
      assert conn |> post(api(farm, "/sales"), sale_params()) |> json_response(201)

      assert conn
             |> post(api(farm, "/sales"), sale_params(%{litres: "50", sold_on: "2026-11-20"}))
             |> json_response(201)

      assert conn
             |> post(api(farm, "/sales"), sale_params(%{sold_on: "2026-10-31"}))
             |> json_response(201)

      resp =
        conn
        |> get(api(farm, "/sales"), %{from: "2026-11-01", to: "2026-11-30"})
        |> json_response(200)

      assert length(resp["sales"]) == 2
      assert resp["total_income_cents"] == 675_000
      assert resp["outstanding_cents"] == 450_000 + 225_000 + 450_000
    end

    test "defaults to the current month", %{conn: conn, farm: farm} do
      today = Date.to_iso8601(Clock.today())

      assert conn
             |> post(api(farm, "/sales"), sale_params(%{sold_on: today}))
             |> json_response(201)

      resp = conn |> get(api(farm, "/sales")) |> json_response(200)
      assert length(resp["sales"]) == 1
    end

    test "rejects a malformed date and a reversed range", %{conn: conn, farm: farm} do
      assert %{"errors" => %{"from" => _}} =
               conn |> get(api(farm, "/sales"), %{from: "nope"}) |> json_response(422)

      resp =
        conn
        |> get(api(farm, "/sales"), %{from: "2026-12-01", to: "2026-11-01"})
        |> json_response(422)

      assert %{"errors" => %{"to" => _}} = resp
    end
  end

  describe "DELETE /sales/:id" do
    test "removes the sale from lists", %{conn: conn, farm: farm} do
      sale = create_sale(farm)
      assert conn |> delete(api(farm, "/sales/#{sale.id}")) |> response(204)

      resp =
        conn
        |> get(api(farm, "/sales"), %{from: "2026-11-01", to: "2026-11-30"})
        |> json_response(200)

      assert resp["sales"] == []
    end
  end

  describe "access" do
    test "only the owner can touch money", %{farm: farm} do
      for role <- [:worker, :vet, :coop_officer] do
        conn = log_in(build_conn(), member(farm, role))

        assert conn |> get(api(farm, "/sales")) |> json_response(403)
        assert conn |> post(api(farm, "/sales"), sale_params()) |> json_response(403)
        assert conn |> get(api(farm, "/buyers")) |> json_response(403)
      end
    end

    test "a non-member gets 404", %{farm: farm} do
      conn = log_in(build_conn(), user_fixture())
      assert conn |> get(api(farm, "/sales")) |> json_response(404)
    end

    test "no token gets 401", %{farm: farm} do
      assert build_conn() |> get(api(farm, "/sales")) |> json_response(401)
    end
  end
end
