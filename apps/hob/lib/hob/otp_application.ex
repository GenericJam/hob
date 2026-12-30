defmodule Hob.OTPApplication do
  @moduledoc false

  # What hob itself starts, before any app that depends on it. `Hob.Application` is what an app's
  # author writes, so this has another name.

  use Application

  @impl Application
  def start(_type, _args),
    do: Supervisor.start_link([Hob.Settings], strategy: :one_for_one, name: Hob.Supervisor)
end
