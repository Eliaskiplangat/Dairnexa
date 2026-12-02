defmodule Dairnexa.Repo.Migrations.CreateSmsDeliveries do
  use Ecto.Migration

  # A log of the SMS we send, and the guard against sending the same one twice:
  # dedupe_key is unique. Login codes are never logged here.
  def change do
    create table(:sms_deliveries, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all)
      add :user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :phone, :string, null: false
      add :kind, :string, null: false
      add :dedupe_key, :string, null: false
      add :body, :text, null: false
      add :status, :string, null: false
      add :error, :string
      add :sent_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:sms_deliveries, [:dedupe_key])
    create index(:sms_deliveries, [:farm_id, :inserted_at])
  end
end
