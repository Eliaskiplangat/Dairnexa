defmodule Dairnexa.Repo.Migrations.CreateMpesaTransactions do
  use Ecto.Migration

  def change do
    create table(:mpesa_transactions, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :sale_id, references(:milk_sales, type: :binary_id, on_delete: :nilify_all)
      add :phone, :string, null: false
      add :amount_cents, :integer, null: false
      add :merchant_request_id, :string
      add :checkout_request_id, :string, null: false
      add :receipt, :string
      add :status, :string, null: false, default: "pending"
      add :result_code, :integer
      add :result_desc, :text
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:mpesa_transactions, [:checkout_request_id])
    create unique_index(:mpesa_transactions, [:receipt], where: "receipt IS NOT NULL")
    create index(:mpesa_transactions, [:farm_id, :inserted_at])
    create index(:mpesa_transactions, [:sale_id, :inserted_at])
  end
end
