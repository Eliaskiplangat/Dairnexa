defmodule Dairnexa.ReportsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Finance, Milk, Reports, Sales}

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp milk(farm, session, litres, date \\ ~D[2026-11-10]) do
    {:ok, _} =
      Milk.record_milk(farm.id, %{
        id: Ecto.UUID.generate(),
        recorded_on: date,
        session: session,
        litres: litres
      })
  end

  defp expense(farm, category, cents, date) do
    {:ok, _} =
      Finance.record_expense(farm.id, %{
        id: Ecto.UUID.generate(),
        category: category,
        spent_on: date,
        amount_cents: cents
      })
  end

  test "monthly_summary combines milk, sales and expenses", %{farm: farm} do
    milk(farm, :morning, "60")
    milk(farm, :evening, "40")
    milk(farm, :midday, "50", ~D[2026-11-11])
    milk(farm, :morning, "99", ~D[2026-10-31])

    {:ok, _} =
      Sales.record_sale(farm.id, %{
        id: Ecto.UUID.generate(),
        sold_on: ~D[2026-11-12],
        litres: "100",
        price_cents: 4500
      })

    expense(farm, :feed, 150_000, ~D[2026-11-05])
    expense(farm, :vet, 50_000, ~D[2026-11-06])
    expense(farm, :feed, 999_999, ~D[2026-10-31])

    summary = Reports.monthly_summary(farm.id, ~D[2026-11-25])

    assert summary.month == ~D[2026-11-01]
    assert Decimal.equal?(summary.litres_produced, Decimal.new(150))
    assert Decimal.equal?(summary.litres_sold, Decimal.new(100))
    assert summary.income_cents == 450_000
    assert summary.expenses_cents == 200_000
    assert summary.profit_cents == 250_000
    assert summary.feed_cost_cents == 150_000
    # 150,000 cents of feed / 150 litres = 1,000 cents (KES 10) per litre
    assert Decimal.equal?(summary.feed_cost_per_litre_cents, Decimal.new(1000))
  end

  test "an empty month is all zeros with no cost per litre", %{farm: farm} do
    summary = Reports.monthly_summary(farm.id, ~D[2026-11-25])

    assert Decimal.equal?(summary.litres_produced, 0)
    assert summary.income_cents == 0
    assert summary.expenses_cents == 0
    assert summary.profit_cents == 0
    assert summary.feed_cost_per_litre_cents == nil
  end

  test "profit can be negative", %{farm: farm} do
    expense(farm, :feed, 80_000, ~D[2026-11-05])
    assert Reports.monthly_summary(farm.id, ~D[2026-11-25]).profit_cents == -80_000
  end
end
