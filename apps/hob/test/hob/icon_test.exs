defmodule Hob.IconTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Tree, only: [find!: 2]

  alias Hob.Icon
  alias Hob.Icon.Heroicons

  defmodule Page do
    @moduledoc false
    import Hob.Icon
    import Hob.Template, only: [sigil_HOB: 2]

    def literal(assigns), do: ~HOB[<div><.icon name="trash" class="size-6" /></div>]
    def braces(assigns), do: ~HOB(<.icon name={"home"} label="Start" id="start" />)
    def given(assigns), do: ~HOB[<.icon name={@name} label={@label} />]
  end

  # A template in a module of its own, compiled in `dir`.
  defp compile!(template, dir \\ File.cwd!()) do
    name = "Hob.IconTest.Made#{System.unique_integer([:positive])}"

    code = """
    defmodule #{name} do
      import Hob.Icon
      import Hob.Template, only: [sigil_HOB: 2]

      def render(assigns), do: ~HOB[#{template}]
    end
    """

    [{module, _beam}] = File.cd!(dir, fn -> Code.compile_string(code, "made.ex") end)
    module
  end

  defp refused(template), do: assert_raise(CompileError, fn -> compile!(template) end).description

  test "a name in a template is an icon in the tree" do
    assert %{attrs: attrs} = find!(Page.literal(%{}), icon: "trash")
    assert attrs[:drawing] =~ "path\td=M3 6h18"

    assert %{attrs: %{icon: "trash", style: style}} =
             payload = encoded(find!(Page.literal(%{}), icon: "trash"))

    assert style[:width] == style[:height]
    refute Map.has_key?(payload.attrs, :label)
    refute Map.has_key?(find!(Hob.Window.Written.tree(payload), icon: "trash").attrs, :drawing)
  end

  defp encoded(element), do: Hob.Window.Tree.encode(element)

  test "an older name of Lucide's draws what it means now" do
    assert find!(Page.braces(%{}), icon: "home").attrs[:drawing] == Icon.get!("house").drawing
    assert Icon.get!("trash-2").drawing == Icon.get!("trash").drawing
  end

  test "a name known only as it is drawn is looked up then" do
    assert %{attrs: %{icon: "pencil", label: "Edit"}} =
             encoded(Page.given(%{name: "pencil", label: "Edit"}))

    assert Page.given(%{name: Icon.get!("x"), label: nil}).attrs[:icon] == "x"

    assert_raise ArgumentError, ~r/no icon "pensil"; did you mean "pencil"\?/, fn ->
      Page.given(%{name: "pensil", label: nil})
    end

    assert_raise ArgumentError, ~r/the name of an icon is a text; it is/, fn ->
      Page.given(%{name: :pencil, label: nil})
    end

    assert_raise ArgumentError, ~r/the label of an icon is a text/, fn ->
      Page.given(%{name: "pencil", label: 1})
    end
  end

  test "a wrong name is a compile error with the nearest one" do
    assert refused(~s(<.icon name="trahs" />)) ==
             ~s(there is no icon "trahs"; did you mean "trash"?)

    assert refused(~s(<.icon name={"Trash2"} />)) =~ ~s(did you mean "trash-2"?)
    assert refused(~s(<.icon name="garbage" />)) =~ ~s(did you mean "trash" or)
    assert refused(~s(<.icon name="qqqqqqqq" />)) =~ "https://lucide.dev/icons has them all"
  end

  test "a name of Heroicons says what it is here" do
    assert refused(~s(<.icon name="hero-x-mark-solid" />)) ==
             ~s("hero-x-mark-solid" is a name of Heroicons, and hob has the icons of Lucide; did you mean "x"?)

    assert refused(~s(<.icon name="hero-trash" />)) =~ ~s(did you mean "trash"?)
    for {_heroicon, name} <- Heroicons.known(), do: assert({:ok, _icon} = Icon.fetch(name))
  end

  test "an icon needs a name or a file, and takes nothing else" do
    assert refused(~s(<.icon class="size-4" />)) =~ "name or file"
    assert refused(~s(<.icon name="x" file="a.svg" />)) =~ "has both name and file; give it one"
    assert refused(~s(<.icon name="x" size="4" />)) =~ "size"
    assert refused(~s(<.icon name="x">Delete</.icon>)) =~ "shows nothing"
  end

  describe "a file" do
    @describetag :tmp_dir

    test "is a part of the module, which is compiled again when it changes", %{tmp_dir: dir} do
      File.write!(
        Path.join(dir, "logo.svg"),
        ~s(<svg viewBox="0 0 9 9"><path d="M0 0h9v9z"/></svg>)
      )

      module = compile!(~s(<.icon file="logo.svg" />), dir)
      File.rm!(Path.join(dir, "logo.svg"))

      assert find!(module.render(%{}), icon: "logo.svg").attrs[:drawing] =~ "M0 0h9v9z"
      assert [[path]] = for({:external_resource, path} <- module.__info__(:attributes), do: path)
      assert Path.basename(path) == "logo.svg" and Path.type(path) == :absolute
    end

    test "that isn't there, or can't be drawn, is a compile error", %{tmp_dir: dir} do
      error = assert_raise(CompileError, fn -> compile!(~s(<.icon file="none.svg" />), dir) end)
      assert error.description =~ "none.svg: no such file or directory (from #{dir})"

      File.write!(Path.join(dir, "logo.svg"), ~s(<svg viewBox="0 0 9 9">\n<text/></svg>))
      error = assert_raise(CompileError, fn -> compile!(~s(<.icon file="logo.svg" />), dir) end)
      assert error.description == "logo.svg:2: <text>: an icon has no text; turn it into paths"
    end

    test "has to stand in the template" do
      assert refused("<.icon file={assigns.file} />") =~
               "file takes a path that stands in the template"

      assert_raise ArgumentError, ~r/stands in a ~HOB template/, fn ->
        Icon.icon(%{file: "a.svg"})
      end
    end
  end

  test "every icon of the set is a drawing, and every older name is one of them" do
    assert length(Icon.names()) > 1_800

    for name <- Icon.names() do
      assert ["0 0 24 24" | [_ | _]] = Icon.get!(name).drawing |> String.split("\n")
    end
  end

  property "any name has an icon or a message" do
    check all name <-
                one_of([
                  string(:printable),
                  string(:alphanumeric),
                  map(string(:printable), &("hero-" <> &1))
                ]) do
      case Icon.fetch(name) do
        {:ok, %Icon{name: ^name}} -> :ok
        {:error, message} -> assert String.valid?(message)
      end
    end
  end
end
