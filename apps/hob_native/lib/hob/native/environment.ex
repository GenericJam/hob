defmodule Hob.Native.Environment do
  @moduledoc """
  What the native application is told by environment variables. It reads them once, when the
  first display or window starts it.

  `Hob.Display.Native.headless?/0` and `Hob.Display.Native.app_nap?/0` say what each means.
  """

  @spec headless?() :: boolean()
  def headless?, do: on?("HOB_HEADLESS", :headless)

  @spec app_nap?() :: boolean()
  def app_nap?, do: on?("HOB_APP_NAP", :app_nap)

  @doc "Puts what the configuration of `:hob` says where the native application looks."
  @spec put() :: :ok
  def put do
    if headless?(), do: System.put_env("HOB_HEADLESS", "1")
    if app_nap?(), do: System.put_env("HOB_APP_NAP", "1")
    :ok
  end

  defp on?(variable, option),
    do: System.get_env(variable) == "1" or Application.get_env(:hob, option, false) == true
end
