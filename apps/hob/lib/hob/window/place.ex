defmodule Hob.Window.Place do
  @moduledoc """
  Remembers where a window was, for the option `:remember` of `Hob.Window.Options`.

  Runs in the window's process. A window that is being moved tells its place many times a second,
  so it is saved a second after the first change, as it is then, and when the window ends.
  """

  alias Hob.WindowPlacement

  @save_after_ms 1_000

  defstruct [:name, :placement, saving?: false]

  @type t :: %__MODULE__{
          name: atom() | String.t(),
          placement: WindowPlacement.t() | nil,
          saving?: boolean()
        }

  @doc """
  The options for the native side, with the place that is remembered, and what to keep of it.
  """
  @spec restore(map(), module()) :: {Hob.Native.options(), t() | nil}
  def restore(%{remember: nil} = options, _native), do: {Map.delete(options, :remember), nil}

  def restore(%{remember: name} = options, native) do
    options = Map.delete(options, :remember)

    case WindowPlacement.load(name) do
      {:ok, placement} ->
        placement = WindowPlacement.restore(placement, displays(native))
        {%{options | place: placement}, %__MODULE__{name: name}}

      :not_found ->
        {options, %__MODULE__{name: name}}
    end
  end

  # Without them the window opens where it was, seen or not by the native side.
  defp displays(native) do
    case native.displays() do
      {:ok, displays} -> displays
      {:error, _reason} -> []
    end
  end

  @doc "Notes the place among a window's native events, if there is one."
  @spec note(t() | nil, [Hob.Native.event()]) :: t() | nil
  def note(nil, _events), do: nil

  def note(place, events) do
    case for({:window, :place, placement} <- events, do: placement) do
      [] ->
        place

      placements ->
        unless place.saving?, do: Process.send_after(self(), :hob_save_place, @save_after_ms)
        %{place | placement: List.last(placements), saving?: true}
    end
  end

  @doc "Saves what was noted since the last time."
  @spec save(t() | nil) :: t() | nil
  def save(%__MODULE__{saving?: true} = place) do
    # Nothing here is worth more than the window.
    _ = WindowPlacement.save(place.name, place.placement)
    %{place | saving?: false}
  end

  def save(place), do: place
end
