defmodule Dairnexa.Reproduction.PregnancyCheck do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: false}
  @foreign_key_type :binary_id

  schema "pregnancy_checks" do
    field :sync_cursor, :integer
    field :checked_on, :date
    field :result, Ecto.Enum, values: [:pregnant, :not_pregnant]
    field :method, Ecto.Enum, values: [:palpation, :ultrasound, :other]
    field :deleted_at, :utc_datetime_usec

    belongs_to :farm, Dairnexa.Accounts.Farm
    belongs_to :animal, Dairnexa.Herd.Animal
    belongs_to :insemination, Dairnexa.Reproduction.Insemination

    timestamps(type: :utc_datetime_usec)
  end

  # animal_id is not castable: the context copies it from the insemination.
  def changeset(check, attrs) do
    check
    |> cast(attrs, [:id, :insemination_id, :checked_on, :result, :method])
    |> validate_required([:id, :farm_id, :insemination_id, :checked_on, :result])
  end
end
