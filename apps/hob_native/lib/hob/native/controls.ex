defmodule Hob.Native.Controls do
  @moduledoc false
  # Says which controls of hob_components a tree has that the native library was built without.
  # The library refuses such a tree with a bare `ArgumentError`.

  @controls MapSet.new(Hob.Components.NativeContract.capabilities().components)

  @doc "Why a library built for `host` can't draw `tree`, or nil if it has every control in it."
  @spec refusal(term(), atom()) :: String.t() | nil
  def refusal(_tree, :gpui_component), do: nil

  def refusal(tree, host) do
    case tree |> used(MapSet.new()) |> Enum.sort() do
      [] ->
        nil

      controls ->
        """
        this app's native library has no controls (its host is #{inspect(host)}), and a window uses \
        #{Enum.map_join(controls, ", ", &name/1)}. The host with controls is the default: take \
        `host: #{inspect(host)}` out of `config :hob_native, Hob.Native` and HOB_NATIVE_HOST out of the \
        environment, and compile again.\
        """
    end
  end

  defp used(%{type: type, children: children}, found) do
    found = if type in @controls, do: MapSet.put(found, type), else: found
    Enum.reduce(children, found, &used/2)
  end

  defp used(_text, found), do: found

  defp name(control), do: "UI." <> String.replace_prefix(Atom.to_string(control), "ui_", "")
end
