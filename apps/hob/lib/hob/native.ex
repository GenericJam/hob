defmodule Hob.Native do
  @moduledoc """
  Availability information for the optional native GPUI backend.

  Application code normally uses `Hob.Runtime`, `Hob.Display.Native`,
  `Hob.Image`, and `Hob.Text.Buffer` rather than calling the native backend
  directly. The latter three capabilities are provided by the `hob_native`
  package; without it, native-backed APIs return
  `{:error, :native_backend_unavailable}`.
  """

  alias Hob.Native.Backend

  @doc "Reports whether the configured native backend loaded successfully."
  @spec available?() :: boolean()
  def available?, do: Backend.available?()

  @doc "Deprecated alias for `available?/0`."
  @deprecated "Use available?/0"
  @spec compiled?() :: boolean()
  def compiled?, do: available?()
end
