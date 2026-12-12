defmodule Dairnexa.Sales.SalePayment do
  @moduledoc """
  One payment received for a sale. The ledger is append-only: a payment is
  never edited, so a retried or stale write can never overwrite another one.
  `source` is :manual, :mpesa, or :legacy_sync (a phone that still sends a
  running total; the server records the increase).
  """
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "sale_payments" do
    field :sync_cursor, :integer
    field :amount_cents, :integer
    field :paid_on, :date
    field :source, Ecto.Enum, values: [:manual, :mpesa, :mpesa_reported, :legacy_sync]
    field :receipt, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :sale, Dairnexa.Sales.MilkSale

    timestamps(type: :utc_datetime_usec)
  end
end
