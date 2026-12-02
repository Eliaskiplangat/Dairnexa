defmodule DairnexaWeb.FarmController do
  use DairnexaWeb, :controller

  alias Dairnexa.Accounts
  alias DairnexaWeb.Errors

  def index(conn, _params) do
    farms =
      conn.assigns.current_user
      |> Accounts.list_farms_with_roles()
      |> Enum.map(fn {farm, role} -> farm_json(farm, role) end)

    json(conn, %{farms: farms})
  end

  def create(conn, params) do
    attrs = Map.take(params, ["name", "location"])

    case Accounts.create_farm(conn.assigns.current_user, attrs) do
      {:ok, %{farm: farm}} ->
        conn |> put_status(:created) |> json(%{farm: farm_json(farm, :owner)})

      {:error, _step, changeset, _changes} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: Errors.changeset_errors(changeset)})
    end
  end

  def show(conn, _params) do
    farm = Accounts.get_farm(conn.assigns.farm_id)
    json(conn, %{farm: farm_json(farm, conn.assigns.membership.role)})
  end

  defp farm_json(farm, role) do
    %{id: farm.id, name: farm.name, location: farm.location, role: role}
  end
end
