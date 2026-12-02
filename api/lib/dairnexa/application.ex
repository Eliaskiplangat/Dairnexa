defmodule Dairnexa.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      DairnexaWeb.Telemetry,
      Dairnexa.Repo,
      {DNSCluster, query: Application.get_env(:dairnexa, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Dairnexa.PubSub},
      # Start a worker by calling: Dairnexa.Worker.start_link(arg)
      # {Dairnexa.Worker, arg},
      {Oban, Application.fetch_env!(:dairnexa, Oban)},
      # Start to serve requests, typically the last entry
      DairnexaWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Dairnexa.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    DairnexaWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
