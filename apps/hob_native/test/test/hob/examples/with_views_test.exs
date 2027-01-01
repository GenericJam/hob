for example <- ~w(hello_window focus_timer controlled_form)a do
  Hob.TestSupport.Examples.load!(example)
end

defmodule Hob.Examples.WithViewsTest do
  use Hob.Test, async: true

  test "window renders one declarative view" do
    runtime = start_runtime!(WithViews.HelloWindow.App)

    assert %{title: "Hello Hob", size: [420, 240]} = window_snapshot(runtime)
    assert %{type: :text, children: ["Hello, Hob"]} = runtime |> tree() |> find!(type: :text)
  end

  test "supervised updates receives worker messages" do
    runtime = start_runtime!(WithViews.FocusTimer.App, args: %{seconds: 2})

    ticker =
      start_supervised!(
        {WithViews.FocusTimer.Ticker, runtime: runtime, interval: :timer.hours(1)}
      )

    click(runtime, "start")
    send(ticker, :tick)
    _ticker_state = :sys.get_state(ticker)
    assert %{remaining: 1, status: :running} = assigns(runtime)

    send_view(runtime, :tick)
    assert %{remaining: 0, status: :complete} = assigns(runtime)
  end

  test "controlled form owns values and validation" do
    runtime = start_runtime!(WithViews.ControlledForm.App)

    change(runtime, "name_changed", "")
    click(runtime, "save")
    assert %{error: "Enter a display name.", status: "Not saved"} = assigns(runtime)

    change(runtime, "name_changed", "Grace Hopper")
    change(runtime, "notifications_changed", false)
    click(runtime, "save")

    assert %{name: "Grace Hopper", notifications: false, error: nil, status: "Saved"} =
             assigns(runtime)
  end
end
