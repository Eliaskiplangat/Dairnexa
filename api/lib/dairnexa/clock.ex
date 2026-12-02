defmodule Dairnexa.Clock do
  @moduledoc """
  "Today" for a farmer in Kenya. East Africa Time is UTC+3 with no daylight
  saving, so a fixed offset is exact and needs no timezone database. This
  matters at night: 11pm in Dairnexa is already tomorrow in UTC terms only
  after 9pm UTC, and farmers expect the local date.
  """

  @eat_offset_seconds 3 * 60 * 60

  def today do
    DateTime.utc_now() |> DateTime.add(@eat_offset_seconds) |> DateTime.to_date()
  end
end
