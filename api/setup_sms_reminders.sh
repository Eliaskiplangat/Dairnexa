#!/usr/bin/env bash
set -euo pipefail

# Safety check: must run from api/, on a branch that already has sync merged
if [ ! -f mix.exs ] || [ ! -f lib/cheboin/sync.ex ] || [ ! -f lib/cheboin/notifications.ex ]; then
  echo "ERROR: run this from the api/ folder, on a branch that already has the sync work merged."
  exit 1
fi

mkdir -p lib/cheboin/notifications lib/cheboin/workers lib/mix/tasks
mkdir -p priv/repo/migrations test/cheboin test/cheboin/notifications test/support ../docs

# ---------------------------------------------------------------
# DEPENDENCIES: Oban (background jobs) and Req (HTTP client)
# ---------------------------------------------------------------
python3 - <<'PYEOF'
import re
s = open("mix.exs").read()
add = []
if "{:oban," not in s:
    add.append('      {:oban, "~> 2.19"},\n')
if "{:req," not in s:
    add.append('      {:req, "~> 0.5"},\n')
if add:
    m = re.search(r"defp deps do\n\s*\[\n", s)
    assert m, "could not find the deps list in mix.exs"
    s = s[:m.end()] + "".join(add) + s[m.end():]
    open("mix.exs", "w").write(s)
    print("Added to mix.exs:", " ".join(a.strip() for a in add))
else:
    print("oban and req already in mix.exs")
PYEOF

mix deps.get

# ---------------------------------------------------------------
# CONFIG (each block is added once, never duplicated)
# ---------------------------------------------------------------
python3 - <<'PYEOF'
p = "config/config.exs"
s = open(p).read()
if "Oban" in s:
    print("Oban already configured in config.exs")
else:
    block = '''# Background jobs (Oban keeps its queue in Postgres)
config :cheboin, Oban,
  engine: Oban.Engines.Basic,
  repo: Cheboin.Repo,
  queues: [default: 10, sms: 5],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    {Oban.Plugins.Cron,
     crontab: [
       # 05:00 UTC is 08:00 in Kenya: text farmers their reminders for the day
       {"0 5 * * *", Cheboin.Workers.ReminderDispatcher}
     ]}
  ]

'''
    marker = "# Import environment specific config"
    idx = s.find(marker)
    if idx == -1:
        idx = s.find("import_config")
    assert idx != -1, "could not find where to insert config in config.exs"
    s = s[:idx] + block + s[idx:]
    open(p, "w").write(s)
    print("Added Oban config to config.exs")
PYEOF

if ! grep -q "Oban" config/test.exs; then
cat >> config/test.exs <<'CHEBOIN_EOF'

# Oban in tests: jobs are only inserted, never run on their own
config :cheboin, Oban, testing: :manual, queues: false, plugins: false

# Africa's Talking in tests: requests go to a Req.Test stub, never the network
config :cheboin, Cheboin.Notifications.AfricasTalkingAdapter,
  username: "sandbox",
  api_key: "test-key",
  sender_id: nil,
  base_url: "https://api.sandbox.africastalking.com",
  req_options: [plug: {Req.Test, Cheboin.Notifications.AfricasTalkingAdapter}, retry: false]
CHEBOIN_EOF
fi

if ! grep -q "AT_API_KEY" config/runtime.exs; then
cat >> config/runtime.exs <<'CHEBOIN_EOF'

# Real SMS through Africa's Talking. Set AT_API_KEY to turn it on:
#   AT_USERNAME   your Africa's Talking username (use "sandbox" for the sandbox)
#   AT_API_KEY    your API key
#   AT_SENDER_ID  optional approved sender id (shown as the sender)
#   AT_ENV        "production" for real sends; anything else uses the sandbox
if config_env() != :test and System.get_env("AT_API_KEY") do
  config :cheboin, :sms_adapter, Cheboin.Notifications.AfricasTalkingAdapter

  config :cheboin, Cheboin.Notifications.AfricasTalkingAdapter,
    username: System.get_env("AT_USERNAME", "sandbox"),
    api_key: System.fetch_env!("AT_API_KEY"),
    sender_id: System.get_env("AT_SENDER_ID"),
    base_url:
      if(System.get_env("AT_ENV") == "production",
        do: "https://api.africastalking.com",
        else: "https://api.sandbox.africastalking.com"
      )
