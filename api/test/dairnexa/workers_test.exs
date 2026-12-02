defmodule Dairnexa.WorkersTest do
  use Dairnexa.DataCase, async: true
  use Oban.Testing, repo: Dairnexa.Repo

  import Dairnexa.Fixtures
  alias Dairnexa.{Clock, Reproduction}
  alias Dairnexa.Workers.{ReminderDispatcher, SendReminderDigest}

  setup do
    owner = user_fixture()
    farm = farm_fixture(owner)
    today = Clock.today()

    {:ok, _} =
      Reproduction.record_insemination(farm.id, %{
        id: Ecto.UUID.generate(),
        animal_id: animal_fixture(farm).id,
        inseminated_on: Date.add(today, -21),
        method: :ai
      })

    {:ok, farm: farm, owner: owner, today: today}
  end

  describe "ReminderDispatcher" do
    test "queues a digest for each farm with reminders waiting", %{farm: farm, today: today} do
      assert :ok = perform_job(ReminderDispatcher, %{})

      assert_enqueued(
        worker: SendReminderDigest,
        args: %{farm_id: farm.id, date: Date.to_iso8601(today)}
      )
    end

    test "skips farms with nothing due" do
      quiet = farm_fixture()
      assert :ok = perform_job(ReminderDispatcher, %{})

      refute_enqueued(worker: SendReminderDigest, args: %{farm_id: quiet.id})
    end

    test "running twice does not queue a second digest" do
      assert :ok = perform_job(ReminderDispatcher, %{})
      assert :ok = perform_job(ReminderDispatcher, %{})

      assert length(all_enqueued(worker: SendReminderDigest)) == 1
    end
  end

  describe "SendReminderDigest" do
    test "texts the owner", %{farm: farm, owner: owner, today: today} do
      assert :ok =
               perform_job(SendReminderDigest, %{farm_id: farm.id, date: Date.to_iso8601(today)})

      assert_received {:sms_sent, phone, body}
      assert phone == owner.phone
      assert body =~ "Check for heat"
    end

    test "returns the error so Oban retries", %{today: today} do
      failing_owner = user_fixture(%{phone: "0700000000"})
      farm = farm_fixture(failing_owner)

      {:ok, _} =
        Reproduction.record_insemination(farm.id, %{
          id: Ecto.UUID.generate(),
          animal_id: animal_fixture(farm).id,
          inseminated_on: Date.add(today, -21),
          method: :ai
        })

      assert {:error, :simulated_failure} =
               perform_job(SendReminderDigest, %{farm_id: farm.id, date: Date.to_iso8601(today)})
    end
  end
end
