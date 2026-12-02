defmodule DairnexaWeb.Plugs.FarmScope do
  @moduledoc """
  For routes under /api/farms/:farm_id. Confirms the signed-in user belongs to
  that farm and assigns `:farm_id` and `:membership`. Non-members get a 404,
  the same as a farm that does not exist, so farm ids cannot be probed.
  Run after `Authenticate`.
  """
  import Plug.Conn
  alias Dairnexa.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    user = conn.assigns.current_user

    with {:ok, farm_id} <- Ecto.UUID.cast(conn.path_params["farm_id"]),
         %Accounts.Membership{} = membership <- Accounts.get_membership(user.id, farm_id) do
      conn
      |> assign(:farm_id, farm_id)
      |> assign(:membership, membership)
    else
      _ ->
        conn
        |> put_status(:not_found)
        |> Phoenix.Controller.json(%{error: "not_found"})
        |> halt()
    end
  end
end
