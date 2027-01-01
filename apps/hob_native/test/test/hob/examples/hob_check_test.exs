Hob.TestSupport.Examples.load!(:hob_check)

defmodule Hob.Examples.HobCheckTest do
  use Hob.Test, async: true

  @moduletag :tmp_dir
  @steps_dir Path.expand("../../../../../hob/examples/hob_check/steps", __DIR__)

  for file <- Path.wildcard(Path.join(@steps_dir, "*.exs")) do
    test "#{Path.basename(file)} has a pair of buttons for each step, and the answer is kept",
         %{tmp_dir: tmp} do
      {steps, _bindings} = Code.eval_file(unquote(file))
      results = Path.join(tmp, "results.txt")
      runtime = start_check!(steps, results)

      for {id, _title, _text} <- steps do
        press_button(runtime, "#{id}-worked")
        press_button(runtime, "#{id}-failed")
        assert %{answers: %{^id => "failed"}} = assigns(runtime)
      end

      written = File.read!(results)

      for {id, _title, _text} <- steps do
        assert [_before, _between, _after] = String.split(written, "answer to #{id}: ")
      end
    end
  end

  test "keeps what the app received, letter for letter, and earlier runs", %{tmp_dir: tmp} do
    results = Path.join(tmp, "results.txt")
    File.write!(results, "an earlier run\n")
    runtime = start_check!([{"typing", "Typing", "Type."}], results)

    change(runtime, "typed:single", "日本é")

    assert ["an earlier run", line] = results |> File.read!() |> String.split("\n", trim: true)
    assert line =~ ~s(text in single: "日本é")
  end

  test "the section, the box and the menu keep what was chosen", %{tmp_dir: tmp} do
    runtime = start_check!([{"controls", "Controls", "Try."}], Path.join(tmp, "results.txt"))

    change(runtime, attrs(runtime, "framework")[:"phx-change"], "Ash")
    change(runtime, attrs(runtime, "sections")[:"phx-change"], ["details"])
    assert %{framework: "Ash", expanded: ["details"]} = assigns(runtime)
    assert %{value: "Ash"} = attrs(runtime, "framework")

    press_button(runtime, "open-menu")
    assert %{menu: true, pinned: true} = assigns(runtime)

    choose(runtime, "menu", "pinned")
    assert %{menu: false, pinned: false} = assigns(runtime)

    press_button(runtime, "open-menu")
    choose(runtime, "menu", "archive")
    assert %{menu: false, pinned: false} = assigns(runtime)

    press_button(runtime, "open-menu")
    change(runtime, attrs(runtime, "menu")[:"phx-change"], false)
    assert %{menu: false} = assigns(runtime)
  end

  # As a menu sends the item that was chosen.
  defp choose(runtime, id, value) do
    event = attrs(runtime, id)[:"phx-select"]
    dispatch(runtime, %{type: :select, window_id: 1, event: event, value: value})
  end

  defp attrs(runtime, id), do: (runtime |> tree() |> find!(id: id)).attrs

  # Sends what the button itself is set to send.
  defp press_button(runtime, id) do
    click(runtime, attrs(runtime, id)[:"phx-click"])
  end

  defp start_check!(steps, results) do
    start_runtime!(Examples.HobCheck.App,
      args: [steps: steps, results: results, runtime: Examples.HobCheck.Runtime]
    )
  end
end
