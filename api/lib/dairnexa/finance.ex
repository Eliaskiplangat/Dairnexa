defmodule Dairnexa.Finance do
  import Ecto.Query
  alias Dairnexa.Repo
  alias Dairnexa.Finance.{Budget, Expense}

  # --- Expenses ---

  @doc "Records an expense. Idempotent on `id`."
  def record_expense(farm_id, attrs) do
    %Expense{farm_id: farm_id}
    |> Expense.changeset(attrs)
    |> Repo.insert(on_conflict: :nothing, conflict_target: :id)
  end

  @doc "A feed purchase is an expense in the :feed category, with item/quantity/unit."
  def record_feed_purchase(farm_id, attrs) do
    %Expense{farm_id: farm_id}
    |> Expense.changeset(attrs)
    |> Ecto.Changeset.put_change(:category, :feed)
    |> Repo.insert(on_conflict: :nothing, conflict_target: :id)
  end

  def get_expense(farm_id, id) do
    from(e in Expense, where: e.farm_id == ^farm_id and e.id == ^id and is_nil(e.deleted_at))
    |> Repo.one()
  end

  @doc "Soft delete: history is kept and the deletion can sync."
  def delete_expense(%Expense{} = expense) do
    expense
    |> Ecto.Changeset.change(deleted_at: DateTime.utc_now())
    |> Repo.update()
  end

  def list_expenses(farm_id, start_date, end_date) do
    expenses_in_range(farm_id, start_date, end_date)
    |> order_by([e], desc: e.spent_on, desc: e.inserted_at)
    |> Repo.all()
  end

  def total_expenses(farm_id, start_date, end_date) do
    expenses_in_range(farm_id, start_date, end_date)
    |> select([e], type(coalesce(sum(e.amount_cents), 0), :integer))
    |> Repo.one()
  end

  @doc "Returns %{feed: cents, vet: cents, ...} for categories with spending."
  def expenses_by_category(farm_id, start_date, end_date) do
    expenses_in_range(farm_id, start_date, end_date)
    |> group_by([e], e.category)
    |> select([e], {e.category, type(sum(e.amount_cents), :integer)})
    |> Repo.all()
    |> Map.new()
  end

  # --- Budgets ---

  @doc "Sets (or replaces) the planned amount for a category in a month."
  def set_budget(farm_id, attrs) do
    %Budget{farm_id: farm_id}
    |> Budget.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:planned_cents, :updated_at]},
      conflict_target: [:farm_id, :month, :category]
    )
  end

  @doc "Planned vs actual spending per category for the month containing `month`."
  def budget_vs_actual(farm_id, %Date{} = month) do
    first = Date.beginning_of_month(month)
    last = Date.end_of_month(month)

    planned =
      from(b in Budget,
        where: b.farm_id == ^farm_id and b.month == ^first,
        select: {b.category, b.planned_cents}
      )
      |> Repo.all()
      |> Map.new()

    actual = expenses_by_category(farm_id, first, last)

    (Map.keys(planned) ++ Map.keys(actual))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(fn category ->
      p = Map.get(planned, category, 0)
      a = Map.get(actual, category, 0)
      %{category: category, planned_cents: p, actual_cents: a, remaining_cents: p - a}
    end)
  end

  defp expenses_in_range(farm_id, start_date, end_date) do
    from(e in Expense,
      where:
        e.farm_id == ^farm_id and is_nil(e.deleted_at) and e.spent_on >= ^start_date and
          e.spent_on <= ^end_date
    )
  end
end
