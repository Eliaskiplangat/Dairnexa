defmodule Dairnexa.Accounts.Farm do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "farms" do
    field :name, :string
    field :location, :string

    has_many :memberships, Dairnexa.Accounts.Membership
    has_many :animals, Dairnexa.Herd.Animal

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(farm, attrs) do
    farm
    |> cast(attrs, [:name, :location])
    |> validate_required([:name])
    |> validate_length(:name, min: 2, max: 100)
  end
end
