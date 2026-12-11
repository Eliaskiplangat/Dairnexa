defmodule Dairnexa.Repo.Migrations.AddRequestedIpToOtpCodes do
  use Ecto.Migration

  def change do
    alter table(:otp_codes) do
      add :requested_ip, :string
    end

    create index(:otp_codes, [:requested_ip, :inserted_at])
  end
end
