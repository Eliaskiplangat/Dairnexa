defmodule Dairnexa.Reports do
  import Ecto.Query
  alias Dairnexa.{Finance, Repo, Sales}
  alias Dairnexa.Milk.MilkRecord

  @doc """
  Monthly summary for the month containing `date`. Money is in integer cents.
  `feed_cost_per_litre_cents` is nil when no milk was recorded.
  """
  def monthly_summary(farm_id, %Date{} = date) do
    first = Date.beginning_of_month(date)
    last = Date.end_of_month(date)

    litres_produced = litres_produced(farm_id, first, last)
    income = Sales.total_income(farm_id, first, last)
    expenses = Finance.total_expenses(farm_id, first, last)
    feed = farm_id |> Finance.expenses_by_category(first, last) |> Map.get(:feed, 0)

    %{
      month: first,
      litres_produced: litres_produced,
      litres_sold: Sales.total_litres_sold(farm_id, first, last),
      income_cents: income,
      expenses_cents: expenses,
      profit_cents: income - expenses,
      feed_cost_cents: feed,
      feed_cost_per_litre_cents: per_litre(feed, litres_produced)
    }
  end

  defp litres_produced(farm_id, first, last) do
    total =
      from(m in MilkRecord,
        where:
          m.farm_id == ^farm_id and is_nil(m.deleted_at) and m.recorded_on >= ^first and
            m.recorded_on <= ^last,
        select: sum(m.litres)
      )
      |> Repo.one()

    total || Decimal.new(0)
  end

  defp per_litre(cents, litres) do
    if Decimal.compare(litres, 0) == :gt do
      cents |> Decimal.div(litres) |> Decimal.round(2)
    else
      nil
    end
  end
end
