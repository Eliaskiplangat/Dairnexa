defmodule Dairnexa.Repo.Migrations.AddObanJobsTable do
  use Ecto.Migration

  def up, do: Oban.Migration.up()

  # version: 1 removes everything Oban created
  def down, do: Oban.Migration.down(version: 1)
end
