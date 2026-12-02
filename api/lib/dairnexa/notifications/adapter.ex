defmodule Dairnexa.Notifications.Adapter do
  @moduledoc "Behaviour every SMS provider implements (Africa's Talking comes later)."
  @callback send_sms(phone :: String.t(), body :: String.t()) :: :ok | {:error, term()}
end
