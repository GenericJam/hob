defmodule Hob.Stream.Native do
  @moduledoc """
  The streams of `Hob.Stream.open/2`, by their native handle. Whoever pushes a frame hands it to
  the native side itself.
  """

  @behaviour Hob.Stream

  require Logger

  alias Hob.Native.Backend
  alias Hob.Raster

  @reasons Map.new(
             ~w(closed timeout unknown_frame invalid_jpeg invalid_frame_size odd_frame_size
                invalid_frame_stride frame_data_too_short frame_too_large hob_runtime_stopped owner_is_dead)a,
             &{Atom.to_string(&1), &1}
           )

  @doc "Opens the stream `name` for `owner`; returns its handle."
  @spec open(String.t(), pid()) :: {:ok, reference()} | {:error, term()}
  def open(name, owner), do: known(Backend.stream_open_shared(name, owner))

  @impl Hob.Stream
  def push(stream, data, %{format: format, width: width, height: height, stride: stride}) do
    case Backend.stream_push(stream, data, Atom.to_string(format), width, height, stride) do
      {:error, {"too_large", measures, name}} ->
        # The native side gives the name with the first one only.
        if name,
          do:
            Logger.warning(
              "[hob] stream #{inspect(name)} refused a frame, and goes on with the next: " <>
                Raster.size_refused(measures)
            )

        {:error, :too_large}

      pushed ->
        known(pushed)
    end
  end

  @impl Hob.Stream
  def close(stream) do
    {:ok, :ok} = Backend.stream_close(stream)
    :ok
  end

  @impl Hob.Stream
  def stats(stream) do
    with {:ok, stats} <- Backend.stream_stats(stream),
         do: {:ok, Map.update!(stats, :last_error, &(&1 && reason(&1)))}
  end

  @impl Hob.Stream
  def await_presented(stream, seq, timeout) do
    with {:ok, _seq} <- known(Backend.stream_await(stream, seq, timeout)), do: :ok
  end

  @doc "The atom for a reason the native side gives; any other reason stays."
  @spec reason(term()) :: term()
  def reason(reason), do: Map.get(@reasons, reason, reason)

  defp known({:error, reason}), do: {:error, reason(reason)}
  defp known(ok), do: ok
end
