defmodule Dairnexa.Accounts.Membership do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "memberships" do
    field :role, Ecto.Enum, values: [:owner, :worker, :vet, :coop_officer], default: :owner

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :user, Dairnexa.Accounts.User

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(membership, attrs) do
    membership
    |> cast(attrs, [:role])
    |> validate_required([:role, :farm_id, :user_id])
    |> assoc_constraint(:farm)
    |> assoc_constraint(:user)
    |> unique_constraint([:farm_id, :user_id])
  end
end
