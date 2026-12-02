defmodule Dairnexa.Sales.MilkSale do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "milk_sales" do
    field :sync_cursor, :integer
    field :sold_on, :date
    field :litres, :decimal
    field :price_cents, :integer
    field :amount_cents, :integer
    field :paid_cents, :integer, default: 0
    field :notes, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :buyer, Dairnexa.Sales.Buyer

    timestamps(type: :utc_datetime_usec)
  end

  # The server computes amount_cents, so a phone can never send a total
  # that disagrees with litres x price.
  def changeset(sale, attrs) do
    sale
    |> cast(attrs, [:id, :buyer_id, :sold_on, :litres, :price_cents, :notes])
    |> validate_required([:id, :farm_id, :sold_on, :litres, :price_cents])
    |> validate_number(:litres, greater_than: 0, less_than: 100_000)
    |> validate_number(:price_cents, greater_than_or_equal_to: 0)
    |> put_amount()
  end

  def payment_changeset(sale, attrs) do
    sale
    |> cast(attrs, [:paid_cents])
    |> validate_required([:paid_cents])
    |> validate_number(:paid_cents,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: sale.amount_cents
    )
  end

  def status(%__MODULE__{paid_cents: paid, amount_cents: amount}) when paid >= amount, do: :paid
  def status(%__MODULE__{paid_cents: 0}), do: :unpaid
  def status(%__MODULE__{}), do: :partial

  defp put_amount(%{valid?: true} = changeset) do
    litres = get_field(changeset, :litres)
    price = get_field(changeset, :price_cents)

    amount =
      litres
      |> Decimal.mult(price)
      |> Decimal.round(0)
      |> Decimal.to_integer()

    put_change(changeset, :amount_cents, amount)
  end

  defp put_amount(changeset), do: changeset
end
