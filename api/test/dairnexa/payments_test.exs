defmodule Dairnexa.PaymentsTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Payments, Repo, Sales}
  alias Dairnexa.Payments.MpesaTransaction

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

  test "starts an STK Push and stores a pending transaction", %{farm: farm, sale: sale} do
    assert {:ok, transaction} =
             Payments.initiate(farm.id, sale.id, "0712345678", 100_000)

    assert transaction.status == "pending"
    assert transaction.phone == "254712345678"
    assert transaction.amount_cents == 100_000
    assert transaction.sale_id == sale.id
  end

  test "rejects invalid, overpayment and unknown-sale requests", %{farm: farm, sale: sale} do
    assert {:error, :invalid_phone} = Payments.initiate(farm.id, sale.id, "junk", 100_000)
    assert {:error, :invalid_amount} = Payments.initiate(farm.id, sale.id, "0712345678", 0)
    assert {:error, :overpayment} = Payments.initiate(farm.id, sale.id, "0712345678", 450_001)

    assert {:error, :not_found} =
             Payments.initiate(farm.id, Ecto.UUID.generate(), "0712345678", 100_000)
  end

  test "success callback records payment once and is retry-safe", %{farm: farm, sale: sale} do
    {:ok, transaction} = Payments.initiate(farm.id, sale.id, "0712345678", 100_000)

    callback = %{
      "Body" => %{
        "stkCallback" => %{
          "CheckoutRequestID" => transaction.checkout_request_id,
          "ResultCode" => 0,
          "ResultDesc" => "The service request is processed successfully.",
          "CallbackMetadata" => %{
            "Item" => [
              %{"Name" => "Amount", "Value" => 1000},
              %{"Name" => "MpesaReceiptNumber", "Value" => "RPTEST123"}
            ]
          }
        }
      }
    }

    assert {:ok, completed} = Payments.callback(callback)
    assert completed.status == "success"
    assert completed.receipt == "RPTEST123"
    assert Sales.get_sale(farm.id, sale.id).paid_cents == 100_000

    assert {:ok, _completed_again} = Payments.callback(callback)
    assert Repo.aggregate(MpesaTransaction, :count) == 1
    assert Sales.get_sale(farm.id, sale.id).paid_cents == 100_000
  end

  test "mismatched callback amount is rejected", %{farm: farm, sale: sale} do
    {:ok, transaction} = Payments.initiate(farm.id, sale.id, "0712345678", 100_000)

    callback = %{
      "Body" => %{
        "stkCallback" => %{
          "CheckoutRequestID" => transaction.checkout_request_id,
          "ResultCode" => 0,
          "ResultDesc" => "Success",
          "CallbackMetadata" => %{
            "Item" => [
              %{"Name" => "Amount", "Value" => 2000},
              %{"Name" => "MpesaReceiptNumber", "Value" => "RPMISMATCH"}
            ]
          }
        }
      }
    }

    assert {:ok, failed} = Payments.callback(callback)
    assert failed.status == "needs_review"
    assert failed.receipt == "RPMISMATCH"
    assert Sales.get_sale(farm.id, sale.id).paid_cents == 0
  end

  test "failed callback remains failed and adds no sale payment", %{farm: farm, sale: sale} do
    {:ok, transaction} = Payments.initiate(farm.id, sale.id, "0712345678", 100_000)

    callback = %{
      "Body" => %{
        "stkCallback" => %{
          "CheckoutRequestID" => transaction.checkout_request_id,
          "ResultCode" => 1032,
          "ResultDesc" => "Request cancelled by user"
        }
      }
    }

    assert {:ok, failed} = Payments.callback(callback)
    assert failed.status == "failed"
    assert failed.result_code == 1032
    assert Sales.get_sale(farm.id, sale.id).paid_cents == 0
  end
end
