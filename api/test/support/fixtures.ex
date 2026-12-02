defmodule Dairnexa.Fixtures do
  alias Dairnexa.{Accounts, Herd}

  def unique_phone do
    n = System.unique_integer([:positive]) |> rem(1_000_000) |> Integer.to_string()
    "0712" <> String.pad_leading(n, 6, "0")
  end

  def user_fixture(attrs \\ %{}) do
    {:ok, user} = attrs |> Enum.into(%{phone: unique_phone()}) |> Accounts.register_user()
    user
  end

  def farm_fixture(user \\ nil, attrs \\ %{}) do
    user = user || user_fixture()
    {:ok, %{farm: farm}} = Accounts.create_farm(user, Enum.into(attrs, %{name: "Test Farm"}))
    farm
  end

  def animal_fixture(farm, attrs \\ %{}) do
    tag = "T" <> Integer.to_string(System.unique_integer([:positive]))
    {:ok, animal} = Herd.create_animal(farm.id, Enum.into(attrs, %{tag: tag}))
    animal
  end
end
