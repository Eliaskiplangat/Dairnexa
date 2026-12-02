defmodule DairnexaWeb.SaleController do
  use DairnexaWeb, :controller

  alias Dairnexa.Sales
  alias DairnexaWeb.Params
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :view_money when action in [:index]
  plug RequirePermission, :manage_money when action in [:create, :pay, :delete]

  @create_fields ~w(id buyer_id sold_on litres price_cents notes)

  @doc "GET /sales?from=YYYY-MM-DD&to=YYYY-MM-DD (defaults to this month)"
  def index(conn, params) do
    with {:ok, start_date, end_date} <- Params.range(params) do
      farm_id = conn.assigns.farm_id

      json(conn, %{
        from: start_date,
        to: end_date,
        sales: farm_id |> Sales.list_sales(start_date, end_date) |> Enum.map(&sale_json/1),
        total_income_cents: Sales.total_income(farm_id, start_date, end_date),
        outstanding_cents: Sales.outstanding_cents(farm_id)
      })
    end
  end

  def create(conn, params) do
    with {:ok, sale} <- Sales.record_sale(conn.assigns.farm_id, Map.take(params, @create_fields)) do
      conn |> put_status(:created) |> json(%{sale: sale_json(sale)})
    end
  end

  @doc "POST /sales/:id/payments with amount_cents"
  def pay(conn, %{"id" => id} = params) do
    with {:ok, cents} <- parse_cents(params["amount_cents"]),
         {:ok, sale} <- fetch(conn, id),
         {:ok, updated} <- Sales.record_payment(sale, cents) do
      json(conn, %{sale: sale_json(updated)})
    end
  end

  def delete(conn, %{"id" => id}) do
    with {:ok, sale} <- fetch(conn, id),
         {:ok, _} <- Sales.delete_sale(sale) do
      send_resp(conn, :no_content, "")
    end
  end

  defp fetch(conn, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         %Sales.MilkSale{} = sale <- Sales.get_sale(conn.assigns.farm_id, uuid) do
      {:ok, sale}
    else
      _ -> {:error, :not_found}
    end
  end

  defp parse_cents(value) when is_integer(value), do: {:ok, value}

  defp parse_cents(value) when is_binary(value) do
    case Integer.parse(value) do
      {cents, ""} -> {:ok, cents}
      _ -> invalid_cents()
    end
  end

  defp parse_cents(_), do: invalid_cents()

  defp invalid_cents,
    do: {:error, {:invalid, "amount_cents", "must be a whole number of cents"}}

  defp sale_json(sale) do
    %{
      id: sale.id,
      buyer_id: sale.buyer_id,
      sold_on: sale.sold_on,
      litres: Decimal.to_string(sale.litres, :normal),
      price_cents: sale.price_cents,
      amount_cents: sale.amount_cents,
      paid_cents: sale.paid_cents,
      status: Sales.status(sale),
      notes: sale.notes
    }
  end
end
