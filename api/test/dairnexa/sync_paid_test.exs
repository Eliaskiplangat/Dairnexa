defmodule Dairnexa.SyncPaidTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Sales, Sync}
  alias Dairnexa.Sales.MilkSale

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp sale_mutation(id, extra \\ %{}) do
    data =
      Map.merge(%{"sold_on" => "2026-11-10", "litres" => "100", "price_cents" => 4500}, extra)

    %{"table" => "milk_sales", "op" => "upsert", "id" => id, "data" => data}
  end

  test "a sale created with a part payment keeps the payment", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: :ok}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 100_000})])

    sale = Sales.get_sale(farm.id, id)
    assert sale.amount_cents == 450_000
    assert sale.paid_cents == 100_000
    assert Sales.status(sale) == :partial
  end

  test "a sale created already paid in full", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: :ok}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 450_000})])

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
             Sync.push(farm.id, :owner, [
               sale_mutation(id, %{"litres" => "0", "paid_cents" => 100})
             ])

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

    assert [%{result: :ok}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 100_000})])

    assert [%{result: :ok}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 450_000})])

    assert Sales.get_sale(farm.id, id).paid_cents == 450_000
  end

  test "a phone pulling afterwards receives the sale together with its payment", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: :ok}] =
             Sync.push(farm.id, :owner, [sale_mutation(id, %{"paid_cents" => 100_000})])

    page = Sync.pull(farm.id, :owner, 0, 100)

    assert [
             %{
               table: "milk_sales",
               record: %{id: ^id, paid_cents: 100_000, amount_cents: 450_000}
             }
           ] =
             Enum.filter(page.changes, &(&1.table == "milk_sales"))
  end

  test "only the owner can sync sales at all", %{farm: farm} do
    id = Ecto.UUID.generate()

    assert [%{result: {:error, :forbidden}}] =
             Sync.push(farm.id, :worker, [sale_mutation(id, %{"paid_cents" => 100})])

    assert Sales.get_sale(farm.id, id) == nil
  end
end
