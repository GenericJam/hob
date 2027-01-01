defmodule Hob.OTPApplication do
  @moduledoc false

  # What hob itself starts, before any app that depends on it. `Hob.Application` is what an app's
  # author writes, so this has another name.

  use Application

  # Hob.Settings would crash at each call with such a repo, and in the end take hob with it.
  @impl Application
  def start(_type, _args) do
    repo = Application.get_env(:hob, :repo)

    if is_atom(repo),
      do:
        Supervisor.start_link(
          [Hob.Settings, Hob.Windows.Running | Hob.Window.Finishing.children()],
          strategy: :one_for_one,
          name: Hob.Supervisor
        ),
      else: {:error, "config :hob, :repo must be a module, got #{inspect(repo)}"}
  end
end
