defmodule Hob.Native.GPUI.Paths do
  @moduledoc "Makes what the native side takes of a request for a dialog (`c:Hob.Native.ask_for_paths/4`)."

  alias Hob.Event.Tag

  @spec to_payload(Hob.Native.paths_kind(), term(), Hob.Native.paths_options()) :: map()
  def to_payload(kind, tag, options) do
    %{
      kind: kind,
      tag: Tag.encode(kind, tag),
      multiple: options.multiple,
      button: options.button,
      directory: options.directory || home(),
      name: options.name
    }
  end

  # Only a dialog to save starts somewhere, and it has to.
  defp home, do: System.user_home() || File.cwd!()
end
