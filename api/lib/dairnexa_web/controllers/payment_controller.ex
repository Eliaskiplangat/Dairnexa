defmodule DairnexaWeb.PaymentController do
  use DairnexaWeb, :controller

  alias Dairnexa.Payments
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :manage_money when action in [:initiate, :status]

  def initiate(conn, %{"id" => sale_id} = params) do
    with {:ok, cents} <- parse_cents(params["amount_cents"]),
         {:ok, transaction} <- Payments.initiate(conn.assigns.farm_id, sale_id, params["phone"], cents) do
      json(conn, %{transaction: transaction_json(transaction)})
    end
  end

  def status(conn, %{"checkout_request_id" => checkout_id}) do
    case Payments.get(conn.assigns.farm_id, checkout_id) do
      nil -> {:error, :not_found}
      transaction -> json(conn, %{transaction: transaction_json(transaction)})
    end
  end

  def callback(conn, params) do
    case Payments.callback(params) do
      {:ok, _transaction} ->
        json(conn, %{"ResultCode" => 0, "ResultDesc" => "Accepted"})
      {:error, _reason} ->
        json(conn, %{"ResultCode" => 0, "ResultDesc" => "Accepted"})
    end
  end

  defp parse_cents(value) when is_integer(value), do: {:ok, value}
  defp parse_cents(value) when is_binary(value) do
    case Integer.parse(value) do
      {cents, ""} -> {:ok, cents}
      _ -> {:error, {:invalid, "amount_cents", "must be a whole number of cents"}}
    end
  end
  defp parse_cents(_), do: {:error, {:invalid, "amount_cents", "must be a whole number of cents"}}

  defp transaction_json(transaction) do
    %{
      id: transaction.id,
      sale_id: transaction.sale_id,
      phone: transaction.phone,
      amount_cents: transaction.amount_cents,
      merchant_request_id: transaction.merchant_request_id,
      checkout_request_id: transaction.checkout_request_id,
      receipt: transaction.receipt,
      status: transaction.status,
      result_code: transaction.result_code,
      result_desc: transaction.result_desc
    }
  end
end
