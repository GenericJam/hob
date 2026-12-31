defmodule Hob.Display.AppNapTest do
  use ExUnit.Case, async: false

  alias Hob.Display.Native

  setup do
    config = Application.fetch_env(:hob, :app_nap)
    variable = System.get_env("HOB_APP_NAP")
    Application.delete_env(:hob, :app_nap)
    System.delete_env("HOB_APP_NAP")

    on_exit(fn ->
      case config do
        {:ok, value} -> Application.put_env(:hob, :app_nap, value)
        :error -> Application.delete_env(:hob, :app_nap)
      end

      System.put_env(%{"HOB_APP_NAP" => variable})
    end)
  end

  test "macOS may slow the app down only when the config or the environment says so" do
    refute Native.app_nap?()

    Application.put_env(:hob, :app_nap, true)
    assert Native.app_nap?()

    Application.put_env(:hob, :app_nap, false)
    refute Native.app_nap?()

    System.put_env("HOB_APP_NAP", "1")
    assert Native.app_nap?()
  end
end
