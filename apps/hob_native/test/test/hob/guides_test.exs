# The guides about controls. The window each one begins with is compiled as it stands and used. Of the
# shorter examples only parts stand there: `Hob.Maintainer.Snippet` compiles them too.
defmodule Hob.GuidesTest do
  use Hob.Test, async: true

  alias Hob.Maintainer.ControlCalls
  alias Hob.Maintainer.Readme
  alias Hob.Maintainer.Snippet
  alias Hob.Test.Window

  @guides Path.expand("../../../../hob/guides/ui", __DIR__)
  @names ~w(templates-and-elements forms-and-controls collections-and-data-views
            overlays-and-menus resources-and-display-actions text-and-editing)

  for name <- @names do
    path = Path.join(@guides, name <> ".md")
    [window | examples] = path |> File.read!() |> Readme.elixir_blocks()

    if not String.contains?(window, "use Hob.Window"),
      do: raise("#{path} doesn't begin with a Hob.Window")

    Readme.compile!([window], path)

    # A `Hob.View` has other names and other values. They stand in one part at the end, so that nobody
    # takes them for a window's.
    test "#{name}: what is for a Hob.View stands at the end" do
      windows = unquote(path) |> File.read!() |> Readme.about_windows()

      for word <- ["phx-", "handle_event", "Hob.View", "Hob.Runtime"],
          do: refute(windows =~ word, "#{word} stands above the part about Hob.View")
    end

    for {example, number} <- Enum.with_index(examples, 2) do
      test "#{name}, example #{number} compiles" do
        assert Snippet.problems(unquote(example)) == []
      end
    end
  end

  test "templates and elements: a list of files" do
    window = open("Files")
    assert text(window) =~ "3 files"
    assert find!(tree(window), id: "mix.exs").attrs.label == "mix.exs"

    click(window, {:open, "mix.exs"})
    assert text(window) =~ "mix.exs is open"
    assert find!(tree(window), id: "mix.exs").attrs.variant == "primary"

    change(window, :hidden, true)
    assert text(window) =~ "4 files"
  end

  test "forms and controls: a profile" do
    window = open("Profile")
    window |> change(:name, " ") |> click(:save)
    assert text(window) =~ "Enter a name"
    change(window, :name, "A")
    refute text(window) =~ "Enter a name"

    window |> change(:name, "Ada") |> change(:language, "elixir")
    dispatch(window, {:search, :frameworks, "ph"})
    change(window, :framework, "phoenix")
    dispatch(window, {:submit, :save, "Ada"})
    assert text(window) =~ "Saved"
    refute text(window) =~ "Enter a name"
    assert %{name: "Ada", language: "elixir", framework: "phoenix"} = assigns(window)
  end

  test "collections and data views: a conversation" do
    window = open("Chat")
    assert text(window) =~ "Hello"
    window |> change(:draft, "How are you?") |> dispatch({:submit, :send, "How are you?"})
    assert text(window) =~ "How are you?"
    assert %{draft: "", follow_request: 1, messages: [_first, _second]} = assigns(window)
    assert text(window) =~ "2 messages"
  end

  test "resources and display actions: a file" do
    window = open("Import")
    file_select(window, :picked, "notes.txt", "Milk")
    assert text(window) =~ "notes.txt: 4 bytes"
    file_cancel(window, :picked)
    assert text(window) =~ "notes.txt: 4 bytes"
    dispatch(window, {:file, :picked, {:error, "permission denied"}})
    assert text(window) =~ "permission denied"
  end

  test "text and editing: a message with a link" do
    window = open("Message")
    dispatch(window, {:link, :open, "message://details"})
    assert text(window) =~ "message://details"
  end

  test "overlays and menus: a picture is deleted once the dialog was answered" do
    window = open("Pictures")

    window
    |> change({:menu, "cat.jpg"}, true)
    |> dispatch({:select, {:picture, "cat.jpg"}, "delete"})

    assert %{asking: "cat.jpg", menu: nil} = assigns(window)
    assert text(window) =~ "cat.jpg can't be brought back"

    click(window, id: "no")
    assert %{asking: nil, pictures: ["beach.jpg", "cat.jpg"]} = assigns(window)

    window
    |> change({:menu, "cat.jpg"}, true)
    |> dispatch({:select, {:picture, "cat.jpg"}, "delete"})

    dispatch(window, {:confirm, :delete, %{}})
    assert %{asking: nil, pictures: ["beach.jpg"]} = assigns(window)
  end

  test "a snippet says what is wrong with it" do
    assert [undefined] = Snippet.problems("Hob.Runtime.no_such_function(runtime)")
    assert undefined =~ "no_such_function"
    assert [attribute] = Snippet.problems(~s|<div colour="red" />|)
    assert attribute =~ "colour"
    assert [_syntax] = Snippet.problems("Hob.Runtime.snapshot(")
    assert Snippet.problems(~s|<UI.button id={file.id} label="Open" on_click={:open} />|) == []
  end

  test "a snippet's controls are checked, as tags and as calls" do
    assert ["snippet.ex:" <> tag] =
             Snippet.problems(~s|<UI.button id="a" colour="red">A</UI.button>|)

    assert tag =~ "a <UI.button> has no colour"

    assert Snippet.problems(~s|<div>{Enum.map(@rows, &UI.table_row(%{key: &1}))}</div>|) ==
             ["a UI.table_row/1 has no key. It has class, disabled, id, style"]

    assert ControlCalls.problems("UI.code_line(%{id: 1})") == ["a UI.code_line/1 needs text"]
  end

  @spec open(String.t()) :: Window.t()
  defp open(name), do: open_window!(Module.concat([MyApp, name <> "Window"]))
end
