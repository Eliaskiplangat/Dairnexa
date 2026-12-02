defmodule DairnexaWeb.AnimalController do
  use DairnexaWeb, :controller

  alias Dairnexa.Herd
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_herd when action in [:index, :show]
  plug RequirePermission, :edit_herd when action in [:create, :update]
  plug RequirePermission, :delete_animal when action in [:delete]

  # The client may supply `id` on create (offline phones generate their own),
  # but it can never be changed afterwards.
  @create_fields ~w(id tag name breed date_of_birth status dam_id)
  @update_fields ~w(tag name breed date_of_birth status dam_id)

  def index(conn, _params) do
    animals = Herd.list_animals(conn.assigns.farm_id)
    json(conn, %{animals: Enum.map(animals, &animal_json/1)})
  end

  def show(conn, %{"id" => id}) do
    with {:ok, animal} <- fetch(conn, id) do
      json(conn, %{animal: animal_json(animal)})
    end
  end

  def create(conn, params) do
    with {:ok, animal} <-
           Herd.create_animal(conn.assigns.farm_id, Map.take(params, @create_fields)) do
      conn |> put_status(:created) |> json(%{animal: animal_json(animal)})
    end
  end

  def update(conn, %{"id" => id} = params) do
    with {:ok, animal} <- fetch(conn, id),
         {:ok, updated} <- Herd.update_animal(animal, Map.take(params, @update_fields)) do
      json(conn, %{animal: animal_json(updated)})
    end
  end

  def delete(conn, %{"id" => id}) do
    with {:ok, animal} <- fetch(conn, id),
         {:ok, _} <- Herd.delete_animal(animal) do
      send_resp(conn, :no_content, "")
    end
  end

  defp fetch(conn, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         %Herd.Animal{} = animal <- Herd.get_animal(conn.assigns.farm_id, uuid) do
      {:ok, animal}
    else
      _ -> {:error, :not_found}
    end
  end

  defp animal_json(animal) do
    %{
      id: animal.id,
      tag: animal.tag,
      name: animal.name,
      breed: animal.breed,
      date_of_birth: animal.date_of_birth,
      status: animal.status,
      dam_id: animal.dam_id,
      updated_at: animal.updated_at
    }
  end
end
