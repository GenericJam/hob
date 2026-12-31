defmodule Hob.Stream.Native do
  @moduledoc """
  The streams of `Hob.Stream.open/2`, by their native handle. Whoever pushes a frame hands it to
  the native side itself.
  """

  @behaviour Hob.Stream

  alias Hob.Native.Backend

  @reasons Map.new(
             ~w(closed timeout unknown_frame invalid_jpeg invalid_frame_size odd_frame_size
                invalid_frame_stride frame_data_too_short hob_runtime_stopped owner_is_dead)a,
             &{Atom.to_string(&1), &1}
           )

  @doc "Opens the stream `name` for `owner`; returns its handle."
  @spec open(String.t(), pid()) :: {:ok, reference()} | {:error, term()}
  def open(name, owner), do: known(Backend.stream_open_shared(name, owner))

  @impl Hob.Stream
  def push(stream, data, %{format: format, width: width, height: height, stride: stride}) do
    known(Backend.stream_push(stream, data, Atom.to_string(format), width, height, stride))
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
