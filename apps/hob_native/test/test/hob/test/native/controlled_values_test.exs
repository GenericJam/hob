defmodule Hob.Test.Native.ControlledValuesTest do
  # A control can hold less than any value a view gives it: a single line has no line
  # breaks, a select only its options, a slider a smaller number. What it makes of the
  # view's value is no edit of the user's. Reported as one, it changes the app's data, and
  # a view that keeps its own value is asked again with every frame.
  use Hob.Test, native: [size: {640, 640}]
  use ExUnitProperties

  defmodule FieldsView do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <text>{assigns.note}</text>
        <UI.input id="line" label="Line" value={assigns.value} phx-change="edited" />
        <UI.input id="lines" label="Lines" value={assigns.value} multiline={true} phx-change="edited" />
        <UI.input id="wrapped" label="Wrapped" value={assigns.value} multiline={true} newlines={false} phx-change="edited" />
        <UI.input id="masked" label="Masked" value={assigns.value} masked={true} phx-change="edited" />
      </div>
      """
    end
  end

  defmodule ChoicesView do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col gap-2 p-4">
        <text>{assigns.note}</text>
        <UI.select id="select" label="Select" value={assigns.selected} options={assigns.options} phx-change="edited" />
        <UI.combobox id="combobox" label="Combobox" value={assigns.value} options={assigns.options} phx-change="edited" />
        <UI.slider id="slider" label="Slider" value={assigns.number} min={-2000.0} max={2000.0} step={0.1} phx-change="edited" />
      </div>
      """
    end
  end

  # Text with much of what an editor may treat specially.
  defp text do
    [
      string(:printable, max_length: 6),
      member_of(["\n", "\r", "\r\n", "\t", " ", "\0", "\u2028", "e\u0301", "\u200D", "👩‍👩‍👧", "שלום"])
    ]
    |> one_of()
    |> list_of(max_length: 5)
    |> map(&Enum.join/1)
  end

  property "rendering a value into a text field is never an edit", %{ui: ui} do
    check all(
            id <- member_of(~w(line lines wrapped masked)),
            values <- list_of(text(), min_length: 1, max_length: 4)
          ) do
      forget_events(ui)
      render(ui, FieldsView, value: "", note: "")
      focus(ui, id)
      settle(ui)

      for value <- values, note <- ["first", "again"] do
        render(ui, FieldsView, value: value, note: note)
        settle(ui)
      end

      refute_received {:hob, ^ui, {:event, _event}}
      last = values |> List.last() |> Hob.ShownText.new()
      assert shown(ui, "line") == String.replace(last, ["\n", "\r", "\t"], "")
      assert shown(ui, "lines") == last
      assert shown(ui, "wrapped") == last
    end
  end

  # Half of a CRLF can't be selected, nor replaced.
  test "a multi-line field takes a value whose line breaks changed", %{ui: ui} do
    render(ui, FieldsView, value: "a\r\nb", note: "")
    focus(ui, "lines")
    settle(ui)

    for value <- ["a\nb", "a\r\nb", "a\rb", "\r\n", "\n"] do
      render(ui, FieldsView, value: value, note: "")
      settle(ui)
      assert shown(ui, "lines") == value
    end

    refute_received {:hob, ^ui, {:event, _event}}
  end

  test "a line break in a single-line field's value stays the app's until the user edits",
       %{ui: ui} do
    render(ui, FieldsView, value: "Foo\n", note: "")
    focus(ui, "line")
    settle(ui)

    for note <- ["one", "two"] do
      render(ui, FieldsView, value: "Foo\n", note: note)
      settle(ui)
    end

    refute_received {:hob, ^ui, {:event, _event}}

    type(ui, "x")
    assert_receive {:hob, ^ui, {:event, %{type: :change, event: "edited", value: value}}}
    assert value in ["xFoo", "Foox"]
  end

  property "rendering a value into a select, combobox or slider is never an edit", %{ui: ui} do
    step =
      fixed_map(%{
        # A combobox takes a value that is none of its options, a select doesn't.
        value: one_of([nil, member_of(~w(a b c)), choice()]),
        selected: integer(-1..3),
        # `uniq_list_of/2` gives up when the same few values are drawn ten times in a row.
        options:
          map(list_of(one_of([member_of(~w(a b c)), option()]), max_length: 4), &Enum.uniq/1),
        number: float(min: -2000.0, max: 2000.0)
      })

    check all(
            # The focus on nothing, the select, the combobox or the slider.
            tabs <- integer(0..3),
            steps <- list_of(step, min_length: 1, max_length: 4)
          ) do
      forget_events(ui)

      for {step, index} <- Enum.with_index(steps), note <- ["first #{index}", "again #{index}"] do
        selected = if step.selected >= 0, do: Enum.at(step.options, step.selected)
        options = Enum.map(step.options, &%{label: "Option #{&1}", value: &1})

        render(
          ui,
          ChoicesView,
          %{step | selected: selected, options: options} |> Map.put(:note, note)
        )

        settle(ui)
        if step == hd(steps) and note =~ "first 0", do: for(_ <- 1..tabs//1, do: press(ui, :tab))
      end

      refute_received {:hob, ^ui, {:event, _event}}
    end
  end

  defp option, do: filter(choice(), &(&1 != ""))

  # It comes back in an event, so one with a zero byte is refused.
  defp choice, do: filter(text(), &Hob.ShownText.plain?/1)

  # Of a run that failed, so that shrinking it doesn't find them again.
  defp forget_events(ui) do
    receive do
      {:hob, ^ui, {:event, _event}} -> forget_events(ui)
    after
      0 -> :ok
    end
  end

  # An empty field gives no value.
  defp shown(ui, id), do: accessible(ui, id)[:value] || ""
end
