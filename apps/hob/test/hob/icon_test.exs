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

  # A template in a module of its own.
  defp compile!(template, own \\ "") do
    name = "Hob.IconTest.Made#{System.unique_integer([:positive])}"

    code = """
    defmodule #{name} do
      import Hob.Icon
      import Hob.Template, only: [sigil_HOB: 2]

      #{own}
      def render(assigns), do: ~HOB[#{template}]
    end
    """

    [{module, _beam}] = Code.compile_string(code, "made.ex")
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
    assert refused(~s(<.icon name="qqqqqqqq" />)) =~ "the names are at https://lucide.dev/icons"
    assert refused(~s(<.icon name="warning" />)) =~ ~s(did you mean "triangle-alert"?)

    for set <- ~w(lucide- mdi:),
        do: assert(refused(~s(<.icon name="#{set}home" />)) =~ ~s(did you mean "home"?))
  end

  test "of a logo it says that there is none, and what to do" do
    for name <- ~w(github mdi:github),
        do:
          assert(
            refused(~s(<.icon name="#{name}" />)) =~ ~s(<.icon file="priv/icons/github.svg" />)
          )
  end

  test "what stands there and is no name is a compile error too" do
    for name <- ["name", "name={nil}", "name={:trash}", "name={1}"],
        do: assert(refused("<.icon #{name} />") =~ "the name of an icon is a text")
  end

  test "an app with an icon/1 of its own hears which one is called" do
    own = "def icon(assigns), do: ~HOB[<div class={assigns.class} />]"
    error = assert_raise(CompileError, fn -> compile!(~s(<.icon name="logo-mark" />), own) end)
    assert error.description =~ "both this module and its import of Hob.Icon have icon/1"
    assert error.description =~ "import Hob.Icon, except: [icon: 1]"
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

    setup %{tmp_dir: dir}, do: %{logo: Path.relative_to_cwd(Path.join(dir, "logo.svg"))}

    test "is a part of the module, which is compiled again when it changes", %{logo: logo} do
      File.write!(logo, ~s(<svg viewBox="0 0 9 9"><path d="M0 0h9v9z"/></svg>))
      module = compile!(~s(<.icon file="#{logo}" />))
      File.rm!(logo)

      assert find!(module.render(%{}), icon: logo).attrs[:drawing] =~ "M0 0h9v9z"
      assert [[path]] = for({:external_resource, path} <- module.__info__(:attributes), do: path)
      assert path == Path.expand(logo)
    end

    test "that isn't there, or can't be drawn, is a compile error", %{logo: logo} do
      template = ~s(<.icon file="#{logo}" />)
      assert refused(template) == "#{logo}: no such file or directory (from #{File.cwd!()})"

      File.write!(logo, ~s(<svg viewBox="0 0 9 9">\n<text/></svg>))
      assert refused(template) == "#{logo}:2: <text>: an icon has no text; turn it into paths"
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
