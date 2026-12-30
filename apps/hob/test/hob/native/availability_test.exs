defmodule Hob.Native.AvailabilityTest do
  use ExUnit.Case, async: true

  test "native-backed operations fail cleanly when the backend is absent" do
    previous = Application.get_env(:hob, :native_backend)
    Application.put_env(:hob, :native_backend, __MODULE__.MissingBackend)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:hob, :native_backend, previous),
        else: Application.delete_env(:hob, :native_backend)
    end)

    refute Hob.Native.available?()
    assert {:error, :native_backend_unavailable} = Hob.Text.Buffer.new("text")
  end

  test "the configured disabled backend returns a structured unavailable error" do
    unless Hob.Native.available?() do
      assert {:error, :native_backend_unavailable} = Hob.Text.Buffer.new("text")
    end
  end
end
