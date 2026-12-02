defmodule Dairnexa.Repo.Migrations.CreateFarmsUsersMemberships do
  use Ecto.Migration

  def change do
    create table(:farms, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :location, :string
      timestamps(type: :utc_datetime_usec)
    end

    create table(:users, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :phone, :string, null: false
      add :name, :string
      add :language, :string, null: false, default: "en"
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:users, [:phone])

    create table(:memberships, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :role, :string, null: false, default: "owner"
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:memberships, [:farm_id, :user_id])
  end
end
