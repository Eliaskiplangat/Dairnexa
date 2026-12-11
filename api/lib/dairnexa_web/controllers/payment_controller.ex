defmodule DairnexaWeb.PaymentController do
  use DairnexaWeb, :controller

  alias Dairnexa.Payments
  alias DairnexaWeb.Plugs.RequirePermission

  action_fallback DairnexaWeb.FallbackController

  plug RequirePermission, :manage_money when action in [:initiate, :status]

  @ack %{"ResultCode" => 0, "ResultDesc" => "Accepted"}

  def initiate(conn, %{"id" => sale_id} = params) do
    with {:ok, cents} <- parse_cents(params["amount_cents"]),
         {:ok, transaction} <-
           Payments.initiate(conn.assigns.farm_id, sale_id, params["phone"], cents) do
      json(conn, %{transaction: transaction_json(transaction)})
    end
  end

  def status(conn, %{"checkout_request_id" => checkout_id}) do
    case Payments.get(conn.assigns.farm_id, checkout_id) do
      nil -> {:error, :not_found}
      transaction -> json(conn, %{transaction: transaction_json(transaction)})
    end
  end

  @doc """
  Safaricom's callback. Daraja does not sign callbacks, so the URL carries a
  secret. A wrong secret gets a 404 (the endpoint looks like it does not
  exist). A right secret always gets a 200, so Safaricom does not retry
  callbacks we have already recorded.
  """
  def callback(conn, %{"secret" => secret} = params) do
    if valid_secret?(secret) do
      _ = Payments.callback(params)
      json(conn, @ack)
    else
      conn |> put_status(:not_found) |> json(%{error: "not_found"})
    end
  end

  defp valid_secret?(secret) when is_binary(secret) do
    case Application.get_env(:dairnexa, :mpesa_callback_secret) do
      expected when is_binary(expected) and expected != "" ->
        Plug.Crypto.secure_compare(expected, secret)

      _ ->
        false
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
