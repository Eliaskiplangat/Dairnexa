defmodule Dairnexa.SalesTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.Sales
  alias Dairnexa.Sales.MilkSale

  setup do
    {:ok, farm: farm_fixture()}
  end

  defp sale_attrs(extra \\ %{}) do
    Enum.into(extra, %{
      id: Ecto.UUID.generate(),
      sold_on: ~D[2026-11-10],
      litres: "100",
      price_cents: 4500
    })
  end

  describe "buyers" do
    test "creates and lists buyers per farm", %{farm: farm} do
      {:ok, buyer} =
        Sales.create_buyer(farm.id, %{name: "Dairnexa Dairy Co-op", kind: :cooperative})

      assert buyer.kind == :cooperative
      assert [%{name: "Dairnexa Dairy Co-op"}] = Sales.list_buyers(farm.id)
      assert Sales.list_buyers(farm_fixture().id) == []
    end

    test "requires a name", %{farm: farm} do
      {:error, changeset} = Sales.create_buyer(farm.id, %{name: ""})
      assert errors_on(changeset).name != []
    end
  end

  describe "record_sale/2" do
    test "computes the amount in cents on the server", %{farm: farm} do
      {:ok, sale} = Sales.record_sale(farm.id, sale_attrs())
      assert sale.amount_cents == 450_000
      assert sale.paid_cents == 0
    end

    test "rounds fractional results to whole cents", %{farm: farm} do
      {:ok, sale} = Sales.record_sale(farm.id, sale_attrs(%{litres: "12.5", price_cents: 4550}))
      assert sale.amount_cents == 56_875
    end

    test "rejects zero litres", %{farm: farm} do
      {:error, changeset} = Sales.record_sale(farm.id, sale_attrs(%{litres: "0"}))
      assert errors_on(changeset).litres != []
    end

    test "rejects a buyer from another farm", %{farm: farm} do
      {:ok, other_buyer} = Sales.create_buyer(farm_fixture().id, %{name: "Other Buyer"})
      {:error, changeset} = Sales.record_sale(farm.id, sale_attrs(%{buyer_id: other_buyer.id}))
      assert "does not belong to this farm" in errors_on(changeset).buyer_id
    end

    test "inserting the same id twice leaves one row", %{farm: farm} do
      params = sale_attrs()
      assert {:ok, _} = Sales.record_sale(farm.id, params)
      assert {:ok, _} = Sales.record_sale(farm.id, params)
      assert Repo.aggregate(MilkSale, :count) == 1
    end
  end

  describe "payments" do
    test "tracks unpaid, partial and paid", %{farm: farm} do
      {:ok, sale} = Sales.record_sale(farm.id, sale_attrs())
      assert Sales.status(sale) == :unpaid

      {:ok, sale} = Sales.record_payment(sale, 100_000)
      assert Sales.status(sale) == :partial

      {:ok, sale} = Sales.record_payment(sale, 350_000)
      assert Sales.status(sale) == :paid
    end

    test "rejects overpayment", %{farm: farm} do
      {:ok, sale} = Sales.record_sale(farm.id, sale_attrs())
      assert {:error, changeset} = Sales.record_payment(sale, 450_001)
      assert errors_on(changeset).paid_cents != []
    end

    test "rejects zero or negative payments", %{farm: farm} do
      {:ok, sale} = Sales.record_sale(farm.id, sale_attrs())
      assert {:error, :invalid_amount} = Sales.record_payment(sale, 0)
      assert {:error, :invalid_amount} = Sales.record_payment(sale, -5)
    end
  end

  describe "totals" do
    test "total_income respects date range and farm", %{farm: farm} do
      {:ok, _} = Sales.record_sale(farm.id, sale_attrs())
      {:ok, _} = Sales.record_sale(farm.id, sale_attrs(%{litres: "50", sold_on: ~D[2026-11-20]}))
      {:ok, _} = Sales.record_sale(farm.id, sale_attrs(%{sold_on: ~D[2026-10-31]}))
      {:ok, _} = Sales.record_sale(farm_fixture().id, sale_attrs())

      assert Sales.total_income(farm.id, ~D[2026-11-01], ~D[2026-11-30]) == 675_000
      assert Sales.total_income(farm_fixture().id, ~D[2026-11-01], ~D[2026-11-30]) == 0
    end

    test "total_litres_sold sums litres", %{farm: farm} do
      {:ok, _} = Sales.record_sale(farm.id, sale_attrs())
      {:ok, _} = Sales.record_sale(farm.id, sale_attrs(%{litres: "25.5"}))

      assert Decimal.equal?(
               Sales.total_litres_sold(farm.id, ~D[2026-11-01], ~D[2026-11-30]),
               Decimal.new("125.5")
             )
    end

    test "outstanding_cents is what buyers still owe", %{farm: farm} do
      {:ok, sale} = Sales.record_sale(farm.id, sale_attrs())
      {:ok, _} = Sales.record_sale(farm.id, sale_attrs(%{litres: "10"}))
      {:ok, _} = Sales.record_payment(sale, 100_000)

      assert Sales.outstanding_cents(farm.id) == 350_000 + 45_000
    end
  end
end
