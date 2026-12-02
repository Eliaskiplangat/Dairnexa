defmodule Dairnexa.HerdDamTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Herd

  setup do
    {:ok, farm: farm_fixture()}
  end

  test "accepts a dam from the same farm", %{farm: farm} do
    dam = animal_fixture(farm)
    assert {:ok, calf} = Herd.create_animal(farm.id, %{tag: "C001", dam_id: dam.id})
    assert calf.dam_id == dam.id
  end

  test "rejects a dam from another farm", %{farm: farm} do
    other_dam = animal_fixture(farm_fixture())
    assert {:error, changeset} = Herd.create_animal(farm.id, %{tag: "C001", dam_id: other_dam.id})
    assert "does not belong to this farm" in errors_on(changeset).dam_id
  end

  test "rejects changing the dam to another farm's animal", %{farm: farm} do
    animal = animal_fixture(farm)
    other_dam = animal_fixture(farm_fixture())
    assert {:error, changeset} = Herd.update_animal(animal, %{dam_id: other_dam.id})
    assert "does not belong to this farm" in errors_on(changeset).dam_id
  end
end
