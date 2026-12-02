defmodule DairnexaWeb.Plugs.RequirePermission do
  @moduledoc """
  Used in controllers, after `FarmScope`:

      plug DairnexaWeb.Plugs.RequirePermission, :edit_herd when action in [:create, :update]

  Responds 403 when the member's role lacks the permission. A typo in the
  permission name fails at compile time.
  """
  import Plug.Conn
  alias Dairnexa.Accounts.Permissions

  def init(action) do
    if action in Permissions.actions() do
      action
    else
      raise ArgumentError, "unknown permission #{inspect(action)}"
    end
  end

  def call(conn, action) do
    if Permissions.can?(conn.assigns.membership.role, action) do
      conn
    else
      conn
      |> put_status(:forbidden)
      |> Phoenix.Controller.json(%{error: "forbidden"})
      |> halt()
    end
  end
end
