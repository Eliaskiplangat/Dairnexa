defmodule Cheboin.Notifications do
  @moduledoc "Sends SMS through whichever adapter is configured."

  def send_sms(phone, body), do: adapter().send_sms(phone, body)

  defp adapter do
    Application.get_env(:cheboin, :sms_adapter, Cheboin.Notifications.NullAdapter)
  end
end
