defmodule Hob.Surface.Outbox do
  @moduledoc """
  What a program still has to be told, kept small while it is busy.

  The latest size, visibility, theme and focus replace the earlier ones. Pointer moves with
  nothing between them become the last one, and wheel turns become their sum. Presses, keys
  and messages are kept, in order, up to a limit.
  """

  alias Hob.Surface

  @max_events 1_000

  @enforce_keys [:max_message_bytes]
  defstruct [:max_message_bytes, events: [], count: 0, message_bytes: 0]

  @type item :: Surface.event() | {:message, json :: binary()}
  @type t :: %__MODULE__{
          max_message_bytes: pos_integer(),
          events: [item()],
          count: non_neg_integer(),
          message_bytes: non_neg_integer()
        }

  @doc "An empty outbox that holds up to `max_message_bytes` of messages."
  @spec new(pos_integer()) :: t()
  def new(max_message_bytes), do: %__MODULE__{max_message_bytes: max_message_bytes}

  @doc "Adds an event or a message, or returns `:full`, which leaves it out."
  @spec put(t(), item()) :: {:ok, t()} | :full
  def put(
        %{events: [{:pointer, %{phase: :move}} | rest]} = outbox,
        {:pointer, %{phase: :move}} = event
      ),
      do: {:ok, %{outbox | events: [event | rest]}}

  def put(
        %{events: [{:wheel, %{modifiers: modifiers} = last} | rest]} = outbox,
        {:wheel, %{modifiers: modifiers} = turn}
      ) do
    sum = %{turn | dx: last.dx + turn.dx, dy: last.dy + turn.dy}
    {:ok, %{outbox | events: [{:wheel, sum} | rest]}}
  end

  def put(outbox, {kind, _value} = event) when kind in [:resize, :visible, :theme, :focus] do
    events = [event | List.keydelete(outbox.events, kind, 0)]
    {:ok, %{outbox | events: events, count: length(events)}}
  end

  def put(%{count: count}, _event) when count >= @max_events, do: :full

  def put(outbox, {:message, json} = event) do
    bytes = outbox.message_bytes + byte_size(json)

    if bytes <= outbox.max_message_bytes,
      do: {:ok, add(%{outbox | message_bytes: bytes}, event)},
      else: :full
  end

  def put(outbox, event), do: {:ok, add(outbox, event)}

  defp add(outbox, event),
    do: %{outbox | events: [event | outbox.events], count: outbox.count + 1}

  @doc "Everything in the outbox, oldest first, and the outbox emptied."
  @spec take(t()) :: {[item()], t()}
  def take(outbox), do: {Enum.reverse(outbox.events), new(outbox.max_message_bytes)}
end
