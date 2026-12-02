# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :dairnexa,
  ecto_repos: [Dairnexa.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :dairnexa, DairnexaWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: DairnexaWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Dairnexa.PubSub,
  live_view: [signing_salt: "c2DiTbu/"]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Background jobs (Oban keeps its queue in Postgres)
config :dairnexa, Oban,
  engine: Oban.Engines.Basic,
  repo: Dairnexa.Repo,
  queues: [default: 10, sms: 5],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    {Oban.Plugins.Cron,
     crontab: [
       # 05:00 UTC is 08:00 in Kenya: text farmers their reminders for the day
       {"0 5 * * *", Dairnexa.Workers.ReminderDispatcher}
     ]}
  ]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
