defmodule Dairnexa.Repo.Migrations.CreateAuthTables do
  use Ecto.Migration

  def change do
    # One-time login codes. Only a hash of the code is stored, never the code.
    create table(:otp_codes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :phone, :string, null: false
      add :code_hash, :string, null: false
      add :attempts, :integer, null: false, default: 0
      add :expires_at, :utc_datetime_usec, null: false
      add :consumed_at, :utc_datetime_usec
      timestamps(updated_at: false, type: :utc_datetime_usec)
    end

    create index(:otp_codes, [:phone, :inserted_at])

    # Session tokens. Only a hash is stored, so a database leak cannot be
    # used to log in as someone.
    create table(:session_tokens, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :token_hash, :binary, null: false
      add :device, :string
      add :expires_at, :utc_datetime_usec, null: false
      timestamps(updated_at: false, type: :utc_datetime_usec)
    end

    create unique_index(:session_tokens, [:token_hash])
    create index(:session_tokens, [:user_id])
  end
end
