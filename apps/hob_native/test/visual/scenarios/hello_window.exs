Hob.TestSupport.Examples.load!(:hello_window)

defmodule Hob.TestSupport.Visual.HelloWindow.Scenario do
  @behaviour Hob.Maintainer.Visual.Scenario

  @impl Hob.Maintainer.Visual.Scenario
  def id, do: :hello_window

  @impl Hob.Maintainer.Visual.Scenario
  def app, do: GettingStarted.HelloWindow.App

  @impl Hob.Maintainer.Visual.Scenario
  def args(_theme), do: %{}

  @impl Hob.Maintainer.Visual.Scenario
  def title, do: "Hello Hob"

  @impl Hob.Maintainer.Visual.Scenario
  def captures, do: [%{name: "hello-window"}]
end
