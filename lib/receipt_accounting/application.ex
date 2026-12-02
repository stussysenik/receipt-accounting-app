defmodule ReceiptAccounting.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ReceiptAccountingWeb.Telemetry,
      ReceiptAccounting.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:receipt_accounting, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster,
       query: Application.get_env(:receipt_accounting, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: ReceiptAccounting.PubSub},
      # Start a worker by calling: ReceiptAccounting.Worker.start_link(arg)
      # {ReceiptAccounting.Worker, arg},
      # Start to serve requests, typically the last entry
      ReceiptAccountingWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: ReceiptAccounting.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    ReceiptAccountingWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
