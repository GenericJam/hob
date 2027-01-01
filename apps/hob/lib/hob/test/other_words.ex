defmodule Hob.Test.OtherWords do
  @moduledoc false
  # Helpers that `Phoenix.LiveViewTest` and its like have and hob hasn't, and what does the same here.
  # `Hob.Test` has a function for each that raises with this.

  @open "window = open_window!(MyApp.Main) opens a window, and returns it alone, without :ok"
  @name ~s|click(window, id: "add") or find!(window, id: "add"): an element is named where it is used|
  @click ~s|click(window, id: "add"), click(window, text: "Add") or click(window, :add), the tag of on_click|
  @change ~s|change(window, [id: "name"], "Ada") for typing "Ada" there, or change(window, :name, "Ada") | <>
            "with the tag of on_change"
  @submit ~s|submit(window, [id: "name"], "Ada") for Enter in a field with "Ada" in it, or | <>
            ~s|submit(window, :add, "Ada") with the tag of on_submit|
  @says ~s|has_element?(window, id: "status", text: "Saved") for one element, or | <>
          ~s|text(window) =~ "Saved" for the whole window|
  @key ~s|press_shortcut(window, "primary-s") for a shortcut, or | <>
         ~s|dispatch(window, {:keydown, tag, %{key: "a"}}) where on_keydown is|

  # type/2 is there, for a native UI.
  @words [
    live: {[2, 3], @open},
    live_isolated: {[2, 3], @open},
    open_window: {[1, 2, 3], @open},
    element: {[2, 3], @name},
    form: {[2, 3], @change},
    render_click: {[1, 2, 3], @click},
    click: {[1], @click},
    click_button: {[2, 3], @click},
    render_change: {[1, 2, 3], @change},
    fill_in: {[3, 4], @change},
    type: {[3], @change <> ". type/2 is for a UI of a test with native:"},
    render_submit: {[1, 2, 3], @submit},
    render_keydown: {[2, 3], @key},
    render_async: {[1, 2], "await_async(window) waits until the tasks have ended"},
    has_element?: {[3], @says},
    has_text?: {[2, 3], @says},
    assert_text: {[2, 3], @says}
  ]

  @doc "Their names, with each number of arguments."
  @spec names() :: [{atom(), arity()}]
  def names, do: for({name, {arities, _text}} <- @words, arity <- arities, do: {name, arity})

  @doc "What to write in place of one."
  @spec instead(atom(), arity()) :: String.t()
  def instead(name, arity) do
    {_arities, text} = Keyword.fetch!(@words, name)
    "#{name}/#{arity} isn't a helper for a Hob.Window. Write: " <> text
  end
end
