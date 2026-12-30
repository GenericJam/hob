defmodule Hob.Application.ModulesTest do
  # Loads an application spec, which is the whole VM's.
  use ExUnit.Case, async: false

  defmodule Desktop do
    use Hob.Application
    def mount(_session), do: {:ok, []}
  end

  setup do
    on_exit(fn -> Application.unload(:hob_modules_fixture) end)
  end

  test "finds the modules of an OTP application that use Hob.Application" do
    spec = [description: ~c"fixture", vsn: ~c"0.1.0", modules: [Desktop, __MODULE__, String]]
    :ok = :application.load({:application, :hob_modules_fixture, spec})

    assert Hob.Application.modules(:hob_modules_fixture) == {:ok, [Desktop]}
  end

  test "an application that can't be loaded isn't compiled" do
    assert Hob.Application.modules(:hob_no_such_application) == :not_compiled
  end
end
