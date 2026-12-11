import Config

# Local development only: read api/.env. Production uses real environment
# variables (fly secrets). Real environment variables always win over the file.
if config_env() == :dev do
  env_file = Path.expand("../.env", __DIR__)

  if File.exists?(env_file) do
    env_file
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))
    |> Enum.each(fn line ->
      case String.split(line, "=", parts: 2) do
        [key, value] ->
          key = key |> String.trim() |> String.replace_prefix("export ", "")
          value = value |> String.trim() |> String.trim("\"") |> String.trim("'")

          if System.get_env(key) in [nil, ""], do: System.put_env(key, value)

        _ ->
          :ok
      end
    end)
  end
end

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/dairnexa start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :dairnexa, DairnexaWeb.Endpoint, server: true
end

config :dairnexa, DairnexaWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :dairnexa, Dairnexa.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :dairnexa, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :dairnexa, DairnexaWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :dairnexa, DairnexaWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :dairnexa, DairnexaWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end

# Real SMS through Africa's Talking. Set AT_API_KEY to turn it on:
#   AT_USERNAME   your Africa's Talking username (use "sandbox" for the sandbox)
#   AT_API_KEY    your API key
#   AT_SENDER_ID  optional approved sender id (shown as the sender)
#   AT_ENV        "production" for real sends; anything else uses the sandbox
if config_env() != :test and System.get_env("AT_API_KEY") do
  config :dairnexa, :sms_adapter, Dairnexa.Notifications.AfricasTalkingAdapter

  config :dairnexa, Dairnexa.Notifications.AfricasTalkingAdapter,
    username: System.get_env("AT_USERNAME", "sandbox"),
    api_key: System.fetch_env!("AT_API_KEY"),
    sender_id: System.get_env("AT_SENDER_ID"),
    base_url:
      if(System.get_env("AT_ENV") == "production",
        do: "https://api.africastalking.com",
        else: "https://api.sandbox.africastalking.com"
      )
end

# Browser origins allowed to call the API, comma separated. Example:
#   CORS_ORIGINS=https://app.dairnexa.example
# With none set, no cross-origin browser requests are allowed.
if config_env() != :test and System.get_env("CORS_ORIGINS") do
  config :dairnexa,
         :cors_origins,
         "CORS_ORIGINS"
         |> System.get_env()
         |> String.split(",", trim: true)
         |> Enum.map(&String.trim/1)
end

if config_env() != :test and System.get_env("MPESA_CONSUMER_KEY") do
  config :dairnexa, Dairnexa.Payments.Safaricom,
    consumer_key: System.fetch_env!("MPESA_CONSUMER_KEY"),
    consumer_secret: System.fetch_env!("MPESA_CONSUMER_SECRET"),
    shortcode: System.fetch_env!("MPESA_SHORTCODE"),
    passkey: System.fetch_env!("MPESA_PASSKEY"),
    callback_url: System.fetch_env!("MPESA_CALLBACK_URL"),
    base_url:
      if(System.get_env("MPESA_ENV") == "production",
        do: "https://api.safaricom.co.ke",
        else: "https://sandbox.safaricom.co.ke"
      )

  # Daraja does not sign callbacks, so the callback URL must end in this secret:
  #   MPESA_CALLBACK_URL=https://<host>/api/mpesa/callback/<MPESA_CALLBACK_SECRET>
  config :dairnexa, :mpesa_callback_secret, System.fetch_env!("MPESA_CALLBACK_SECRET")

  config :dairnexa, :mpesa_adapter, Dairnexa.Payments.Safaricom
end

# On Fly, the real client address arrives in fly-client-ip. Only trusted there:
# elsewhere the header could be forged, so the socket address is used.
if System.get_env("FLY_APP_NAME") do
  config :dairnexa, :client_ip_header, "fly-client-ip"
end
