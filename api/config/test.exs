import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :dairnexa, Dairnexa.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "dairnexa_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :dairnexa, DairnexaWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "/Uwy1iiDpeDWcI2ogFWmJJnLmybHziJw2hzv+kGs/EAWLaC/uTrHW9Jq6UcTZfTc",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# SMS in tests: deliver messages to the calling process so tests can read them
config :dairnexa, :sms_adapter, Dairnexa.Notifications.TestAdapter

# Oban in tests: jobs are only inserted, never run on their own
config :dairnexa, Oban, testing: :manual, queues: false, plugins: false

# Africa's Talking in tests: requests go to a Req.Test stub, never the network
config :dairnexa, Dairnexa.Notifications.AfricasTalkingAdapter,
  username: "sandbox",
  api_key: "test-key",
  sender_id: nil,
  base_url: "https://api.sandbox.africastalking.com",
  req_options: [plug: {Req.Test, Dairnexa.Notifications.AfricasTalkingAdapter}, retry: false]

# Browser origin used by the CORS tests
config :dairnexa, :cors_origins, ["https://app.example.test"]

# Configure test M-Pesa adapter separately from the Safaricom production adapter
config :dairnexa, :mpesa_adapter, Dairnexa.Payments.TestAdapter

# Secret expected in the M-Pesa callback URL during tests
config :dairnexa, :mpesa_callback_secret, "test-secret"
