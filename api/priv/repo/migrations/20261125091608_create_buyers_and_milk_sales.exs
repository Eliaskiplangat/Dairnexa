defmodule Dairnexa.Repo.Migrations.CreateBuyersAndMilkSales do
  use Ecto.Migration

  def change do
    create table(:buyers, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :kind, :string, null: false, default: "other"
      add :phone, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create index(:buyers, [:farm_id])

    create table(:milk_sales, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :buyer_id, references(:buyers, type: :binary_id, on_delete: :restrict)
      add :sold_on, :date, null: false
      add :litres, :decimal, precision: 10, scale: 2, null: false
      # Money is always stored as integer cents (KES x 100). Never floats.
      add :price_cents, :integer, null: false
      add :amount_cents, :bigint, null: false
      add :paid_cents, :bigint, null: false, default: 0
      add :notes, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:milk_sales, :litres_positive, check: "litres > 0")
    create constraint(:milk_sales, :price_not_negative, check: "price_cents >= 0")

    create constraint(:milk_sales, :paid_within_amount,
             check: "paid_cents >= 0 AND paid_cents <= amount_cents"
           )

    create index(:milk_sales, [:farm_id, :sold_on])
  end
end
