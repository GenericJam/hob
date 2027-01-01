defmodule Hob.Test.OtherWords do
  @moduledoc false
  # Helpers that `Phoenix.LiveViewTest` and its like have and hob hasn't. Here is a function for each, that
  # raises and says what does the same. A test with `use Hob.Test` calls these, and `Hob.Test` has none of
  # them: who imports that one may have an `element/2` of their own.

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
    type: {[2, 3], @change <> ". type/2 is for a UI of a test with native:"},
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

  for {name, {arities, _text}} <- @words, arity <- arities do
    @spec unquote(name)(unquote_splicing(List.duplicate({:term, [], []}, arity))) :: no_return()
    def unquote(name)(unquote_splicing(List.duplicate({:_, [], __MODULE__}, arity))),
      do: raise(ArgumentError, instead(unquote(name), unquote(arity)))
  end

  @doc "What to write in place of one."
  @spec instead(atom(), arity()) :: String.t()
  def instead(name, arity) do
    {_arities, text} = Keyword.fetch!(@words, name)
    "#{name}/#{arity} isn't a helper for a Hob.Window. Write: " <> text
  end
end
