defmodule Dairnexa.Repo.Migrations.AddSyncCursors do
  use Ecto.Migration

  # Every table a phone can sync. A trigger stamps each insert and update
  # with the next value of one shared sequence, so phones can ask for
  # "everything after cursor N" and never rely on their own (drifting) clocks.
  # Soft deletes are updates, so deletions get a cursor too (tombstones).
  @tables ~w(animals milk_records buyers milk_sales expenses heat_events inseminations pregnancy_checks calvings reminders)

  def up do
    execute "CREATE SEQUENCE sync_cursor_seq"

    execute """
    CREATE FUNCTION set_sync_cursor() RETURNS trigger AS $$
    BEGIN
      NEW.sync_cursor := nextval('sync_cursor_seq');
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """

    for table <- @tables do
      execute "ALTER TABLE #{table} ADD COLUMN sync_cursor bigint NOT NULL DEFAULT nextval('sync_cursor_seq')"
      execute "CREATE INDEX #{table}_farm_id_sync_cursor_index ON #{table} (farm_id, sync_cursor)"

      execute """
      CREATE TRIGGER #{table}_set_sync_cursor
      BEFORE INSERT OR UPDATE ON #{table}
      FOR EACH ROW EXECUTE FUNCTION set_sync_cursor()
      """
    end
  end

  def down do
    for table <- @tables do
      execute "DROP TRIGGER #{table}_set_sync_cursor ON #{table}"
      execute "DROP INDEX #{table}_farm_id_sync_cursor_index"
      execute "ALTER TABLE #{table} DROP COLUMN sync_cursor"
    end

    execute "DROP FUNCTION set_sync_cursor()"
    execute "DROP SEQUENCE sync_cursor_seq"
  end
end
