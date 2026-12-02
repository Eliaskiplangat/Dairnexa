defmodule Dairnexa.Notifications.LogAdapter do
  @moduledoc "Development only: prints SMS to the console, including login codes."
  @behaviour Dairnexa.Notifications.Adapter
  require Logger

  @impl true
  def send_sms(phone, body) do
    Logger.info("[SMS to #{phone}] #{body}")
    :ok
  end
end
