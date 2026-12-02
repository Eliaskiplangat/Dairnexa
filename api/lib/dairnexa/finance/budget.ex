defmodule Dairnexa.Finance.Budget do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "budgets" do
    field :month, :date
    field :category, Ecto.Enum, values: Dairnexa.Finance.Expense.categories()
    field :planned_cents, :integer

    belongs_to :farm, Dairnexa.Accounts.Farm

    timestamps(type: :utc_datetime_usec)
  end

  # Any date in the month is accepted; it is normalized to the 1st.
  def changeset(budget, attrs) do
    budget
    |> cast(attrs, [:month, :category, :planned_cents])
    |> validate_required([:farm_id, :month, :category, :planned_cents])
    |> update_change(:month, &Date.beginning_of_month/1)
    |> validate_number(:planned_cents, greater_than_or_equal_to: 0)
  end
end