end
CHEBOIN_EOF
fi

# ---------------------------------------------------------------
# APPLICATION: start Oban with the app
# ---------------------------------------------------------------
python3 - <<'PYEOF'
p = "lib/cheboin/application.ex"
s = open(p).read()
if "Oban" in s:
    print("Oban already in the supervision tree")
else:
    child = "      {Oban, Application.fetch_env!(:cheboin, Oban)},\n"
    comment = "      # Start to serve requests, typically the last entry\n"
    endpoint = "      CheboinWeb.Endpoint\n"
    if comment in s:
        s = s.replace(comment, child + comment, 1)
    elif endpoint in s:
        s = s.replace(endpoint, child + endpoint, 1)
    else:
        raise SystemExit("ERROR: could not find where to add Oban in lib/cheboin/application.ex. Add {Oban, Application.fetch_env!(:cheboin, Oban)} to the children list, before CheboinWeb.Endpoint, then re-run.")
    open(p, "w").write(s)
    print("Added Oban to the supervision tree")
PYEOF

# ---------------------------------------------------------------
# MIGRATIONS: Oban's tables, and the SMS delivery log
# ---------------------------------------------------------------
ts1=$(date -u +%Y%m%d%H%M%S)
ts2=$((ts1 + 1))

if ls priv/repo/migrations/*_add_oban_jobs_table.exs >/dev/null 2>&1; then
  echo "Skipping Oban migration (already exists)"
else
cat > "priv/repo/migrations/${ts1}_add_oban_jobs_table.exs" <<'CHEBOIN_EOF'
defmodule Cheboin.Repo.Migrations.AddObanJobsTable do
  use Ecto.Migration

  def up, do: Oban.Migration.up()

  # version: 1 removes everything Oban created
  def down, do: Oban.Migration.down(version: 1)
end
CHEBOIN_EOF
fi

if ls priv/repo/migrations/*_create_sms_deliveries.exs >/dev/null 2>&1; then
  echo "Skipping sms_deliveries migration (already exists)"
else
cat > "priv/repo/migrations/${ts2}_create_sms_deliveries.exs" <<'CHEBOIN_EOF'
defmodule Cheboin.Repo.Migrations.CreateSmsDeliveries do
  use Ecto.Migration

  # A log of the SMS we send, and the guard against sending the same one twice:
  # dedupe_key is unique. Login codes are never logged here.
  def change do
    create table(:sms_deliveries, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :farm_id, references(:farms, type: :binary_id, on_delete: :delete_all)
      add :user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :phone, :string, null: false
      add :kind, :string, null: false
      add :dedupe_key, :string, null: false
      add :body, :text, null: false
      add :status, :string, null: false
      add :error, :string
      add :sent_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:sms_deliveries, [:dedupe_key])
    create index(:sms_deliveries, [:farm_id, :inserted_at])
  end
end
CHEBOIN_EOF
fi

# ---------------------------------------------------------------
# NOTIFICATIONS
# ---------------------------------------------------------------
cat > lib/cheboin/notifications/sms_delivery.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.SmsDelivery do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "sms_deliveries" do
    field :phone, :string
    field :kind, :string
    field :dedupe_key, :string
    field :body, :string
    field :status, Ecto.Enum, values: [:sent, :failed]
    field :error, :string
    field :sent_at, :utc_datetime_usec

    belongs_to :farm, Cheboin.Accounts.Farm
    belongs_to :user, Cheboin.Accounts.User

    timestamps(type: :utc_datetime_usec)
  end
end
CHEBOIN_EOF

cat > lib/cheboin/notifications.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications do
  @moduledoc """
  Sends SMS through whichever adapter is configured.

  `send_sms/2` just sends (used for login codes, which are never logged).
  `deliver_once/1` sends at most once per `dedupe_key` and keeps a log, so a
  retried job can never text the same person twice.
  """

  alias Cheboin.Repo
  alias Cheboin.Notifications.SmsDelivery

  def send_sms(phone, body), do: adapter().send_sms(phone, body)

  @doc """
  Sends once per `dedupe_key`. Returns `{:ok, :sent}`, `{:ok, :already_sent}`,
  or `{:error, reason}`. A failed attempt is logged and may be retried later
  with the same key.

  Required: `:phone`, `:body`, `:kind`, `:dedupe_key`. Optional: `:farm_id`, `:user_id`.
  """
  def deliver_once(%{phone: _, body: _, kind: _, dedupe_key: key} = attrs) do
    case Repo.get_by(SmsDelivery, dedupe_key: key) do
      %SmsDelivery{status: :sent} -> {:ok, :already_sent}
      _failed_or_missing -> attempt(attrs)
    end
  end

  defp attempt(attrs) do
    result = send_sms(attrs.phone, attrs.body)
    now = DateTime.utc_now()

    {status, error, sent_at} =
      case result do
        :ok -> {:sent, nil, now}
        {:error, reason} -> {:failed, reason |> inspect() |> String.slice(0, 250), nil}
      end

    Repo.insert!(
      %SmsDelivery{
        farm_id: attrs[:farm_id],
        user_id: attrs[:user_id],
        phone: attrs.phone,
        kind: attrs.kind,
        dedupe_key: attrs.dedupe_key,
        body: attrs.body,
        status: status,
        error: error,
        sent_at: sent_at
      },
      on_conflict: {:replace, [:status, :error, :sent_at, :updated_at]},
      conflict_target: :dedupe_key
    )

    case result do
      :ok -> {:ok, :sent}
      {:error, _} = error -> error
    end
  end

  defp adapter do
    Application.get_env(:cheboin, :sms_adapter, Cheboin.Notifications.NullAdapter)
  end
end
CHEBOIN_EOF

cat > lib/cheboin/notifications/africas_talking_adapter.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.AfricasTalkingAdapter do
  @moduledoc """
  Sends SMS through Africa's Talking.

  Configured from environment variables in config/runtime.exs (see
  docs/sms-setup.md). Africa's Talking answers each recipient with a status
  code: 100 (processed), 101 (sent) and 102 (queued) count as success.
  """
  @behaviour Cheboin.Notifications.Adapter

  @success_codes [100, 101, 102]

  @impl true
  def send_sms(phone, body), do: send_sms(phone, body, config())

  @doc false
  def send_sms(phone, body, config) do
    with {:ok, username} <- fetch(config, :username),
         {:ok, api_key} <- fetch(config, :api_key) do
      base_url = Keyword.get(config, :base_url, "https://api.africastalking.com")

      form =
        [username: username, to: phone, message: body]
        |> maybe_put(:from, Keyword.get(config, :sender_id))

      request =
        [
          form: form,
          headers: [{"apiKey", api_key}, {"accept", "application/json"}]
        ] ++ Keyword.get(config, :req_options, [])

      case Req.post(base_url <> "/version1/messaging", request) do
        {:ok, %Req.Response{status: status, body: response}} when status in 200..299 ->
          parse(response)

        {:ok, %Req.Response{status: status}} ->
          {:error, {:http, status}}

        {:error, exception} ->
          {:error, {:transport, Exception.message(exception)}}
      end
    end
  end

  defp parse(%{"SMSMessageData" => %{"Recipients" => [_ | _] = recipients}}) do
    case Enum.find(recipients, &(&1["statusCode"] not in @success_codes)) do
      nil -> :ok
      rejected -> {:error, {:rejected, rejected["status"] || "unknown"}}
    end
  end

  # No recipients means nothing was sent; the message field says why.
  defp parse(%{"SMSMessageData" => %{"Message" => message}}), do: {:error, {:rejected, message}}
  defp parse(_other), do: {:error, :unexpected_response}

  defp fetch(config, key) do
    case Keyword.get(config, key) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _ -> {:error, :not_configured}
    end
  end

  defp maybe_put(list, _key, nil), do: list
  defp maybe_put(list, _key, ""), do: list
  defp maybe_put(list, key, value), do: Keyword.put(list, key, value)

  defp config, do: Application.get_env(:cheboin, __MODULE__, [])
end
CHEBOIN_EOF

cat > lib/cheboin/notifications/reminder_digest.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.ReminderDigest do
  @moduledoc """
  Builds the daily reminder text. Pure: no database, easy to test.

  One SMS segment is 160 characters, so a digest is kept to about two segments
  (300) and anything that does not fit becomes "+N more".

  NOTE: the Swahili wording should be reviewed by a native speaker (ideally a
  farmer or vet) before launch.
  """

  @kind_order [:return_to_heat, :pregnancy_check, :expected_calving, :dry_off, :ready_to_rebreed]

  @labels %{
    en: %{
      return_to_heat: "Check for heat",
      pregnancy_check: "Pregnancy check",
      expected_calving: "Calving due",
      dry_off: "Dry off",
      ready_to_rebreed: "Ready to breed"
    },
    sw: %{
      return_to_heat: "Angalia joto",
      pregnancy_check: "Kipimo cha mimba",
      expected_calving: "Kuzaa kunatarajiwa",
      dry_off: "Kausha maziwa",
      ready_to_rebreed: "Tayari kupandishwa"
    }
  }

  @header "Cheboin Dairy:"
  @footer_reserve 26

  @doc "Reminders must have their `animal` loaded."
  def build(reminders, language, max_chars \\ 300) do
    lang = if language in [:en, :sw], do: language, else: :en

    items =
      reminders
      |> Enum.sort_by(& &1.due_on, Date)
      |> Enum.sort_by(&rank(&1.kind))
      |> Enum.map(&item(&1, lang))

    full = compose(items)

    if String.length(full) <= max_chars do
      full
    else
      truncate(items, max_chars, lang)
    end
  end

  defp truncate(items, max_chars, lang) do
    budget = max_chars - @footer_reserve

    {shown, _length} =
      Enum.reduce_while(items, {[], String.length(@header)}, fn item, {acc, length} ->
        new_length = length + String.length(item) + 2

        if new_length <= budget or acc == [] do
          {:cont, {[item | acc], new_length}}
        else
          {:halt, {acc, length}}
        end
      end)

    shown = Enum.reverse(shown)

    case length(items) - length(shown) do
      0 -> compose(shown)
      hidden -> compose(shown) <> " " <> footer(hidden, lang)
    end
  end

  defp compose(items), do: @header <> " " <> Enum.join(items, "; ") <> "."

  defp footer(hidden, :sw), do: "+#{hidden} zaidi. Fungua programu."
  defp footer(hidden, _lang), do: "+#{hidden} more. Open the app."

  defp item(reminder, lang) do
    "#{@labels[lang][reminder.kind]} #{animal_label(reminder.animal)}"
  end

  defp animal_label(animal) do
    [animal.tag, animal.name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" ")
  end

  defp rank(kind), do: Enum.find_index(@kind_order, &(&1 == kind)) || length(@kind_order)
end
CHEBOIN_EOF

cat > lib/cheboin/notifications/reminders.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.Reminders do
  @moduledoc """
  Texts farm owners the reminders that are due. One digest per owner, at most
  once per set of reminders, and each reminder is stamped `notified_at` once
  everyone has been told.

  Included: pending reminders due today, or overdue by no more than 7 days.
  Older ones stay in the app but are not texted, so backfilled history never
  triggers a flood of messages.
  """

  import Ecto.Query
  alias Cheboin.{Notifications, Repo}
  alias Cheboin.Accounts.{Membership, User}
  alias Cheboin.Notifications.ReminderDigest
  alias Cheboin.Reproduction.Reminder

  @lookback_days 7

  @doc "Ids of farms that have reminders waiting to be texted."
  def farms_with_due(%Date{} = today) do
    today
    |> due_unnotified_query()
    |> select([r], r.farm_id)
    |> distinct(true)
    |> Repo.all()
  end

  def due_unnotified(farm_id, %Date{} = today) do
    today
    |> due_unnotified_query()
    |> where([r], r.farm_id == ^farm_id)
    |> order_by([r], [r.due_on, r.inserted_at])
    |> preload(:animal)
    |> Repo.all()
  end

  @doc """
  Texts the farm's owners. Returns `:ok` (also when there is nothing to send)
  or `{:error, reason}` so the job can retry. A retry skips owners who already
  received the same digest.
  """
  def send_digest(farm_id, %Date{} = today) do
    reminders = due_unnotified(farm_id, today)
    recipients = owners(farm_id)

    if reminders == [] or recipients == [] do
      :ok
    else
      results = Enum.map(recipients, &deliver(&1, farm_id, reminders))

      case Enum.find(results, &match?({:error, _}, &1)) do
        nil ->
          mark_notified(reminders)
          :ok

        {:error, _reason} = error ->
          error
      end
    end
  end

  defp deliver(user, farm_id, reminders) do
    Notifications.deliver_once(%{
      farm_id: farm_id,
      user_id: user.id,
      phone: user.phone,
      kind: "reminder_digest",
      dedupe_key: dedupe_key(user, reminders),
      body: ReminderDigest.build(reminders, user.language)
    })
  end

  # Same person + same set of reminders = same key, so the same digest is
  # never sent twice, whatever day a retry happens on.
  defp dedupe_key(user, reminders) do
    hash =
      reminders
      |> Enum.map(& &1.id)
      |> Enum.sort()
      |> Enum.join(",")
      |> then(&:crypto.hash(:sha256, &1))
      |> Base.encode16(case: :lower)
      |> binary_part(0, 16)

    "reminder_digest:#{user.id}:#{hash}"
  end

  defp owners(farm_id) do
    from(u in User,
      join: m in Membership,
      on: m.user_id == u.id,
      where: m.farm_id == ^farm_id and m.role == ^:owner,
      select: u
    )
    |> Repo.all()
  end

  defp mark_notified(reminders) do
    ids = Enum.map(reminders, & &1.id)
    now = DateTime.utc_now()

    from(r in Reminder, where: r.id in ^ids)
    |> Repo.update_all(set: [notified_at: now, updated_at: now])
  end

  defp due_unnotified_query(today) do
    oldest = Date.add(today, -@lookback_days)

    from(r in Reminder,
      where:
        r.status == ^:pending and is_nil(r.notified_at) and r.due_on <= ^today and
          r.due_on >= ^oldest
    )
  end
end
CHEBOIN_EOF

# ---------------------------------------------------------------
# WORKERS
# ---------------------------------------------------------------
cat > lib/cheboin/workers/send_reminder_digest.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Workers.SendReminderDigest do
  @moduledoc "Texts one farm's owners their reminders. Retries on failure, never double-sends."
  use Oban.Worker,
    queue: :sms,
    max_attempts: 5,
    unique: [period: 86_400, keys: [:farm_id, :date]]

  alias Cheboin.Notifications.Reminders

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"farm_id" => farm_id, "date" => date}}) do
    Reminders.send_digest(farm_id, Date.from_iso8601!(date))
  end
end
CHEBOIN_EOF

cat > lib/cheboin/workers/reminder_dispatcher.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Workers.ReminderDispatcher do
  @moduledoc """
  Runs every morning (see the cron schedule in config/config.exs). Queues one
  digest job per farm that has reminders waiting.
  """
  use Oban.Worker, queue: :default, max_attempts: 3

  alias Cheboin.Clock
  alias Cheboin.Notifications.Reminders
  alias Cheboin.Workers.SendReminderDigest

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    today = Clock.today()

    for farm_id <- Reminders.farms_with_due(today) do
      %{farm_id: farm_id, date: Date.to_iso8601(today)}
      |> SendReminderDigest.new()
      |> Oban.insert()
    end

    :ok
  end
end
CHEBOIN_EOF

cat > lib/mix/tasks/cheboin.dispatch_reminders.ex <<'CHEBOIN_EOF'
defmodule Mix.Tasks.Cheboin.DispatchReminders do
  @shortdoc "Texts today's reminders now, instead of waiting for 8am"
  @moduledoc """
  Runs the daily reminder job immediately. Handy for trying it out locally:
  in development the texts are printed to the console.

      mix cheboin.dispatch_reminders
  """
  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    :ok = Cheboin.Workers.ReminderDispatcher.perform(%Oban.Job{args: %{}})
    result = Oban.drain_queue(queue: :sms)

    Mix.shell().info("Done: #{inspect(result)}")
  end
end
CHEBOIN_EOF

# ---------------------------------------------------------------
# DOCS
# ---------------------------------------------------------------
cat > ../docs/sms-setup.md <<'CHEBOIN_EOF'
# SMS setup

Cheboin Dairy sends two kinds of SMS: login codes, and a daily reminder digest
(8:00 Kenya time) to each farm's owners.

## Development

Nothing to set up. SMS are printed to the server console, including login codes.

Try the reminder digest:

1. Record an insemination dated 21 days ago (`POST /api/farms/:id/inseminations`).
   Its "check for heat" reminder is then due today.
2. Run `mix cheboin.dispatch_reminders` and read the text in the console.

## Africa's Talking

1. Create an account at https://africastalking.com and open the **Sandbox** app.
2. Create an API key.
3. Start the server with:

       AT_USERNAME=sandbox AT_API_KEY=your-key mix phx.server

   Sandbox messages show up in the simulator on the Africa's Talking dashboard.

## Going live

| Variable | Meaning |
|---|---|
| `AT_API_KEY` | Turns real SMS on. Without it, messages are logged (dev) or dropped (prod). |
| `AT_USERNAME` | Your Africa's Talking username (`sandbox` for the sandbox). |
| `AT_ENV` | `production` to use the live API. Anything else uses the sandbox. |
| `AT_SENDER_ID` | Optional approved sender name. Registering one takes time, so apply early. |

Before launch:

- Have a Swahili speaker review the wording in `lib/cheboin/notifications/reminder_digest.ex`.
- Top up the Africa's Talking balance and set a low-balance alert.
- Check the delivery log: `select status, count(*) from sms_deliveries group by 1;`

## Behaviour worth knowing

- One digest per owner per set of reminders; retries never double-send (`sms_deliveries.dedupe_key`).
- Reminders overdue by more than 7 days are not texted (they stay visible in the app).
- Failed sends are retried automatically (5 attempts) and logged with `status = failed`.
- Login codes are never stored in the delivery log.
CHEBOIN_EOF

# ---------------------------------------------------------------
# TEST SUPPORT: the test adapter can now simulate a provider failure
# ---------------------------------------------------------------
cat > test/support/test_adapter.ex <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.TestAdapter do
  @moduledoc """
  Test SMS adapter: sends the message to the calling process.
  Texts to +254700000000 fail, so tests can exercise the failure path.
  """
  @behaviour Cheboin.Notifications.Adapter

  @impl true
  def send_sms("+254700000000", _body), do: {:error, :simulated_failure}

  def send_sms(phone, body) do
    send(self(), {:sms_sent, phone, body})
    :ok
  end
end
CHEBOIN_EOF

# ---------------------------------------------------------------
# TESTS
# ---------------------------------------------------------------
cat > test/cheboin/notifications/reminder_digest_test.exs <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.ReminderDigestTest do
  use ExUnit.Case, async: true

  alias Cheboin.Herd.Animal
  alias Cheboin.Notifications.ReminderDigest
  alias Cheboin.Reproduction.Reminder

  defp reminder(kind, tag, name \\ nil, due_on \\ ~D[2026-11-26]) do
    %Reminder{kind: kind, due_on: due_on, animal: %Animal{tag: tag, name: name}}
  end

  test "one reminder, in English" do
    text = ReminderDigest.build([reminder(:pregnancy_check, "A002", "Mama")], :en)
    assert text == "Cheboin Dairy: Pregnancy check A002 Mama."
  end

  test "the same reminder, in Swahili" do
    text = ReminderDigest.build([reminder(:pregnancy_check, "A002", "Mama")], :sw)
    assert text == "Cheboin Dairy: Kipimo cha mimba A002 Mama."
  end

  test "an unknown language falls back to English" do
    assert ReminderDigest.build([reminder(:dry_off, "A001")], :fr) =~ "Dry off A001"
  end

  test "an animal without a name shows only its tag" do
    assert ReminderDigest.build([reminder(:dry_off, "A001")], :en) == "Cheboin Dairy: Dry off A001."
  end

  test "reminders are ordered by kind, then by due date" do
    text =
      ReminderDigest.build(
        [
          reminder(:dry_off, "A004"),
          reminder(:pregnancy_check, "A002", nil, ~D[2026-11-26]),
          reminder(:return_to_heat, "A001"),
          reminder(:pregnancy_check, "A003", nil, ~D[2026-11-24])
        ],
        :en
      )

    assert text ==
             "Cheboin Dairy: Check for heat A001; Pregnancy check A003; Pregnancy check A002; Dry off A004."
  end

  test "a long list is cut to fit and says how many were left out" do
    reminders = for n <- 1..40, do: reminder(:return_to_heat, "A#{String.pad_leading("#{n}", 3, "0")}", "Cow")

    text = ReminderDigest.build(reminders, :en)
    shown = length(String.split(text, "Check for heat")) - 1
    [_, hidden] = Regex.run(~r/\+(\d+) more\. Open the app\.$/, text)

    assert String.length(text) <= 300
    assert shown >= 1
    assert shown + String.to_integer(hidden) == 40
  end

  test "the cut-off footer is translated" do
    reminders = for n <- 1..40, do: reminder(:return_to_heat, "A#{n}", "Cow")
    assert ReminderDigest.build(reminders, :sw) =~ ~r/\+\d+ zaidi\. Fungua programu\.$/
  end
end
CHEBOIN_EOF

cat > test/cheboin/notifications/reminders_test.exs <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.RemindersTest do
  use Cheboin.DataCase, async: true

  import Cheboin.Fixtures
  alias Cheboin.{Accounts, Clock, Notifications, Reproduction}
  alias Cheboin.Notifications.{Reminders, SmsDelivery}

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
    test "texts the owner once, logs it, and marks reminders notified", %{farm: farm, owner: owner, today: today} do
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

    test "writes in the owner's language", %{farm: farm, owner: owner, today: today} do
      {:ok, _} = Accounts.update_user(owner, %{language: "sw"})

      assert :ok = Reminders.send_digest(farm.id, today)
      assert_received {:sms_sent, _, body}
      assert body =~ "Angalia joto A001"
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

      assert [%SmsDelivery{status: :failed}] = Repo.all(from d in SmsDelivery, where: d.farm_id == ^farm.id)
      assert length(Reminders.due_unnotified(farm.id, today)) == 1
    end
  end

  describe "Notifications.deliver_once/1" do
    defp delivery(extra \\ %{}) do
      Enum.into(extra, %{phone: "+254712000001", body: "Hello", kind: "test", dedupe_key: "test:1"})
    end

    test "sends only once per key" do
      assert {:ok, :sent} = Notifications.deliver_once(delivery())
      assert {:ok, :already_sent} = Notifications.deliver_once(delivery())

      assert_received {:sms_sent, "+254712000001", "Hello"}
      refute_received {:sms_sent, _, _}
      assert Repo.aggregate(SmsDelivery, :count) == 1
    end

    test "a failed attempt can be retried with the same key" do
      assert {:error, :simulated_failure} = Notifications.deliver_once(delivery(%{phone: "+254700000000"}))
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
CHEBOIN_EOF

cat > test/cheboin/workers_test.exs <<'CHEBOIN_EOF'
defmodule Cheboin.WorkersTest do
  use Cheboin.DataCase, async: true
  use Oban.Testing, repo: Cheboin.Repo

  import Cheboin.Fixtures
  alias Cheboin.{Clock, Reproduction}
  alias Cheboin.Workers.{ReminderDispatcher, SendReminderDigest}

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

      assert_enqueued(worker: SendReminderDigest, args: %{farm_id: farm.id, date: Date.to_iso8601(today)})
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
      assert :ok = perform_job(SendReminderDigest, %{farm_id: farm.id, date: Date.to_iso8601(today)})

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
CHEBOIN_EOF

cat > test/cheboin/notifications/africas_talking_adapter_test.exs <<'CHEBOIN_EOF'
defmodule Cheboin.Notifications.AfricasTalkingAdapterTest do
  use ExUnit.Case, async: true

  alias Cheboin.Notifications.AfricasTalkingAdapter, as: AT

  @config [
    username: "sandbox",
    api_key: "secret-key",
    sender_id: nil,
    base_url: "https://api.sandbox.africastalking.com",
    req_options: [plug: {Req.Test, AT}, retry: false]
  ]

  defp respond(recipients, message \\ "Sent") do
    fn conn ->
      Req.Test.json(conn, %{"SMSMessageData" => %{"Message" => message, "Recipients" => recipients}})
    end
  end

  test "sends the message with the right credentials and form" do
    parent = self()

    Req.Test.stub(AT, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:request, conn.request_path, Plug.Conn.get_req_header(conn, "apikey"), URI.decode_query(body)})

      Req.Test.json(conn, %{
        "SMSMessageData" => %{
          "Message" => "Sent to 1/1",
          "Recipients" => [%{"statusCode" => 101, "number" => "+254712345678", "status" => "Success"}]
        }
      })
    end)

    assert :ok = AT.send_sms("+254712345678", "Hello", @config)

    assert_received {:request, "/version1/messaging", ["secret-key"], params}
    assert params == %{"username" => "sandbox", "to" => "+254712345678", "message" => "Hello"}
  end

  test "includes the sender id when configured" do
    parent = self()

    Req.Test.stub(AT, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(parent, {:params, URI.decode_query(body)})
      respond([%{"statusCode" => 101, "status" => "Success"}]).(conn)
    end)

    assert :ok = AT.send_sms("+254712345678", "Hi", Keyword.put(@config, :sender_id, "CHEBOIN"))
    assert_received {:params, %{"from" => "CHEBOIN"}}
  end

  test "processed and queued statuses count as success" do
    for code <- [100, 102] do
      Req.Test.stub(AT, respond([%{"statusCode" => code, "status" => "Queued"}]))
      assert :ok = AT.send_sms("+254712345678", "Hi", @config)
    end
  end

  test "a rejected recipient is an error" do
    Req.Test.stub(AT, respond([%{"statusCode" => 403, "status" => "InvalidPhoneNumber"}]))
    assert {:error, {:rejected, "InvalidPhoneNumber"}} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "no recipients is an error carrying the provider's message" do
    Req.Test.stub(AT, respond([], "InvalidPhoneNumber"))
    assert {:error, {:rejected, "InvalidPhoneNumber"}} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "a bad API key (HTTP 401) is an error" do
    Req.Test.stub(AT, fn conn -> Plug.Conn.send_resp(conn, 401, "The supplied authentication is invalid") end)
    assert {:error, {:http, 401}} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "a network failure is an error" do
    Req.Test.stub(AT, fn conn -> Req.Test.transport_error(conn, :timeout) end)
    assert {:error, {:transport, _}} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "an unexpected response body is an error" do
    Req.Test.stub(AT, fn conn -> Req.Test.json(conn, %{"hello" => "world"}) end)
    assert {:error, :unexpected_response} = AT.send_sms("+254712345678", "Hi", @config)
  end

  test "missing credentials are reported, and nothing is sent" do
    assert {:error, :not_configured} = AT.send_sms("+254712345678", "Hi", [])
    assert {:error, :not_configured} = AT.send_sms("+254712345678", "Hi", Keyword.delete(@config, :api_key))
  end
end
CHEBOIN_EOF

echo ""
echo "Files written. Migrating, formatting and testing..."
mix format
mix ecto.migrate
mix test
echo ""
echo "Done. If all tests passed, delete this script and commit:"
echo "  rm setup_sms_reminders.sh"
echo "  cd .. && git add . && git commit -m 'feat(sms): add daily reminder digests with Oban and Africa'\\''s Talking'"
