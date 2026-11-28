#!/usr/bin/env bash
set -euo pipefail

# Run from api/, on a branch that already has the sync work merged.
if [ ! -f mix.exs ] || [ ! -f lib/cheboin/sync/mutations.ex ]; then
  echo "ERROR: run this from the api/ folder, on a branch that already has the sync work merged."
  exit 1
fi

mkdir -p test/cheboin

# ---------------------------------------------------------------
# A new sale may carry its payment
#
# A phone can record a sale and the payment for it before it ever syncs, and the two
# edits travel as one change. The server used to read paid_cents only on a sale that
# already existed, so the payment was dropped on arrival and the phone then overwrote its
# own "paid" with the server's "unpaid". Now the sale and its payment are saved together.
# ---------------------------------------------------------------
python3 - <<'PYEOF'
import re, sys

path = "lib/cheboin/sync/mutations.ex"
source = open(path).read()

if "defp create_sale(" in source:
    print("Sale creation already accepts a payment")
    sys.exit(0)

pattern = re.compile(r'  defp handle\("milk_sales", "upsert", farm_id, id, data\) do\n.*?\n  end\n', re.S)
match = pattern.search(source)
if not match:
    sys.exit('ERROR: could not find the milk_sales upsert clause in lib/cheboin/sync/mutations.ex. Has the file been edited by hand?')

replacement = '''  defp handle("milk_sales", "upsert", farm_id, id, data) do
    case Repo.get_by(Sales.MilkSale, id: id, farm_id: farm_id) do
      nil -> create_sale(farm_id, id, data)
      %{deleted_at: deleted_at} when not is_nil(deleted_at) -> :ok
      sale -> update_paid(sale, data)
    end
  end
'''
source = source[:match.start()] + replacement + source[match.end():]

helper = '''  # A phone can record a sale and the payment for it before it ever syncs, and the two
  # edits then travel as one change. The sale and its payment are saved together or not
  # at all, so a payment can never be lost and a half-saved sale can never exist.
  defp create_sale(farm_id, id, data) do
    result =
      Repo.transaction(fn ->
        with {:ok, sale} <- Sales.record_sale(farm_id, Map.put(data, "id", id)),
             :ok <- update_paid(sale, data) do
          :ok
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

    case result do
      {:ok, :ok} -> :ok
      {:error, %Ecto.Changeset{} = changeset} -> {:error, {:validation, changeset}}
      {:error, reason} -> {:error, reason}
    end
  end

'''
anchor = "  defp update_paid(sale, %{\"paid_cents\" => paid}) when is_integer(paid) do"
if anchor not in source:
    sys.exit("ERROR: could not find update_paid/2 in lib/cheboin/sync/mutations.ex")
source = source.replace(anchor, helper + anchor, 1)

# The module doc described the old behaviour
source = source.replace(
    "Animals and milk records can be edited after creation. Sales can only\n      have their paid amount updated. Everything else is create-only.",
    "Animals and milk records can be edited after creation. A sale can be created\n      with a payment, and afterwards only its paid amount can change. Everything else is create-only.",
)
open(path, "w").write(source)
print("Patched: a new sale can now carry its payment")
PYEOF

python3 - <<'PYEOF'
import os
path = "../docs/sync-protocol.md"
if os.path.exists(path):
    text = open(path).read()
    old = "| milk_sales | create; later upserts update `paid_cents` only |"
    new = "| milk_sales | create (may include `paid_cents`); later upserts update `paid_cents` only |"
    if old in text:
        open(path, "w").write(text.replace(old, new))
        print("Updated docs/sync-protocol.md")
PYEOF

cat > test/cheboin/sync_paid_test.exs <<'CHEBOIN_EOF'
defmodule Cheboin.SyncPaidTest do
  use Cheboin.DataCase, async: true

  import Cheboin.Fixtures
  alias Cheboin.{Sales, Sync}
  alias Cheboin.Sales.MilkSale

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp sale_mutation(id, extra \\ %{}) do
    data = Map.merge(%{"sold_on" => "2026-11-10", "litres" => "100", "price_cents" => 4500}, extra)
    %{"table" => "milk_sales", "op" => "upsert", "id" => id, "data" => data}
  end

  test "a sale created with a part payment keeps the payment", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 100_000})])

    sale = Sales.get_sale(farm.id, id)
    assert sale.amount_cents == 450_000
    assert sale.paid_cents == 100_000
    assert Sales.status(sale) == :partial
  end

  test "a sale created already paid in full", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 450_000})])

    assert Sales.status(Sales.get_sale(farm.id, id)) == :paid
  end

  test "a sale created with no payment is still unpaid", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [sale_mutation(id)])

    assert Sales.get_sale(farm.id, id).paid_cents == 0
  end

  test "an over-payment is refused and leaves no half-saved sale behind", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: {:error, {:validation, changeset}}}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 450_001})])

    assert errors_on(changeset).paid_cents != []
    assert Sales.get_sale(farm.id, id) == nil
    assert Repo.aggregate(MilkSale, :count) == 0
  end

  test "an invalid sale is a validation error and stores nothing", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: {:error, {:validation, changeset}}}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"litres" => "0", "paid_cents" => 100})])

    assert errors_on(changeset).litres != []
    assert Sales.get_sale(farm.id, id) == nil
  end

  test "retrying the same change is harmless", %{farm: farm} do
    id = Ecto.UUID.generate()
    mutation = sale_mutation(id, %{"paid_cents" => 100_000})

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [mutation])
    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [mutation])

    assert Repo.aggregate(MilkSale, :count) == 1
    assert Sales.get_sale(farm.id, id).paid_cents == 100_000
  end

  test "a later payment still updates the sale", %{farm: farm} do
    id = Ecto.UUID.generate()
    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 100_000})])

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 450_000})])

    assert Sales.get_sale(farm.id, id).paid_cents == 450_000
  end

  test "a phone pulling afterwards receives the sale together with its payment", %{farm: farm} do
    id = Ecto.UUID.generate()
    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 100_000})])

    page = Sync.pull(farm.id, :owner, 0, 100)

    assert [%{table: "milk_sales", record: %{id: ^id, paid_cents: 100_000, amount_cents: 450_000}}] =
             Enum.filter(page.changes, &(&1.table == "milk_sales"))
  end

  test "only the owner can sync sales at all", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: {:error, :forbidden}}] =
             Sync.push(farm.id, :worker, [sale_mutation(id, %{"paid_cents" => 100})])

    assert Sales.get_sale(farm.id, id) == nil
  end
end
CHEBOIN_EOF

echo ""
echo "Patched. Formatting and testing..."
mix format
mix test
echo ""
echo "Done. If all tests passed, delete this script and commit:"
echo "  rm setup_sync_paid.sh"
echo "  cd .. && git add . && git commit -m 'fix(sync): let a new sale carry its payment'"
