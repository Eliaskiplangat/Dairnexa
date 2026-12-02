defmodule DairnexaWeb.BuyerController do
  use DairnexaWeb, :controller

  alias Dairnexa.Sales
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_money when action in [:index]
  plug RequirePermission, :manage_money when action in [:create]

  @create_fields ~w(id name kind phone)

  def index(conn, _params) do
    buyers = Sales.list_buyers(conn.assigns.farm_id)
    json(conn, %{buyers: Enum.map(buyers, &buyer_json/1)})
  end

  def create(conn, params) do
    with {:ok, buyer} <-
           Sales.create_buyer(conn.assigns.farm_id, Map.take(params, @create_fields)) do
      conn |> put_status(:created) |> json(%{buyer: buyer_json(buyer)})
    end
  end

  defp buyer_json(buyer) do
    %{id: buyer.id, name: buyer.name, kind: buyer.kind, phone: buyer.phone}
  end
end
