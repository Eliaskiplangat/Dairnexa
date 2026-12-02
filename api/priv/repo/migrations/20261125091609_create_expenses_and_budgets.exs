defmodule Dairnexa.Repo.Migrations.CreateExpensesAndBudgets do
  use Ecto.Migration

  def change do
    create table(:expenses, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :category, :string, null: false
      add :spent_on, :date, null: false
      add :amount_cents, :bigint, null: false
      add :description, :string
      # Optional feed details (a feed purchase is an expense with category "feed")
      add :item, :string
      add :quantity, :decimal, precision: 10, scale: 2
      add :unit, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:expenses, :amount_positive, check: "amount_cents > 0")
    create index(:expenses, [:farm_id, :spent_on])

    create table(:budgets, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :month, :date, null: false
      add :category, :string, null: false
      add :planned_cents, :bigint, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:budgets, :planned_not_negative, check: "planned_cents >= 0")
    create unique_index(:budgets, [:farm_id, :month, :category])
  end
end
