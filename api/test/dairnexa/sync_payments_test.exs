defmodule Dairnexa.SyncPaymentsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Sales, Sync}
  alias Dairnexa.Sales.SalePayment

  setup do
    farm = farm_fixture()
    {:ok, farm: farm, sale: sale(farm)}
  end

  defp sale(farm) do
    {:ok, sale} =
      Sales.record_sale(farm.id, %{
        id: Ecto.UUID.generate(),
        sold_on: ~D[2026-12-02],
        litres: "100",
        price_cents: 4500
      })

    sale
  end

  defp payment(sale, extra \\ %{}) do
    %{
      "table" => "sale_payments",
      "op" => "upsert",
      "id" => Ecto.UUID.generate(),
      "data" =>
        Map.merge(
          %{"sale_id" => sale.id, "amount_cents" => 100_000, "paid_on" => "2026-12-05"},
          extra
        )
    }
  end

  defp paid(farm, sale), do: Sales.get_sale(farm.id, sale.id).paid_cents
  defp rows, do: Repo.aggregate(SalePayment, :count)

  test "a pushed payment is recorded and raises the sale total", %{farm: farm, sale: sale} do
    m = payment(sale)

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])

    assert paid(farm, sale) == 100_000
    saved = Repo.get(SalePayment, m["id"])
    assert saved.amount_cents == 100_000
    assert saved.paid_on == ~D[2026-12-05]
    assert saved.source == :manual
  end

  test "pushing the same payment twice counts it once", %{farm: farm, sale: sale} do
    m = payment(sale)

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])

    assert rows() == 1
    assert paid(farm, sale) == 100_000
  end

  test "a phone cannot claim a payment was confirmed by Safaricom", %{farm: farm, sale: sale} do
    m = payment(sale, %{"source" => "mpesa"})

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
    assert Repo.get(SalePayment, m["id"]).source == :manual
  end

  test "a typed M-Pesa code is tidied up and marked as reported", %{farm: farm, sale: sale} do
    m = payment(sale, %{"receipt" => " qgh7xyz123 ", "source" => "mpesa"})

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])

    saved = Repo.get(SalePayment, m["id"])
    assert saved.receipt == "QGH7XYZ123"
    assert saved.source == :mpesa_reported
  end

  test "a blank code means no code", %{farm: farm, sale: sale} do
    m = payment(sale, %{"receipt" => "   "})

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])

    saved = Repo.get(SalePayment, m["id"])
    assert saved.receipt == nil
    assert saved.source == :manual
  end

  test "a code that is not an M-Pesa code is refused and writes nothing", %{
    farm: farm,
    sale: sale
  } do
    for bad <- ["ABC", "has spaces 123", "WAYTOOLONGCODE123", 12_345] do
      m = payment(sale, %{"receipt" => bad})

      assert [%{result: {:error, {:validation, changeset}}}] = Sync.push(farm.id, :owner, [m])
      assert errors_on(changeset).receipt != []
    end

    assert rows() == 0
    assert paid(farm, sale) == 0
  end

  test "the same M-Pesa code cannot be counted twice", %{farm: farm, sale: sale} do
    first = payment(sale, %{"receipt" => "QGH7XYZ123"})
    second = payment(sale, %{"receipt" => "QGH7XYZ123"})

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [first])

    assert [%{result: {:error, {:validation, changeset}}}] = Sync.push(farm.id, :owner, [second])
    assert errors_on(changeset).receipt != []

    assert rows() == 1
    assert paid(farm, sale) == 100_000
  end

  test "retrying the same payment with its code is harmless", %{farm: farm, sale: sale} do
    m = payment(sale, %{"receipt" => "QGH7XYZ123"})

    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])
    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])

    assert rows() == 1
    assert paid(farm, sale) == 100_000
  end

  test "an overpayment is refused and writes nothing", %{farm: farm, sale: sale} do
    m = payment(sale, %{"amount_cents" => 450_001})

    assert [%{result: {:error, {:validation, changeset}}}] = Sync.push(farm.id, :owner, [m])
    assert errors_on(changeset).paid_cents != []
    assert rows() == 0
    assert paid(farm, sale) == 0
  end

  test "an unknown sale is invalid", %{farm: farm} do
    m = payment(%{id: Ecto.UUID.generate()})
    assert [%{result: {:error, :invalid}}] = Sync.push(farm.id, :owner, [m])
  end

  test "another farm's sale is invalid", %{farm: farm} do
    other_sale = sale(farm_fixture())
    m = payment(other_sale)

    assert [%{result: {:error, :invalid}}] = Sync.push(farm.id, :owner, [m])
    assert rows() == 0
  end

  test "a zero or missing amount is invalid", %{farm: farm, sale: sale} do
    assert [%{result: {:error, :invalid}}] =
             Sync.push(farm.id, :owner, [payment(sale, %{"amount_cents" => 0})])

    assert [%{result: {:error, :invalid}}] =
             Sync.push(farm.id, :owner, [payment(sale, %{"amount_cents" => nil})])
  end

  test "only the owner can push payments, and they cannot be deleted", %{farm: farm, sale: sale} do
    m = payment(sale)
    assert [%{result: {:error, :forbidden}}] = Sync.push(farm.id, :worker, [m])

    delete = %{"table" => "sale_payments", "op" => "delete", "id" => Ecto.UUID.generate()}
    assert [%{result: {:error, :unsupported}}] = Sync.push(farm.id, :owner, [delete])
  end

  test "a new sale and its payment can travel in one batch", %{farm: farm} do
    sale_id = Ecto.UUID.generate()

    new_sale = %{
      "table" => "milk_sales",
      "op" => "upsert",
      "id" => sale_id,
      "data" => %{"sold_on" => "2026-12-05", "litres" => "100", "price_cents" => 4500}
    }

    m = payment(%{id: sale_id})

    assert [%{result: :ok}, %{result: :ok}] = Sync.push(farm.id, :owner, [new_sale, m])
    assert Sales.get_sale(farm.id, sale_id).paid_cents == 100_000
  end

  test "owners pull payments; roles without money access do not", %{farm: farm, sale: sale} do
    m = payment(sale)
    assert [%{result: :ok}] = Sync.push(farm.id, :owner, [m])

    owner_changes = Sync.pull(farm.id, :owner, 0, 100).changes

    assert [%{op: "upsert", record: record}] =
             Enum.filter(owner_changes, &(&1.table == "sale_payments"))

    assert record.id == m["id"]
    assert record.amount_cents == 100_000
    assert record.source == :manual

    for role <- [:worker, :vet, :coop_officer] do
      changes = Sync.pull(farm.id, role, 0, 100).changes
      refute Enum.any?(changes, &(&1.table == "sale_payments"))
    end
  end
end
