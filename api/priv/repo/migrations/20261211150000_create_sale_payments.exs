defmodule Dairnexa.Repo.Migrations.CreateSalePayments do
  use Ecto.Migration

  # An append-only ledger of payments received for a sale. milk_sales.paid_cents
  # stays as a cached total: the sum of the sale's non-deleted payments.
  # sync_cursor and its trigger are added now so the table can sync later.
  def up do
    create table(:sale_payments, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all), null: false
      add :sale_id, references(:milk_sales, type: :binary_id, on_delete: :restrict), null: false
      add :amount_cents, :bigint, null: false
      add :paid_on, :date, null: false
      add :source, :string, null: false
      add :receipt, :string
      add :deleted_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:sale_payments, :amount_positive, check: "amount_cents > 0")
    create index(:sale_payments, [:sale_id])
    create unique_index(:sale_payments, [:receipt], where: "receipt IS NOT NULL")

    # Existing payments become one ledger row per sale, so the ledger sum
    # equals the old paid_cents from day one.
    execute """
    INSERT INTO sale_payments
      (id, farm_id, sale_id, amount_cents, paid_on, source, inserted_at, updated_at)
    SELECT gen_random_uuid(), farm_id, id, paid_cents, sold_on, 'legacy_sync', now(), now()
    FROM milk_sales
    WHERE paid_cents > 0
    """

    execute "ALTER TABLE sale_payments ADD COLUMN sync_cursor bigint NOT NULL DEFAULT nextval('sync_cursor_seq')"

    execute "CREATE INDEX sale_payments_farm_id_sync_cursor_index ON sale_payments (farm_id, sync_cursor)"

    execute """
    CREATE TRIGGER sale_payments_set_sync_cursor
    BEFORE INSERT OR UPDATE ON sale_payments
    FOR EACH ROW EXECUTE FUNCTION set_sync_cursor()
    """
  end

  def down do
    drop table(:sale_payments)
  end
end
