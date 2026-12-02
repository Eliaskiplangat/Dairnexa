defmodule Dairnexa.MoneyCorrectionsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Finance, Sales}

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp sale(farm) do
    {:ok, sale} =
      Sales.record_sale(farm.id, %{
        id: Ecto.UUID.generate(),
        sold_on: ~D[2026-11-10],
        litres: "100",
        price_cents: 4500
      })

    sale
  end

  defp expense(farm) do
    {:ok, expense} =
      Finance.record_expense(farm.id, %{
        id: Ecto.UUID.generate(),
        category: :vet,
        spent_on: ~D[2026-11-10],
        amount_cents: 50_000
      })

    expense
  end

  test "get_sale is scoped to the farm", %{farm: farm} do
    sale = sale(farm)
    assert Sales.get_sale(farm.id, sale.id)
    assert Sales.get_sale(farm_fixture().id, sale.id) == nil
  end

  test "delete_sale removes it from lists and totals", %{farm: farm} do
    sale = sale(farm)
    {:ok, _} = Sales.delete_sale(sale)

    assert Sales.get_sale(farm.id, sale.id) == nil
    assert Sales.list_sales(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == []
    assert Sales.total_income(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == 0
    assert Sales.outstanding_cents(farm.id) == 0
  end

  test "get_expense is scoped to the farm", %{farm: farm} do
    expense = expense(farm)
    assert Finance.get_expense(farm.id, expense.id)
    assert Finance.get_expense(farm_fixture().id, expense.id) == nil
  end

  test "delete_expense removes it from lists and totals", %{farm: farm} do
    expense = expense(farm)
    {:ok, _} = Finance.delete_expense(expense)

    assert Finance.get_expense(farm.id, expense.id) == nil
    assert Finance.list_expenses(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == []
    assert Finance.total_expenses(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == 0
  end
end
