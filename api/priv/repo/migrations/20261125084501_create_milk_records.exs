defmodule Dairnexa.Repo.Migrations.CreateMilkRecords do
  use Ecto.Migration

  def change do
    create table(:milk_records, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :animal_id, references(:animals, type: :binary_id, on_delete: :restrict)
      add :recorded_on, :date, null: false
      add :session, :string, null: false
      add :litres, :decimal, precision: 8, scale: 2, null: false
      add :notes, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:milk_records, :litres_positive, check: "litres >= 0")
    create index(:milk_records, [:farm_id, :recorded_on])
    create index(:milk_records, [:animal_id, :recorded_on])
  end
end
