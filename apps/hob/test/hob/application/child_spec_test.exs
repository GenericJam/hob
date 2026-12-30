defmodule Hob.Application.ChildSpecTest do
  use ExUnit.Case, async: true

  defmodule Application do
    use Hob.Application

    @impl Hob.Application
    def mount(_args), do: {:ok, []}

    def child_spec(opts) do
      super(opts)
      |> Map.put(:restart, :transient)
    end
  end

  test "application modules can refine the generated child specification" do
    assert %{restart: :transient, start: {Hob.Runtime, :start_link, [opts]}} =
             Application.child_spec(name: __MODULE__.Runtime)

    assert opts[:app] == Application
  end
end
