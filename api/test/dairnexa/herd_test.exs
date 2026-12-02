defmodule Dairnexa.HerdTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Herd

  setup do
    {:ok, farm: farm_fixture()}
  end

  test "creates and lists animals for a farm", %{farm: farm} do
    {:ok, animal} =
      Herd.create_animal(farm.id, %{tag: "A001", name: "Chepkoech", breed: "Friesian"})

    assert animal.status == :active
    assert [%{tag: "A001"}] = Herd.list_animals(farm.id)
  end

  test "a farm cannot see another farm's animals", %{farm: farm} do
    _ = animal_fixture(farm_fixture())
    assert Herd.list_animals(farm.id) == []
  end

  test "tags are unique within a farm but reusable across farms", %{farm: farm} do
    {:ok, _} = Herd.create_animal(farm.id, %{tag: "A001"})
    {:error, changeset} = Herd.create_animal(farm.id, %{tag: "A001"})
    assert "already used on this farm" in errors_on(changeset).tag

    assert {:ok, _} = Herd.create_animal(farm_fixture().id, %{tag: "A001"})
  end

  test "soft delete hides the animal and frees its tag", %{farm: farm} do
    {:ok, animal} = Herd.create_animal(farm.id, %{tag: "A001"})
    {:ok, _} = Herd.delete_animal(animal)

    assert Herd.list_animals(farm.id) == []
    assert Herd.get_animal(farm.id, animal.id) == nil
    assert {:ok, _} = Herd.create_animal(farm.id, %{tag: "A001"})
  end

  test "accepts string-keyed params (as a controller would send)", %{farm: farm} do
    assert {:ok, _} = Herd.create_animal(farm.id, %{"tag" => "A009", "status" => "dry"})
  end
end
