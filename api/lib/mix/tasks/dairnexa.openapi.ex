defmodule Mix.Tasks.Dairnexa.Openapi do
  @shortdoc "Writes docs/openapi.json from the API description"
  @moduledoc """
  Regenerates `docs/openapi.json`. Run it whenever the API changes; a test fails
  if the committed file is out of date.

      mix dairnexa.openapi
  """
  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("compile")

    path = Path.expand("../docs/openapi.json", File.cwd!())
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Jason.encode!(DairnexaWeb.ApiSpec.spec(), pretty: true) <> "\n")

    Mix.shell().info("Wrote #{path}")
  end
end
