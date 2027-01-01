defmodule Hob.Display.Native.Stream do
  @moduledoc false
  # `Hob.Stream` for `Hob.Display.Native`: the handle is `{display, native_stream}`;
  # the calling process pushes to the native stream directly.

  @behaviour Hob.Stream

  alias Hob.Stream.Native

  @impl Hob.Stream
  def push({_display, stream}, data, frame), do: Native.push(stream, data, frame)

  @impl Hob.Stream
  # The display lets go of the stream (and stops watching its owner) as it closes it; a
  # display that stopped closed its streams already.
  def close({display, stream}) do
    Hob.Display.Native.close_stream(display, stream)
  catch
    :exit, _reason -> :ok
  end

  @impl Hob.Stream
  def stats({_display, stream}), do: Native.stats(stream)

  @impl Hob.Stream
  def await_presented({_display, stream}, seq, timeout),
    do: Native.await_presented(stream, seq, timeout)
end
