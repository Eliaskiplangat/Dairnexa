defmodule Dairnexa.Notifications.NullAdapter do
  @moduledoc """
  The default when no adapter is configured. Drops the message and never logs
  its body, so login codes cannot leak into production logs.
  """
  @behaviour Dairnexa.Notifications.Adapter
  require Logger

  @impl true
  def send_sms(phone, _body) do
    Logger.warning("No SMS adapter configured; message to #{phone} was dropped")
    :ok
  end
end
