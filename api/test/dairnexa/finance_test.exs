defmodule Dairnexa.FinanceTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Finance
  alias Dairnexa.Finance.{Budget, Expense}

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp expense_attrs(extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      category: :vet,
      spent_on: ~D[2026-11-10],
      amount_cents: 50_000
    })
  end

  describe "expenses" do
    test "records an expense", %{farm: farm} do
      assert {:ok, expense} = Finance.record_expense(farm.id, expense_attrs())
      assert expense.category == :vet
    end

    test "is idempotent on id", %{farm: farm} do
      params = expense_attrs()
      assert {:ok, _} = Finance.record_expense(farm.id, params)
      assert {:ok, _} = Finance.record_expense(farm.id, params)
      assert Repo.aggregate(Expense, :count) == 1
    end

    test "rejects zero or negative amounts", %{farm: farm} do
      {:error, changeset} = Finance.record_expense(farm.id, expense_attrs(%{amount_cents: 0}))
      assert errors_on(changeset).amount_cents != []
    end

    test "feed purchase is forced into the feed category", %{farm: farm} do
      {:ok, expense} =
        Finance.record_feed_purchase(
          farm.id,
          expense_attrs(%{
            category: :other,
            amount_cents: 120_000,
            item: "Dairy meal",
            quantity: "50",
            unit: "kg"
          })
        )

      assert expense.category == :feed
      assert expense.item == "Dairy meal"
      assert Decimal.equal?(expense.quantity, Decimal.new(50))
    end

    test "total_expenses respects date range and farm", %{farm: farm} do
      {:ok, _} = Finance.record_expense(farm.id, expense_attrs())
      {:ok, _} = Finance.record_expense(farm.id, expense_attrs(%{amount_cents: 25_000}))
      {:ok, _} = Finance.record_expense(farm.id, expense_attrs(%{spent_on: ~D[2026-10-31]}))
      {:ok, _} = Finance.record_expense(farm_fixture().id, expense_attrs())

      assert Finance.total_expenses(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == 75_000
      assert Finance.total_expenses(farm_fixture().id, ~D[2026-11-01], ~D[2026-11-30]) == 0
    end

    test "expenses_by_category groups spending", %{farm: farm} do
      {:ok, _} =
        Finance.record_expense(farm.id, expense_attrs(%{category: :feed, amount_cents: 100_000}))

      {:ok, _} =
        Finance.record_expense(farm.id, expense_attrs(%{category: :feed, amount_cents: 20_000}))

      {:ok, _} = Finance.record_expense(farm.id, expense_attrs(%{category: :vet}))

      assert Finance.expenses_by_category(farm.id, ~D[2026-11-01], ~D[2026-11-30]) ==
               %{feed: 120_000, vet: 50_000}
    end
  end

  describe "budgets" do
    test "set_budget replaces the amount for the same month and category", %{farm: farm} do
      {:ok, first} =
        Finance.set_budget(farm.id, %{
          month: ~D[2026-11-15],
          category: :feed,
          planned_cents: 500_000
        })

      assert first.month == ~D[2026-11-01]

      {:ok, _} =
        Finance.set_budget(farm.id, %{
          month: ~D[2026-11-03],
          category: :feed,
          planned_cents: 600_000
        })

      assert Repo.aggregate(Budget, :count) == 1
      assert [%{planned_cents: 600_000}] = Finance.budget_vs_actual(farm.id, ~D[2026-11-25])
    end

    test "budget_vs_actual compares planned with actual spending", %{farm: farm} do
      {:ok, _} =
        Finance.set_budget(farm.id, %{
          month: ~D[2026-11-01],
          category: :feed,
          planned_cents: 500_000
        })

      {:ok, _} =
        Finance.record_expense(farm.id, expense_attrs(%{category: :feed, amount_cents: 320_000}))

      {:ok, _} =
        Finance.record_expense(farm.id, expense_attrs(%{category: :vet, amount_cents: 40_000}))

      result = Finance.budget_vs_actual(farm.id, ~D[2026-11-25])

      assert %{planned_cents: 500_000, actual_cents: 320_000, remaining_cents: 180_000} =
               Enum.find(result, &(&1.category == :feed))

      # Spending with no budget shows planned 0 and a negative remainder
      assert %{planned_cents: 0, actual_cents: 40_000, remaining_cents: -40_000} =
               Enum.find(result, &(&1.category == :vet))
    end

    test "rejects negative budgets", %{farm: farm} do
      {:error, changeset} =
        Finance.set_budget(farm.id, %{month: ~D[2026-11-01], category: :feed, planned_cents: -1})

      assert errors_on(changeset).planned_cents != []
    end
  end
end
