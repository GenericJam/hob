defmodule Hob.Template.LocalComponentsTest do
  use ExUnit.Case, async: true

  alias Hob.Element

  defmodule Kit do
    import Hob.Template, only: [sigil_HOB: 2]

    def badge(assigns), do: ~HOB(<text phx-click="kit_badge">{@children}</text>)
  end

  @import "import Hob.Template.LocalComponentsTest.Kit"

  test "<.name> calls an imported function, and its events are listed" do
    module = compile("#{@import}\ndef render(_assigns), do: ~HOB(<.badge>New</.badge>)")

    assert %Element{type: :text, children: ["New"]} = module.render(%{})
    assert ["kit_badge"] = for(binding <- Hob.Template.bindings(module), do: binding.event)
  end

  test "<.name> calls the module's own function, private or below the template" do
    module =
      compile("""
      def render(_assigns), do: ~HOB(<div><.card title="A" /><.shared title="B" /></div>)
      defp card(assigns), do: ~HOB(<text phx-click="card">{@title}</text>)
      def shared(assigns), do: ~HOB(<text>{@title}</text>)
      """)

    assert %Element{children: [%{children: ["A"]}, %{children: ["B"]}]} = module.render(%{})
    assert ["card"] = for(binding <- Hob.Template.bindings(module), do: binding.event)
  end

  test "a component nobody has is a compile error at its line, with where to get it" do
    template = fn tag ->
      """
      def render(_assigns) do
        ~HOB\"\"\"
        <div>
          <#{tag} />
        </div>
        \"\"\"
      end

      def shared(assigns), do: ~HOB(<text>{@title}</text>)
      """
    end

    aliased = "alias Hob.Template.LocalComponentsTest.Kit, warn: false\n"

    for {source, message} <- [
          {"\n" <> template.(".nowhere"),
           ~r/no component <.nowhere>.*Write def nowhere\(assigns\), or import/},
          {"\n" <> template.(".shard"), ~r/Did you mean <.shared>\?/},
          {@import <> "\n" <> template.(".bagde"), ~r/Did you mean <.badge>\?/},
          {aliased <> template.(".badge"), ~r/LocalComponentsTest.Kit has one: write import/}
        ] do
      error = assert_raise CompileError, message, fn -> compile(source) end
      assert %{file: "local_probe.ex", line: 7} = error
    end
  end

  test "a function that is both imported and the module's own is refused, not guessed" do
    {result, diagnostics} =
      Code.with_diagnostics(fn ->
        try do
          compile("""
          #{@import}
          def badge(_assigns), do: ~HOB(<text>mine</text>)
          def render(_assigns), do: ~HOB(<.badge />)
          """)
        rescue
          error in CompileError -> error
        end
      end)

    assert %CompileError{} = result
    assert Enum.any?(diagnostics, &(&1.message =~ "badge/1 conflicts with local function"))
  end

  defp compile(body) do
    source = """
    defmodule Hob.Template.LocalComponentsTest.Probe#{System.unique_integer([:positive])} do
      import Hob.Template, only: [sigil_HOB: 2]
    #{body}
    end
    """

    [{module, _binary}] = Code.compile_string(source, "local_probe.ex")
    module
  end
end
