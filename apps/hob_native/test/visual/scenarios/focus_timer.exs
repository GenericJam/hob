Hob.TestSupport.Examples.load!(:focus_timer)

defmodule Hob.TestSupport.Visual.FocusTimer.Scenario do
  @behaviour Hob.Maintainer.Visual.Scenario

  @impl Hob.Maintainer.Visual.Scenario
  def id, do: :focus_timer

  @impl Hob.Maintainer.Visual.Scenario
  def app, do: GettingStarted.FocusTimer.App

  @impl Hob.Maintainer.Visual.Scenario
  def args(_theme), do: %{seconds: 2}

  @impl Hob.Maintainer.Visual.Scenario
  def title, do: "Focus Timer"

  @impl Hob.Maintainer.Visual.Scenario
  def captures do
    [
      %{name: "ready"},
      %{
        name: "running",
        actions: [
          {:dispatch, %{type: :click, window_id: 1, event: "start"}},
          {:send_view, 1, :tick}
        ]
      },
      %{
        name: "paused",
        actions: [{:dispatch, %{type: :click, window_id: 1, event: "pause"}}]
      },
      %{
        name: "complete",
        actions: [
          {:dispatch, %{type: :click, window_id: 1, event: "start"}},
          {:send_view, 1, :tick}
        ]
      }
    ]
  end
end
