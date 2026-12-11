defmodule Dairnexa.Payments.Safaricom do
  @behaviour Dairnexa.Payments.MpesaAdapter

  @impl true
  def initiate(request) do
    with {:ok, config} <- config(),
         {:ok, token} <- access_token(config),
         timestamp <- timestamp(),
         password <- password(config.shortcode, config.passkey, timestamp),
         {:ok, response} <- stk_push(config, token, password, timestamp, request) do
      case response do
        %{"ResponseCode" => "0", "CheckoutRequestID" => checkout} when is_binary(checkout) ->
          {:ok, response}

        response ->
          {:error,
           {:daraja,
            response["errorMessage"] || response["ResponseDescription"] || "STK Push failed"}}
      end
    end
  end

  defp config do
    config = Application.get_env(:dairnexa, __MODULE__, [])

    with consumer_key when is_binary(consumer_key) <- Keyword.get(config, :consumer_key),
         consumer_secret when is_binary(consumer_secret) <- Keyword.get(config, :consumer_secret),
         shortcode when is_binary(shortcode) <- Keyword.get(config, :shortcode),
         passkey when is_binary(passkey) <- Keyword.get(config, :passkey),
         callback_url when is_binary(callback_url) <- Keyword.get(config, :callback_url) do
      {:ok,
       %{
         consumer_key: consumer_key,
         consumer_secret: consumer_secret,
         shortcode: shortcode,
         passkey: passkey,
         callback_url: callback_url,
         base_url: Keyword.get(config, :base_url, "https://sandbox.safaricom.co.ke")
       }}
    else
      _ -> {:error, :mpesa_not_configured}
    end
  end

  defp access_token(config) do
    case Req.post(
           config.base_url <> "/oauth/v1/generate?grant_type=client_credentials",
           auth: {:basic, "#{config.consumer_key}:#{config.consumer_secret}"},
           retry: false
         ) do
      {:ok, %{status: 200, body: %{"access_token" => token}}} -> {:ok, token}
      {:ok, response} -> {:error, {:mpesa_oauth_failed, response.status}}
      {:error, reason} -> {:error, {:mpesa_oauth_failed, reason}}
    end
  end

  defp stk_push(config, token, password, timestamp, request) do
    amount = div(request.amount_cents, 100)

    case Req.post(
           config.base_url <> "/mpesa/stkpush/v1/processrequest",
           auth: {:bearer, token},
           json: %{
             BusinessShortCode: config.shortcode,
             Password: password,
             Timestamp: timestamp,
             TransactionType: "CustomerPayBillOnline",
             Amount: amount,
             PartyA: request.phone,
             PartyB: config.shortcode,
             PhoneNumber: request.phone,
             CallBackURL: config.callback_url,
             AccountReference: request.account_reference,
             TransactionDesc: request.transaction_desc
           },
           retry: false
         ) do
      {:ok, %{status: status, body: body}} when status in 200..299 -> {:ok, body}
      {:ok, response} -> {:error, {:daraja_http, response.status, response.body}}
      {:error, reason} -> {:error, {:daraja_network, reason}}
    end
  end

  defp timestamp do
    now = DateTime.utc_now()
    Calendar.strftime(now, "%Y%m%d%H%M%S")
  end

  defp password(shortcode, passkey, timestamp) do
    Base.encode64(shortcode <> passkey <> timestamp)
  end
end
