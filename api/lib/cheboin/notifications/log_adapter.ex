defmodule Cheboin.Notifications.LogAdapter do
  @moduledoc "Development only: prints SMS to the console, including login codes."
  @behaviour Cheboin.Notifications.Adapter
  require Logger

  @impl true
  def send_sms(phone, body) do
    Logger.info("[SMS to #{phone}] #{body}")
    :ok
  end
end
