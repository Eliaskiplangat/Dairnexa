defmodule Dairnexa.Reproduction.TimelineTest do
  use ExUnit.Case, async: true

  alias Dairnexa.Reproduction.Timeline

  test "schedules the standard timeline from an insemination date" do
    assert Timeline.for_insemination(~D[2026-01-01]) == [
             %{kind: :return_to_heat, due_on: ~D[2026-01-22]},
             %{kind: :pregnancy_check, due_on: ~D[2026-03-02]},
             %{kind: :dry_off, due_on: ~D[2026-08-12]},
             %{kind: :expected_calving, due_on: ~D[2026-10-11]}
           ]
  end

  test "intervals can be overridden per farm" do
    timeline = Timeline.for_insemination(~D[2026-01-01], %{gestation_days: 280})

    assert %{due_on: ~D[2026-10-08]} = Enum.find(timeline, &(&1.kind == :expected_calving))
    assert %{due_on: ~D[2026-08-09]} = Enum.find(timeline, &(&1.kind == :dry_off))
  end

  test "ready to rebreed is 60 days after calving by default" do
    assert Timeline.after_calving(~D[2026-10-11]) ==
             %{kind: :ready_to_rebreed, due_on: ~D[2026-12-10]}
  end

  test "the timeline crosses year boundaries correctly" do
    timeline = Timeline.for_insemination(~D[2026-12-01])
    assert %{due_on: ~D[2026-12-22]} = Enum.find(timeline, &(&1.kind == :return_to_heat))
    assert %{due_on: due} = Enum.find(timeline, &(&1.kind == :expected_calving))
    assert due.year == 2027
  end
end
