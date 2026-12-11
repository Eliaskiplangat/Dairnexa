defmodule Dairnexa.PaymentsHardeningTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Payments, Sales}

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

  defp success_callback(checkout_request_id, receipt, amount \\ 1000) do
    %{
      "Body" => %{
        "stkCallback" => %{
          "CheckoutRequestID" => checkout_request_id,
          "ResultCode" => 0,
          "ResultDesc" => "The service request is processed successfully.",
          "CallbackMetadata" => %{
            "Item" => [
              %{"Name" => "Amount", "Value" => amount},
              %{"Name" => "MpesaReceiptNumber", "Value" => receipt}
            ]
          }
        }
      }
    }
  end

  test "a second prompt is refused while one is pending", %{farm: farm, sale: sale} do
    assert {:ok, _} = Payments.initiate(farm.id, sale.id, "0712345678", 100_000)

    assert {:error, :payment_in_progress} =
             Payments.initiate(farm.id, sale.id, "0712345678", 100_000)
  end

  test "an unknown checkout id is not found" do
    assert {:error, :not_found} = Payments.callback(success_callback("nope", "RPX1"))
  end

  test "a callback without a checkout id is invalid" do
    assert {:error, :invalid_callback} = Payments.callback(%{"Body" => %{}})
  end

  test "a reused receipt needs review and pays nothing", %{farm: farm, sale: sale} do
    other = sale(farm)
    {:ok, first} = Payments.initiate(farm.id, sale.id, "0712345678", 100_000)
    {:ok, second} = Payments.initiate(farm.id, other.id, "0712345678", 100_000)

    assert {:ok, %{status: "success"}} =
             Payments.callback(success_callback(first.checkout_request_id, "RPDUP"))

    assert {:ok, flagged} =
             Payments.callback(success_callback(second.checkout_request_id, "RPDUP"))

    assert flagged.status == "needs_review"
    assert flagged.receipt == nil
    assert Sales.get_sale(farm.id, sale.id).paid_cents == 100_000
    assert Sales.get_sale(farm.id, other.id).paid_cents == 0
  end

  test "a payment for a sale deleted meanwhile needs review", %{farm: farm, sale: sale} do
    {:ok, transaction} = Payments.initiate(farm.id, sale.id, "0712345678", 100_000)
    {:ok, _} = Sales.delete_sale(sale)

    assert {:ok, flagged} =
             Payments.callback(success_callback(transaction.checkout_request_id, "RPGONE"))

    assert flagged.status == "needs_review"
  end
end
