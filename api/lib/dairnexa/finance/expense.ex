defmodule Dairnexa.Finance.Expense do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  @categories [:feed, :vet, :labour, :transport, :other]

  schema "expenses" do
    field :sync_cursor, :integer
    field :category, Ecto.Enum, values: @categories
    field :spent_on, :date
    field :amount_cents, :integer
    field :description, :string
    field :item, :string
    field :quantity, :decimal
    field :unit, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm

    timestamps(type: :utc_datetime_usec)
  end

  def categories, do: @categories

  def changeset(expense, attrs) do
    expense
    |> cast(attrs, [
      :id,
      :category,
      :spent_on,
      :amount_cents,
      :description,
      :item,
      :quantity,
      :unit
    ])
    |> validate_required([:id, :farm_id, :category, :spent_on, :amount_cents])
    |> validate_number(:amount_cents, greater_than: 0)
    |> validate_number(:quantity, greater_than: 0)
  end
end
