defmodule Hob.Native.Tools do
  @moduledoc """
  What `Hob.Inspector` asks of a native window: its layout, its pixels, input as the system would
  send it, frames and time.

  `Hob.Display.Native` and `Hob.Native.GPUI` both answer with this. The functions are those of
  `Hob.Display`, which has their docs, with a native runtime in the place of the display.
  """

  alias Hob.Native.Backend

  @type runtime :: reference()
  @type window_id :: pos_integer()

  @spec await_frame(runtime(), window_id(), pos_integer()) :: :ok | {:error, term()}
  def await_frame(runtime, window_id, timeout),
    do: runtime |> Backend.await_frame(window_id, timeout) |> drawn()

  @spec await_frame_after(runtime(), window_id(), non_neg_integer(), pos_integer()) ::
          :ok | {:error, term()}
  def await_frame_after(runtime, window_id, generation, timeout),
    do: runtime |> Backend.await_frame_after(window_id, generation, timeout) |> drawn()

  @spec frame_token(runtime(), window_id()) :: {:ok, non_neg_integer()} | {:error, term()}
  def frame_token(runtime, window_id), do: runtime |> Backend.frame_token(window_id) |> named()

  @spec inspect_layout(runtime(), window_id()) :: {:ok, map()} | {:error, term()}
  def inspect_layout(runtime, window_id), do: Backend.inspect_layout(runtime, window_id)

  @spec inspect_window(runtime(), window_id()) :: {:ok, map()} | {:error, term()}
  def inspect_window(runtime, window_id),
    do: runtime |> Backend.inspect_window(window_id) |> named()

  @spec capture_window(runtime(), window_id(), keyword()) :: {:ok, map()} | {:error, term()}
  def capture_window(runtime, window_id, opts) do
    rect =
      case Keyword.get(opts, :rect) do
        nil -> []
        {x, y, w, h} -> Enum.map([x, y, w, h], &(&1 / 1))
      end

    case Backend.capture_window(runtime, window_id, rect) do
      {:error, "capture_unsupported" <> _} -> {:error, :capture_not_built}
      {:error, "capture_unavailable: " <> reason} -> {:error, {:capture_unavailable, reason}}
      other -> named(other)
    end
  end

  @spec capture_support() :: :ok | {:error, String.t()}
  def capture_support do
    case Backend.capture_support() do
      {:ok, nil} ->
        :ok

      {:error, "capture_unsupported" <> _} ->
        {:error, "this native library was built without window capture (MIX_ENV=prod or release)"}

      {:error, "capture_unavailable: " <> reason} ->
        {:error, reason}

      {:error, reason} ->
        {:error, to_string(reason)}
    end
  end

  @spec inject_input(runtime(), window_id(), map()) :: :ok | {:error, term()}
  def inject_input(runtime, window_id, input) do
    # A file drag's paths follow the kind, button and key.
    names =
      [Map.fetch!(input, :kind), Map.get(input, :button) || "", Map.get(input, :key) || ""] ++
        (Map.get(input, :paths) || [])

    numbers = Enum.map([:x, :y, :delta_x, :delta_y, :clicks], &((Map.get(input, &1) || 0) / 1))
    modifiers = Map.get(input, :modifiers) || []

    with {:ok, _done} <-
           runtime |> Backend.inject_input(window_id, names, numbers, modifiers) |> named(),
         do: :ok
  end

  @spec inject_event(runtime(), map()) :: {:ok, term()} | {:error, term()}
  def inject_event(runtime, event), do: Backend.inject_event(runtime, event)

  @spec frame_times(runtime(), window_id(), non_neg_integer()) :: {:ok, map()} | {:error, term()}
  def frame_times(runtime, window_id, since), do: Backend.frame_times(runtime, window_id, since)

  @spec observe_input(runtime(), :start | :drain | :stop) :: {:ok, [map()]} | {:error, term()}
  def observe_input(runtime, action) when action in [:start, :drain, :stop],
    do: Backend.observe_input(runtime, Atom.to_string(action))

  @spec os_accessibility(runtime(), window_id()) :: {:ok, map()} | {:error, term()}
  def os_accessibility(runtime, window_id) do
    case Backend.os_accessibility(runtime, window_id) do
      {:error, "os_accessibility_unsupported: " <> reason} -> {:error, {:unsupported, reason}}
      other -> named(other)
    end
  end

  @spec clock(runtime(), request :: term()) :: {:ok, map()} | {:error, term()}
  def clock(runtime, request) do
    {action, ms, caret} = clock_args(request)

    case Backend.clock(runtime, action, ms, caret) do
      {:error, "frame_timeout" <> _} -> {:error, :timeout}
      other -> named(other)
    end
  end

  defp clock_args(:status), do: {"status", 0, ""}

  defp clock_args({action, caret}) when action in [:pause, :resume, :finish],
    do: {Atom.to_string(action), 0, clock_caret(caret)}

  defp clock_args({:advance, ms, caret}) when is_integer(ms) and ms >= 0,
    do: {"advance", ms, clock_caret(caret)}

  defp clock_caret(caret) when caret in [:hide, :initial], do: Atom.to_string(caret)

  @doc "The requests of `Hob.Display.environment/2` but those about the UI scale, which each of the two keeps in its own way."
  @spec environment(runtime(), request :: term()) :: {:ok, map()} | {:error, term()}
  def environment(_runtime, :text_scale), do: text_scale("read", 0.0)
  def environment(_runtime, {:text_scale, :system}), do: text_scale("simulate", 0.0)

  def environment(_runtime, {:text_scale, scale}) when is_number(scale) and scale > 0,
    do: text_scale("simulate", scale / 1)

  def environment(runtime, :appearance), do: appearance(runtime, "")

  def environment(runtime, {:appearance, mode}) when mode in [:light, :dark, :system],
    do: appearance(runtime, Atom.to_string(mode))

  def environment(runtime, {:clipboard, :get}), do: clipboard(runtime, "read", "")
  def environment(runtime, {:clipboard, :clear}), do: clipboard(runtime, "clear", "")

  def environment(runtime, {:clipboard, {:set, text}}) when is_binary(text),
    do: clipboard(runtime, "write", text)

  def environment(_runtime, request), do: {:error, {:invalid_request, request}}

  defp text_scale(action, scale) do
    with {:ok, {scale, simulated}} <- Backend.text_scale(action, scale),
         do: {:ok, %{text_scale: scale, simulated: simulated}}
  end

  defp appearance(runtime, mode) do
    with {:ok, {name, simulated, drawn}} <- Backend.appearance(runtime, mode),
         do:
           {:ok,
            %{
              appearance: String.to_existing_atom(name),
              simulated: simulated,
              drawn: String.to_existing_atom(drawn)
            }}
  end

  defp clipboard(runtime, action, text) do
    with {:ok, text} <- Backend.clipboard(runtime, action, text), do: {:ok, %{text: text}}
  end

  defp drawn({:ok, _window_id}), do: :ok
  defp drawn({:error, "window_closed"}), do: {:error, :window_closed}
  defp drawn(error), do: named(error)

  defp named({:error, "unknown_window"}), do: {:error, :window_not_found}
  defp named({:error, "hob_command_timeout"}), do: {:error, :timeout}
  defp named({:error, "hob_runtime_stopped"}), do: {:error, :runtime_stopped}
  defp named(other), do: other
end
