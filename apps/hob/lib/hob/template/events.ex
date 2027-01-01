defmodule Hob.Template.Events do
  @moduledoc """
  Under which names a template takes its events: `on_click` in a `Hob.Window`, `phx-click` in a `Hob.View`.

  The module that a template is compiled in says which it is. Any other module may have function
  components for both, so there either name is right, and it is seen when they are drawn.
  """

  alias Hob.Event.Tag

  @typedoc "Who draws the template; `nil` if that isn't known."
  @type drawn_by :: :window | :view | nil

  @doc "Who draws the templates of the module that is being compiled."
  @spec drawn_by(Macro.Env.t()) :: drawn_by()
  def drawn_by(%Macro.Env{module: nil}), do: nil

  def drawn_by(%Macro.Env{module: module}) do
    behaviours =
      if Module.open?(module), do: Module.get_attribute(module, :behaviour, []), else: []

    case {Hob.Window in behaviours, Hob.View in behaviours} do
      {true, false} -> :window
      {false, true} -> :view
      _both_or_neither -> nil
    end
  end

  @doc "Those of an element's names that count there."
  @spec names(Enumerable.t(String.t()), drawn_by()) :: [String.t()]
  def names(names, drawn_by), do: Enum.reject(names, &other?(&1, drawn_by))

  @doc """
  What to say about the name of an event that `called` has, but under the other name, or `nil`. `known`
  are all its names.
  """
  @spec other_name(String.t(), String.t(), Enumerable.t(String.t()), drawn_by()) ::
          String.t() | nil
  def other_name(name, called, known, drawn_by) do
    if other?(name, drawn_by) and name in known do
      case {drawn_by, Enum.find(other_names(name), &(&1 in known))} do
        {_drawn_by, nil} ->
          nil

        {:window, on} ->
          "#{name} on a #{called}: in a Hob.Window write #{on}={...}. It arrives as #{message(on)}. " <>
            elsewhere("Hob.View")

        {:view, native} ->
          ~s(#{name} on a #{called} is for a Hob.Window; in a Hob.View write #{native}="...". ) <>
            elsewhere("Hob.Window")
      end
    end
  end

  # A package's control may have a name of its own, as `phx-zoom`. That is no event of hob.
  defp other?("phx-" <> _name = name, :window), do: other_names(name) != []
  defp other?("on_" <> _name = name, :view), do: other_names(name) != []
  defp other?(_name, _drawn_by), do: false

  defp other_names(name) do
    for {on, native} <- Tag.names(),
        {one, other} <- [{on, native}, {native, on}],
        Atom.to_string(one) == name,
        do: Atom.to_string(other)
  end

  defp elsewhere(kind), do: "A component for a #{kind} goes into a module of its own"

  @doc "How an event is written there: `on_click={...}`, or both ways if it isn't known where."
  @spec written(atom(), drawn_by()) :: String.t()
  def written(on, :window), do: "#{on}={...}"
  def written(on, :view), do: ~s(#{Tag.native_name(on, :div)}="...")
  def written(on, nil), do: "#{written(on, :window)}, or #{written(on, :view)} in a Hob.View"

  defp message("on_" <> kind) do
    brings =
      if Enum.any?(Tag.kinds(), &("#{&1}" == kind and Tag.info?(&1))), do: "info", else: "value"

    "{:#{kind}, tag, #{brings}}"
  end
end
