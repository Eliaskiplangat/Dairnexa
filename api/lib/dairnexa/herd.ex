defmodule Dairnexa.Herd do
  import Ecto.Query
  alias Dairnexa.Repo
  alias Dairnexa.Herd.Animal

  def list_animals(farm_id) do
    from(a in Animal, where: a.farm_id == ^farm_id and is_nil(a.deleted_at), order_by: a.tag)
    |> Repo.all()
  end

  def get_animal(farm_id, id) do
    from(a in Animal, where: a.farm_id == ^farm_id and a.id == ^id and is_nil(a.deleted_at))
    |> Repo.one()
  end

  def animal_in_farm?(farm_id, animal_id) do
    from(a in Animal,
      where: a.farm_id == ^farm_id and a.id == ^animal_id and is_nil(a.deleted_at)
    )
    |> Repo.exists?()
  end

  def create_animal(farm_id, attrs) do
    %Animal{farm_id: farm_id}
    |> Animal.changeset(attrs)
    |> check_dam_in_farm(farm_id)
    |> Repo.insert()
  end

  def update_animal(%Animal{} = animal, attrs) do
    animal
    |> Animal.changeset(attrs)
    |> check_dam_in_farm(animal.farm_id)
    |> Repo.update()
  end

  @doc "Soft delete: history is kept and the deletion can sync to phones."
  def delete_animal(%Animal{} = animal) do
    animal
    |> Ecto.Changeset.change(deleted_at: DateTime.utc_now())
    |> Repo.update()
  end

  # A cow's dam must be on the same farm, or farms could probe each other's animals.
  defp check_dam_in_farm(%{valid?: true} = changeset, farm_id) do
    case Ecto.Changeset.get_field(changeset, :dam_id) do
      nil ->
        changeset

      dam_id ->
        if animal_in_farm?(farm_id, dam_id) do
          changeset
        else
          Ecto.Changeset.add_error(changeset, :dam_id, "does not belong to this farm")
        end
    end
  end

  defp check_dam_in_farm(changeset, _farm_id), do: changeset
end
