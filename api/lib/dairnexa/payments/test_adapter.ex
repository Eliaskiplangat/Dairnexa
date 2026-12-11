defmodule Dairnexa.Payments.TestAdapter do
  @behaviour Dairnexa.Payments.MpesaAdapter

  @impl true
  def initiate(request) do
    send(self(), {:mpesa_initiated, request})

    {:ok,
     %{
       "MerchantRequestID" => "test-merchant-request",
       "CheckoutRequestID" => "test-" <> Ecto.UUID.generate(),
       "ResponseCode" => "0",
       "ResponseDescription" => "Success"
     }}
  end
end
