defmodule Dairnexa.SalePaymentsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Sales, Sync}
  alias Dairnexa.Sales.SalePayment

  setup do
    farm = farm_fixture()

    {:ok, sale} =
      Sales.record_sale(farm.id, %{
        id: Ecto.UUID.generate(),
        sold_on: ~D[2026-12-02],
        litres: "100",
        price_cents: 4500
      })

    {:ok, farm: farm, sale: sale}
  end

  defp ledger_total(sale_id) do
    from(p in SalePayment,
      where: p.sale_id == ^sale_id and is_nil(p.deleted_at),
      select: type(coalesce(sum(p.amount_cents), 0), :integer)
    )
    |> Repo.one()
  end

  defp ledger_rows(sale_id) do
    Repo.aggregate(from(p in SalePayment, where: p.sale_id == ^sale_id), :count)
  end

  defp push_paid(farm, sale, paid) do
    mutation = %{
      "table" => "milk_sales",
      "op" => "upsert",
      "id" => sale.id,
      "data" => %{"paid_cents" => paid}
    }

    Sync.push(farm.id, :owner, [mutation])
  end

  test "a payment adds a ledger row and the cached total matches", %{farm: farm, sale: sale} do
    assert {:ok, updated} = Sales.record_payment(sale, 100_000)

    assert updated.paid_cents == 100_000
    assert ledger_rows(sale.id) == 1
    assert ledger_total(sale.id) == 100_000
    assert [%{source: :manual, amount_cents: 100_000}] = Sales.list_payments(farm.id, sale.id)
  end

  test "an M-Pesa receipt can only be used once", %{sale: sale} do
    assert {:ok, _} = Sales.record_payment(sale, 100_000, source: :mpesa, receipt: "RP1")

    assert {:error, changeset} =
             Sales.record_payment(sale, 50_000, source: :mpesa, receipt: "RP1")

    assert errors_on(changeset).receipt != []
    assert ledger_total(sale.id) == 100_000
    assert Repo.get(Sales.MilkSale, sale.id).paid_cents == 100_000
  end

  test "a payment that would exceed the sale writes nothing", %{sale: sale} do
    assert {:error, changeset} = Sales.record_payment(sale, 450_001)
    assert errors_on(changeset).paid_cents != []
    assert ledger_rows(sale.id) == 0
    assert Repo.get(Sales.MilkSale, sale.id).paid_cents == 0
  end

  test "a stale phone can no longer erase a payment", %{farm: farm, sale: sale} do
    {:ok, _} = Sales.record_payment(sale, 100_000, source: :mpesa, receipt: "RP2")

    assert [%{result: :ok}] = push_paid(farm, sale, 0)

    assert Sales.get_sale(farm.id, sale.id).paid_cents == 100_000
    assert ledger_total(sale.id) == 100_000
  end

  test "a higher pushed total records only the difference", %{farm: farm, sale: sale} do
    {:ok, _} = Sales.record_payment(sale, 100_000, source: :mpesa, receipt: "RP3")

    assert [%{result: :ok}] = push_paid(farm, sale, 150_000)

    assert Sales.get_sale(farm.id, sale.id).paid_cents == 150_000
    assert ledger_total(sale.id) == 150_000
    assert ledger_rows(sale.id) == 2
  end

  test "retrying the same pushed total adds nothing", %{farm: farm, sale: sale} do
    assert [%{result: :ok}] = push_paid(farm, sale, 100_000)
    assert [%{result: :ok}] = push_paid(farm, sale, 100_000)

    assert ledger_rows(sale.id) == 1
    assert ledger_total(sale.id) == 100_000
  end

  test "a pushed total above the sale amount is refused with nothing written", %{
    farm: farm,
    sale: sale
  } do
    assert [%{result: {:error, {:validation, changeset}}}] = push_paid(farm, sale, 450_001)
    assert errors_on(changeset).paid_cents != []
    assert ledger_rows(sale.id) == 0
  end
end
