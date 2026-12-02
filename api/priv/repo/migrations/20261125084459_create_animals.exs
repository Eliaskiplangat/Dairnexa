defmodule Dairnexa.Repo.Migrations.CreateAnimals do
  use Ecto.Migration

  def change do
    create table(:animals, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :tag, :string, null: false
      add :name, :string
      add :breed, :string
      add :date_of_birth, :date
      add :status, :string, null: false, default: "active"
      add :dam_id, references(:animals, type: :binary_id, on_delete: :nilify_all)
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:animals, [:farm_id, :tag], where: "deleted_at IS NULL")
  end
end
