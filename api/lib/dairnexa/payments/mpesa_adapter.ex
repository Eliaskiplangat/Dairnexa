defmodule Dairnexa.Payments.MpesaAdapter do
  @callback initiate(map()) :: {:ok, map()} | {:error, term()}
end
