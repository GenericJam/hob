# The guides about controls. The window each one begins with is compiled as it stands and used. Of the
# shorter examples only parts stand there: `Hob.Maintainer.Snippet` compiles them too.
defmodule Hob.GuidesTest do
  use Hob.Test, async: true

  alias Hob.Maintainer.Readme
  alias Hob.Maintainer.Snippet
  alias Hob.Test.Window

  @guides Path.expand("../../../../hob/guides/ui", __DIR__)
  @names ~w(templates-and-elements forms-and-controls collections-and-data-views
            resources-and-display-actions text-and-editing)

  for name <- @names do
    path = Path.join(@guides, name <> ".md")
    [window | examples] = path |> File.read!() |> Readme.elixir_blocks()

    if not String.contains?(window, "use Hob.Window") or String.contains?(window, "phx-"),
      do: raise("#{path} doesn't begin with a Hob.Window")

    Readme.compile!([window], path)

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
    change(window, :name, "")
    click(window, :save)
    assert text(window) =~ "Enter a name"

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

  test "a snippet says what is wrong with it" do
    assert [undefined] = Snippet.problems("Hob.Runtime.no_such_function(runtime)")
    assert undefined =~ "no_such_function"
    assert [attribute] = Snippet.problems(~s|<div colour="red" />|)
    assert attribute =~ "colour"
    assert [_syntax] = Snippet.problems("Hob.Runtime.snapshot(")
    assert Snippet.problems(~s|<UI.button id={file.id} label="Open" phx-click="open" />|) == []
  end

  @spec open(String.t()) :: Window.t()
  defp open(name), do: open_window!(Module.concat([MyApp, name <> "Window"]))
end
