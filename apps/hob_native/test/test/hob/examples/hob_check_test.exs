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

  # Sends what the button itself is set to send.
  defp press_button(runtime, id) do
    %{attrs: attrs} = runtime |> tree() |> find!(id: id)
    click(runtime, attrs[:"phx-click"])
  end

  defp start_check!(steps, results) do
    start_runtime!(Examples.HobCheck.App,
      args: [steps: steps, results: results, runtime: Examples.HobCheck.Runtime]
    )
  end
end
