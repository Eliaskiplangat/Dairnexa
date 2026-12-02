defmodule Dairnexa.Notifications.RemindersTest do
  use Dairnexa.DataCase, async: true

  import Dairnexa.Fixtures
  alias Dairnexa.{Accounts, Clock, Notifications, Reproduction}
  alias Dairnexa.Notifications.{Reminders, SmsDelivery}

  setup do
    owner = user_fixture()
    farm = farm_fixture(owner)
    cow = animal_fixture(farm, %{tag: "A001", name: "Chepkoech"})
    today = Clock.today()

    # Inseminated 21 days ago, so the "check for heat" reminder is due today.
    insemination = inseminate(farm, cow, Date.add(today, -21))

    {:ok, farm: farm, owner: owner, cow: cow, today: today, insemination: insemination}
  end

  defp inseminate(farm, cow, date) do
    {:ok, insemination} =
      Reproduction.record_insemination(farm.id, %{
        id: Ecto.UUID.generate(),
        animal_id: cow.id,
        inseminated_on: date,
        method: :ai
      })

    insemination
  end

  describe "what is due" do
    test "includes farms with a reminder due today", %{farm: farm, today: today} do
      assert farm.id in Reminders.farms_with_due(today)
      assert [%{kind: :return_to_heat}] = Reminders.due_unnotified(farm.id, today)
    end

    test "excludes reminders that are not due yet", %{today: today} do
      other = farm_fixture()
      inseminate(other, animal_fixture(other), today)

      refute other.id in Reminders.farms_with_due(today)
    end

    test "excludes reminders overdue by more than 7 days", %{today: today} do
      other = farm_fixture()
      inseminate(other, animal_fixture(other), Date.add(today, -40))

      refute other.id in Reminders.farms_with_due(today)
    end

    test "includes reminders that are a few days overdue", %{today: today} do
      other = farm_fixture()
      inseminate(other, animal_fixture(other), Date.add(today, -25))

      assert other.id in Reminders.farms_with_due(today)
    end

    test "excludes cancelled reminders", %{farm: farm, today: today, insemination: insemination} do
      {:ok, _} =
        Reproduction.record_pregnancy_check(farm.id, %{
          id: Ecto.UUID.generate(),
          insemination_id: insemination.id,
          checked_on: today,
          result: :not_pregnant
        })

      assert Reminders.due_unnotified(farm.id, today) == []
    end
  end

  describe "send_digest/2" do
    test "texts the owner once, logs it, and marks reminders notified", %{
      farm: farm,
      owner: owner,
      today: today
    } do
      assert :ok = Reminders.send_digest(farm.id, today)

      assert_received {:sms_sent, phone, body}
      assert phone == owner.phone
      assert body =~ "Check for heat A001 Chepkoech"

      assert [%SmsDelivery{status: :sent, kind: "reminder_digest"}] = Repo.all(SmsDelivery)
      assert Reminders.due_unnotified(farm.id, today) == []
    end

    test "does not text again once reminders are notified", %{farm: farm, today: today} do
      assert :ok = Reminders.send_digest(farm.id, today)
      assert_received {:sms_sent, _, _}

      assert :ok = Reminders.send_digest(farm.id, today)
      refute_received {:sms_sent, _, _}
    end

    test "writes reminder SMS in English", %{farm: farm, owner: owner, today: today} do
      {:ok, _} = Accounts.update_user(owner, %{name: "Owner"})

      assert :ok = Reminders.send_digest(farm.id, today)
      assert_received {:sms_sent, _, body}
      assert body =~ "Check for heat A001"
    end

    test "only owners are texted, not workers", %{farm: farm, owner: owner, today: today} do
      worker = user_fixture()
      {:ok, _} = Accounts.add_member(farm, worker, :worker)

      assert :ok = Reminders.send_digest(farm.id, today)

      assert_received {:sms_sent, phone, _}
      assert phone == owner.phone
      refute_received {:sms_sent, _, _}
    end

    test "every owner is texted", %{farm: farm, owner: owner, today: today} do
      second = user_fixture()
      {:ok, _} = Accounts.add_member(farm, second, :owner)

      assert :ok = Reminders.send_digest(farm.id, today)

      assert_received {:sms_sent, phone1, _}
      assert_received {:sms_sent, phone2, _}
      assert Enum.sort([phone1, phone2]) == Enum.sort([owner.phone, second.phone])
    end

    test "sends nothing when nothing is due", %{today: today} do
      other = farm_fixture()
      assert :ok = Reminders.send_digest(other.id, today)
      refute_received {:sms_sent, _, _}
    end

    test "a failed send is reported, logged, and leaves reminders to retry", %{today: today} do
      # +254700000000 is the number the test adapter fails for
      failing_owner = user_fixture(%{phone: "0700000000"})
      farm = farm_fixture(failing_owner)
      inseminate(farm, animal_fixture(farm), Date.add(today, -21))

      assert {:error, :simulated_failure} = Reminders.send_digest(farm.id, today)

      assert [%SmsDelivery{status: :failed}] =
               Repo.all(from d in SmsDelivery, where: d.farm_id == ^farm.id)

      assert length(Reminders.due_unnotified(farm.id, today)) == 1
    end
  end

  describe "Notifications.deliver_once/1" do
    defp delivery(extra \\ %{}) do
      Enum.into(extra, %{
        phone: "+254712000001",
        body: "Hello",
        kind: "test",
        dedupe_key: "test:1"
      })
    end

    test "sends only once per key" do
      assert {:ok, :sent} = Notifications.deliver_once(delivery())
      assert {:ok, :already_sent} = Notifications.deliver_once(delivery())

      assert_received {:sms_sent, "+254712000001", "Hello"}
      refute_received {:sms_sent, _, _}
      assert Repo.aggregate(SmsDelivery, :count) == 1
    end

    test "a failed attempt can be retried with the same key" do
      assert {:error, :simulated_failure} =
               Notifications.deliver_once(delivery(%{phone: "+254700000000"}))

      assert [%SmsDelivery{status: :failed, error: error}] = Repo.all(SmsDelivery)
      assert error =~ "simulated_failure"

      assert {:ok, :sent} = Notifications.deliver_once(delivery())
      assert [%SmsDelivery{status: :sent, error: nil}] = Repo.all(SmsDelivery)
    end

    test "different keys are different messages" do
      assert {:ok, :sent} = Notifications.deliver_once(delivery())
      assert {:ok, :sent} = Notifications.deliver_once(delivery(%{dedupe_key: "test:2"}))
      assert Repo.aggregate(SmsDelivery, :count) == 2
    end
  end
end
