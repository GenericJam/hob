Hob.TestSupport.Examples.load!(:controlled_form)

defmodule Hob.TestSupport.Visual.ControlledForm.Scenario do
  @behaviour Hob.Maintainer.Visual.Scenario

  @impl Hob.Maintainer.Visual.Scenario
  def id, do: :controlled_form

  @impl Hob.Maintainer.Visual.Scenario
  def app, do: GettingStarted.ControlledForm.App

  @impl Hob.Maintainer.Visual.Scenario
  def args(_theme), do: %{}

  @impl Hob.Maintainer.Visual.Scenario
  def title, do: "Controlled Form"

  @impl Hob.Maintainer.Visual.Scenario
  def captures do
    [
      %{name: "saved"},
      %{
        name: "validation-error",
        actions: [
          {:dispatch, %{type: :change, window_id: 1, event: "name_changed", value: ""}},
          {:dispatch, %{type: :click, window_id: 1, event: "save"}}
        ]
      }
    ]
  end
end
