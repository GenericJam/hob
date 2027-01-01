defmodule Hob.Window.FixedColorsTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Hob.Template

  alias Hob.TestSupport.FakeNative, as: Fake
  alias Hob.TestSupport.TestWindows.Scripted
  alias Hob.Window.FixedColors
  alias Hob.Window.Tree
  alias Hob.Windows

  defp classes(element), do: element |> Tree.encode() |> FixedColors.problems() |> Map.keys()

  test "a text without a colour on a background that stays is named by the background's class" do
    assigns = %{}

    assert classes(~HOB|<div class="bg-white"><div><text>Hi</text></div></div>|) == ["bg-white"]
    assert classes(~HOB|<div class="bg-slate-900">Hi</div>|) == ["bg-slate-900"]
    assert classes(~HOB|<text class="bg-[#fefefe]">Hi</text>|) == ["bg-[#fefefe]"]
    assert classes(~HOB|<div class="bg-white/90"><text>Hi</text></div>|) == ["bg-white/90"]

    assert classes(~HOB|<div class="dark:bg-white"><text>Hi</text></div>|) == ["bg-white"]
    assert classes(~HOB|<div class="bg-slate-900 dark:bg-black">Hi</div>|) == ["bg-slate-900"]

    both = ~HOB"""
    <div class="bg-white">
      <text>Hi</text>
      <div class="bg-slate-900"><text>There</text></div>
    </div>
    """

    assert classes(both) == ["bg-slate-900", "bg-white"]
  end

  test "what can be read, or isn't sure, is left alone" do
    assigns = %{}

    for element <- [
          # No text, or nothing in it.
          ~HOB|<div class="w-2 h-2 bg-white" />|,
          ~HOB|<div class="bg-white"><text>{" "}</text></div>|,
          # A colour on the text, on the same element, between, or around.
          ~HOB|<div class="bg-white"><text class="text-slate-900">Hi</text></div>|,
          ~HOB|<div class="bg-white text-slate-900"><text>Hi</text></div>|,
          ~HOB|<div class="bg-white"><div class="text-slate-900"><text>Hi</text></div></div>|,
          ~HOB|<div class="text-slate-900"><div class="bg-white"><text>Hi</text></div></div>|,
          # A colour of the theme, also between.
          ~HOB|<div class="bg-background"><text>Hi</text></div>|,
          ~HOB|<div class="bg-white"><div class="bg-muted"><text>Hi</text></div></div>|,
          # Another background in the dark.
          ~HOB|<div class="bg-white dark:bg-slate-900"><text>Hi</text></div>|,
          ~HOB|<div class="bg-white dark:bg-background"><text>Hi</text></div>|,
          ~HOB|<div class="bg-white"><text class="dark:text-black">Hi</text></div>|,
          # Nobody sees it.
          ~HOB|<div class="bg-white hidden"><text>Hi</text></div>|,
          ~HOB|<div class="bg-white"><text class="invisible">Hi</text></div>|,
          ~HOB|<div class="bg-white opacity-0"><text>Hi</text></div>|,
          # A tint, and a colour between light and dark.
          ~HOB|<div class="bg-white/10"><text>Hi</text></div>|,
          ~HOB|<div class="bg-slate-500"><text>Hi</text></div>|
        ] do
      assert classes(element) == []
    end
  end

  test "the sentence says what happens and what to write" do
    assigns = %{}
    of = &(&1 |> Tree.encode() |> FixedColors.problems() |> Map.values() |> hd())

    white = of.(~HOB|<div class="bg-white">Hi</div>|)
    assert white =~ "bg-white stays as it is"
    assert white =~ "a text on it has no colour, so that turns light with a dark system"
    assert white =~ "Write bg-card or bg-background"
    assert white =~ "(bg-white dark:bg-slate-900)"
    assert white =~ "picks its classes by the appearance can ignore this"
    assert white =~ "(bg-white text-slate-900)"
    assert white =~ "fix the app's appearance (:light"
    assert of.(~HOB|<div class="bg-slate-900">Hi</div>|) =~ "turns dark with a light system"
  end

  test "a control has the theme's text, so a colour around it doesn't help" do
    control = fn type, attrs ->
      box = %Hob.Element{type: type, attrs: [label: "Done"] ++ attrs}
      style = [background: {:rgb, 0xFFFFFF}, color: {:rgb, 0}]
      tree = Tree.encode(%Hob.Element{type: :div, attrs: [style: style], children: [box]})
      FixedColors.problems(tree)
    end

    for {type, attrs} <- [
          ui_checkbox: [],
          ui_radio_group: [],
          ui_button: [],
          ui_button: [variant: "ghost"]
        ] do
      assert %{"bg-white" => said} = control.(type, attrs)
      assert said =~ "a control on it has the theme's text"
      refute said =~ "text-slate"
    end

    # Each has a background of its own.
    for {type, attrs} <- [ui_button: [variant: "primary"], ui_input: [], ui_dialog: []],
        do: assert(control.(type, attrs) == %{})
  end

  describe "a window" do
    setup do
      start_supervised!({Fake, subscriber: self()})
      :ok
    end

    test "says each class once, in development, while the app follows the system" do
      log = log([])
      assert [_once] = Regex.scan(~r/Scripted: bg-white stays/, log)
      assert [_once] = Regex.scan(~r/Scripted: bg-black stays/, log)
      refute log =~ "SECRET"

      assert log(dev_warnings: false) == ""
      assert log(appearance: :light) == ""
    end

    # What is logged while the window draws white, white again, and then black.
    defp log(opts) do
      opts = Keyword.merge([native: Fake, dev_warnings: true], opts)
      windows = start_supervised!({Windows, opts})

      log =
        capture_log(fn ->
          render = fn assigns ->
            ~HOB"""
            <div>
              <div class="bg-white"><text>SECRET {@count}</text></div>
              <div :if={@count > 1} class="bg-black"><text>SECRET</text></div>
            </div>
            """
          end

          name = make_ref()
          {:ok, id, pid} = Windows.open(windows, name, Scripted, %{render: render, count: 0})

          for count <- 1..3 do
            Fake.click(id, &Hob.Socket.assign(&1, :count, count))
            assert_receive {:hob_fake, :update, ^id, _frame, _drained}
          end

          :sys.get_state(pid)
          Windows.close(windows, name)
        end)

      stop_supervised!(Windows)
      log
    end
  end
end
