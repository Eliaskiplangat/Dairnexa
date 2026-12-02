defmodule Dairnexa.Repo.Migrations.CreateReproduction do
  use Ecto.Migration

  def change do
    create table(:heat_events, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :animal_id, references(:animals, type: :binary_id, on_delete: :restrict), null: false
      add :observed_on, :date, null: false
      add :notes, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create index(:heat_events, [:farm_id, :animal_id, :observed_on])

    create table(:inseminations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :animal_id, references(:animals, type: :binary_id, on_delete: :restrict), null: false
      add :inseminated_on, :date, null: false
      add :method, :string, null: false
      add :sire, :string
      add :technician, :string
      add :notes, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create index(:inseminations, [:farm_id, :animal_id, :inseminated_on])

    create table(:pregnancy_checks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :animal_id, references(:animals, type: :binary_id, on_delete: :restrict), null: false

      add :insemination_id, references(:inseminations, type: :binary_id, on_delete: :restrict),
        null: false

      add :checked_on, :date, null: false
      add :result, :string, null: false
      add :method, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create index(:pregnancy_checks, [:farm_id, :animal_id])

    create table(:calvings, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :animal_id, references(:animals, type: :binary_id, on_delete: :restrict), null: false
      add :insemination_id, references(:inseminations, type: :binary_id, on_delete: :nilify_all)
      add :calf_id, references(:animals, type: :binary_id, on_delete: :nilify_all)
      add :calved_on, :date, null: false
      add :outcome, :string, null: false, default: "live"
      add :calf_sex, :string
      add :notes, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create index(:calvings, [:farm_id, :animal_id, :calved_on])

    # Reminders are generated from the events above. source_id is the
    # insemination or calving that created them; (source_id, kind) is unique,
    # which makes scheduling safe to retry.
    create table(:reminders, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :animal_id, references(:animals, type: :binary_id, on_delete: :delete_all), null: false
      add :source_id, :binary_id, null: false
      add :kind, :string, null: false
      add :due_on, :date, null: false
      add :status, :string, null: false, default: "pending"
      add :notified_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:reminders, [:source_id, :kind])
    create index(:reminders, [:farm_id, :status, :due_on])
    create index(:reminders, [:animal_id])
  end
end
