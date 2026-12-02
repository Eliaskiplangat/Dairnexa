defmodule Dairnexa.Repo.Migrations.ForceEnglishProfiles do
  use Ecto.Migration

  def up do
    execute "UPDATE users SET language = 'en' WHERE language IS DISTINCT FROM 'en'"
  end

  def down do
    :ok
  end
end
