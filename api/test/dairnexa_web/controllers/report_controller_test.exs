defmodule DairnexaWeb.ReportControllerTest do
  use DairnexaWeb.ConnCase, async: true

  import Dairnexa.Fixtures
  import DairnexaWeb.AuthHelpers
  alias Dairnexa.{Accounts, Finance, Milk, Sales}

  setup %{conn: conn} do
    owner = user_fixture()
    farm = farm_fixture(owner)
    {:ok, conn: log_in(conn, owner), farm: farm}
  end

  defp api(farm, suffix), do: "/api/farms/#{farm.id}" <> suffix

  defp dec(value), do: Decimal.new(value)

  test "GET /reports/monthly summarises the month", %{conn: conn, farm: farm} do
    for {session, litres, date} <- [
          {:morning, "60", ~D[2026-11-10]},
          {:evening, "40", ~D[2026-11-10]},
          {:midday, "50", ~D[2026-11-11]},
          {:morning, "99", ~D[2026-10-31]}
        ] do
      {:ok, _} =
        Milk.record_milk(farm.id, %{
          id: Ecto.UUID.generate(),
          recorded_on: date,
          session: session,
          litres: litres
        })
    end

    {:ok, _} =
      Sales.record_sale(farm.id, %{
        id: Ecto.UUID.generate(),
        sold_on: ~D[2026-11-12],
        litres: "100",
        price_cents: 4500
      })

    for {category, cents, date} <- [
          {:feed, 150_000, ~D[2026-11-05]},
          {:vet, 50_000, ~D[2026-11-06]},
          {:feed, 999_999, ~D[2026-10-31]}
        ] do
      {:ok, _} =
        Finance.record_expense(farm.id, %{
          id: Ecto.UUID.generate(),
          category: category,
          spent_on: date,
          amount_cents: cents
        })
    end

    %{"report" => report} =
      conn |> get(api(farm, "/reports/monthly"), %{month: "2026-11"}) |> json_response(200)

    assert report["month"] == "2026-11-01"
    assert Decimal.equal?(dec(report["litres_produced"]), dec(150))
    assert Decimal.equal?(dec(report["litres_sold"]), dec(100))
    assert report["income_cents"] == 450_000
    assert report["expenses_cents"] == 200_000
    assert report["profit_cents"] == 250_000
    assert report["feed_cost_cents"] == 150_000
    assert Decimal.equal?(dec(report["feed_cost_per_litre_cents"]), dec(1000))
  end

  test "an empty month is zeros with no cost per litre", %{conn: conn, farm: farm} do
    %{"report" => report} =
      conn |> get(api(farm, "/reports/monthly"), %{month: "2026-01"}) |> json_response(200)

    assert report["income_cents"] == 0
    assert report["profit_cents"] == 0
    assert report["feed_cost_per_litre_cents"] == nil
  end

  test "defaults to the current month", %{conn: conn, farm: farm} do
    assert %{"report" => %{"month" => _}} =
             conn |> get(api(farm, "/reports/monthly")) |> json_response(200)
  end

  test "rejects a malformed month", %{conn: conn, farm: farm} do
    resp =
      conn |> get(api(farm, "/reports/monthly"), %{month: "last-month"}) |> json_response(422)

    assert %{"errors" => %{"month" => _}} = resp
  end

  test "workers cannot see reports", %{farm: farm} do
    user = user_fixture()
    {:ok, _} = Accounts.add_member(farm, user, :worker)
    conn = log_in(build_conn(), user)
    assert conn |> get(api(farm, "/reports/monthly")) |> json_response(403)
  end
end
