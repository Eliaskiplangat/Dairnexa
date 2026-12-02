defmodule Dairnexa.Sales.Buyer do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "buyers" do
    field :sync_cursor, :integer
    field :name, :string
    field :kind, Ecto.Enum, values: [:cooperative, :broker, :household, :other], default: :other
    field :phone, :string
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(buyer, attrs) do
    buyer
    |> cast(attrs, [:id, :name, :kind, :phone])
    |> validate_required([:name])
    |> validate_length(:name, min: 2, max: 100)
    |> assoc_constraint(:farm)
  end
end
