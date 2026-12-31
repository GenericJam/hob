defmodule Hob.Windows.InspectorE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog

  alias Hob.Native.GPUI
  alias Hob.Windows

  test "the inspector is said to see none of these windows" do
    :ok = stop_supervised(Windows)
    before = Application.get_env(:hob, :inspect, false)
    on_exit(fn -> Application.put_env(:hob, :inspect, before) end)
    Application.put_env(:hob, :inspect, true)

    assert capture_log(fn -> start_supervised!({Windows, native: GPUI}) end) =~
             "the inspector can't see the windows of Hob.Windows yet"
  end
end
