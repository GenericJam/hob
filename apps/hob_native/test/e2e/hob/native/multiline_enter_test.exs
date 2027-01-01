defmodule Hob.Native.MultilineEnterE2ETest do
  use ExUnit.Case, async: false

  alias Hob.TestSupport.Desktop.HeadlessProcess

  import HeadlessProcess, only: [request!: 2, request!: 3]

  @moduletag :e2e
  @moduletag timeout: 240_000

  # Enter in a multi-line input whose submit handler lets go of the field
  # (`Hob.Runtime.blur/2`, as CaraScan's name field does) reports the same events with
  # the window shown as headless: the submit, then the field's blur. Shown under Xvfb
  # without a window manager the window used to be inactive, and GPUI reports focus
  # changes only in the active window, so the blur was missing there.
  @tag skip: not match?({:unix, :linux}, :os.type()) && "Xvfb without a window manager"
  @tag :tmp_dir
  test "Enter in a multi-line input reports the same events headless and shown", %{tmp_dir: tmp} do
    assert events(Path.join(tmp, "headless"), headless: true) == [
             {"submit", "memo_saved"},
             {"blur", "memo_left"}
           ]

    assert events(Path.join(tmp, "shown"), headless: false) == [
             {"submit", "memo_saved"},
             {"blur", "memo_left"}
           ]
  end

  defp events(tmp, headless: headless?) do
    id = System.unique_integer([:positive])

    env = if headless?, do: [], else: [{"HOB_HEADLESS", nil}]
    wire = HeadlessProcess.start!("Hob Multiline Enter E2E #{id}", tmp, env: env)
    memo = %{"role" => "textbox", "name" => "Memo"}

    request!(wire, "settle")
    request!(wire, "type", %{"text" => "Hi", "into" => memo})
    %{"events" => events} = request!(wire, "press", %{"key" => "enter"})

    for %{"type" => type, "event" => event} <- events,
        type in ["submit", "blur", "focus"],
        do: {type, event}
  end
end
