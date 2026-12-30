defmodule Hob.WindowSpecTest do
  use ExUnit.Case, async: true

  defmodule View do
    use Hob.View

    @impl Hob.View
    def render(_assigns), do: %Hob.Element{type: :div}
  end

  test "builds and validates a dynamic window from keyword options" do
    assert %Hob.WindowSpec{
             key: "details",
             title: "Details",
             size: {420, 240},
             root: {View, %{label: "Detail"}}
           } =
             Hob.WindowSpec.new("Details",
               key: "details",
               size: {420, 240},
               root: {View, label: "Detail"}
             )
  end

  test "accepts a root module with empty assigns" do
    assert %Hob.WindowSpec{root: {View, %{}}} = Hob.WindowSpec.new("Details", root: View)
  end

  test "rejects invalid options through the ordinary validation contract" do
    assert_raise ArgumentError, ~r/window size/, fn ->
      Hob.WindowSpec.new("Details", size: {0, 240}, root: View)
    end
  end
end
