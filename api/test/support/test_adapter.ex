defmodule Cheboin.Notifications.TestAdapter do
  @moduledoc "Test SMS adapter: sends the message to the calling process."
  @behaviour Cheboin.Notifications.Adapter

  @impl true
  def send_sms(phone, body) do
    send(self(), {:sms_sent, phone, body})
    :ok
  end
end
