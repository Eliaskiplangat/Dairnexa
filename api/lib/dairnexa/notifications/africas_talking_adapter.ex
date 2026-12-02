defmodule Dairnexa.Notifications.AfricasTalkingAdapter do
  @moduledoc """
  Sends SMS through Africa's Talking.

  Configured from environment variables in config/runtime.exs (see
  docs/sms-setup.md). Africa's Talking answers each recipient with a status
  code: 100 (processed), 101 (sent) and 102 (queued) count as success.
  """
  @behaviour Dairnexa.Notifications.Adapter

  @success_codes [100, 101, 102]

  @impl true
  def send_sms(phone, body), do: send_sms(phone, body, config())

  @doc false
  def send_sms(phone, body, config) do
    with {:ok, username} <- fetch(config, :username),
         {:ok, api_key} <- fetch(config, :api_key) do
      base_url = Keyword.get(config, :base_url, "https://api.africastalking.com")

      form =
        [username: username, to: phone, message: body]
        |> maybe_put(:from, Keyword.get(config, :sender_id))

      request =
        [
          form: form,
          headers: [{"apiKey", api_key}, {"accept", "application/json"}]
        ] ++ Keyword.get(config, :req_options, [])

      case Req.post(base_url <> "/version1/messaging", request) do
        {:ok, %Req.Response{status: status, body: response}} when status in 200..299 ->
          parse(response)

        {:ok, %Req.Response{status: status}} ->
          {:error, {:http, status}}

        {:error, exception} ->
          {:error, {:transport, Exception.message(exception)}}
      end
    end
  end

  defp parse(%{"SMSMessageData" => %{"Recipients" => [_ | _] = recipients}}) do
    case Enum.find(recipients, &(&1["statusCode"] not in @success_codes)) do
      nil -> :ok
      rejected -> {:error, {:rejected, rejected["status"] || "unknown"}}
    end
  end

  # No recipients means nothing was sent; the message field says why.
  defp parse(%{"SMSMessageData" => %{"Message" => message}}), do: {:error, {:rejected, message}}
  defp parse(_other), do: {:error, :unexpected_response}

  defp fetch(config, key) do
    case Keyword.get(config, key) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _ -> {:error, :not_configured}
    end
  end

  defp maybe_put(list, _key, nil), do: list
  defp maybe_put(list, _key, ""), do: list
  defp maybe_put(list, key, value), do: Keyword.put(list, key, value)

  defp config, do: Application.get_env(:dairnexa, __MODULE__, [])
end
