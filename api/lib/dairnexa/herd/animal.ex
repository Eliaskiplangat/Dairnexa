defmodule Dairnexa.Herd.Animal do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "animals" do
    field :sync_cursor, :integer
    field :tag, :string
    field :name, :string
    field :breed, :string
    field :date_of_birth, :date
    field :status, Ecto.Enum, values: [:active, :dry, :sold, :dead], default: :active
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :dam, __MODULE__

    timestamps(type: :utc_datetime_usec)
  end

  # :id is castable so an offline phone can create the animal with its own UUID.
  def changeset(animal, attrs) do
    animal
    |> cast(attrs, [:id, :tag, :name, :breed, :date_of_birth, :status, :dam_id])
    |> validate_required([:tag])
    |> validate_length(:tag, max: 50)
    |> unique_constraint(:tag,
      name: :animals_farm_id_tag_index,
      message: "already used on this farm"
    )
    |> assoc_constraint(:farm)
  end
end
