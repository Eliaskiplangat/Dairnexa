defmodule Dairnexa.Notifications.TestAdapter do
  @moduledoc """
  Test SMS adapter: sends the message to the calling process.
  Texts to +254700000000 fail, so tests can exercise the failure path.
  """
  @behaviour Dairnexa.Notifications.Adapter

  @impl true
  def send_sms("+254700000000", _body), do: {:error, :simulated_failure}

  def send_sms(phone, body) do
    send(self(), {:sms_sent, phone, body})
    :ok
  end
end
