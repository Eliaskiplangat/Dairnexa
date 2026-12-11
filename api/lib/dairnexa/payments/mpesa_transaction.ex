defmodule Dairnexa.Payments.MpesaTransaction do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "mpesa_transactions" do
    field :phone, :string
    field :amount_cents, :integer
    field :merchant_request_id, :string
    field :checkout_request_id, :string
    field :receipt, :string
    field :status, :string, default: "pending"
    field :result_code, :integer
    field :result_desc, :string

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :sale, Dairnexa.Sales.MilkSale

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(transaction, attrs) do
    transaction
    |> cast(attrs, [
      :farm_id,
      :sale_id,
      :phone,
      :amount_cents,
      :merchant_request_id,
      :checkout_request_id,
      :receipt,
      :status,
      :result_code,
      :result_desc
    ])
    |> validate_required([
      :farm_id,
      :sale_id,
      :phone,
      :amount_cents,
      :checkout_request_id,
      :status
    ])
    |> validate_number(:amount_cents, greater_than: 0)
    |> unique_constraint(:checkout_request_id)
    |> unique_constraint(:receipt)
  end
end
