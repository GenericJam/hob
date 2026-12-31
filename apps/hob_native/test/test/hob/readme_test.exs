# The texts a new user copies, compiled and run as they stand. Only the screen is replaced.
# `mix hob.test.precompiled` makes a project of the README's, and `Hob.Windows.ReadmeE2ETest` clicks it on
# a real screen.
defmodule Hob.ReadmeTest do
  use Hob.Test, async: true

  alias Hob.Maintainer.Readme

  @root Path.expand("../../../../..", __DIR__)
  @guide "apps/hob/guides/getting-started/first-application.md"

  # The guide's own test becomes one of this suite, as it would in the reader's project.
  [window, application] = Readme.elixir_blocks(File.read!(Path.join(@root, @guide)), "A window")
  [test, _config] = Readme.elixir_blocks(File.read!(Path.join(@root, @guide)), "Test it")
  Readme.compile!([window, application, test], @guide)

  test "the README's first window counts its buttons' clicks" do
    [_deps, window, application] = blocks("apps/hob/README.md", "Your first window")
    assert application =~ "native: Hob.Native.GPUI,"
    application = String.replace(application, "Hob.Native.GPUI", "Hob.Test.Native")
    Readme.compile!([window, application], "apps/hob/README.md")

    window = start_app!("Counter")
    assert text(window) =~ "Count: 0"
    window |> click(:more) |> click(:more)
    assert text(window) =~ "Count: 2"
    for _click <- 1..3, do: click(window, :less)
    assert text(window) =~ "Count: -1"
  end

  test "the first guide's application opens its window, with the configuration it gives for tests" do
    [_test, config] = blocks(@guide, "Test it")
    config = Config.Reader.eval!("config.exs", "import Config\n" <> config, env: :test)
    assert config == [todo: [native: Hob.Test.Native]]
    Application.put_all_env(config)
    on_exit(fn -> Application.delete_env(:todo, :native) end)

    assert text(start_app!("Todo")) =~ "Nothing to do"
  end

  test "the window that shows where hob is going saves its note" do
    [window] = blocks("README.md", "A window")
    notes = "defmodule Notes do\n  def save!(note), do: note\nend"
    Readme.compile!([notes, window], "README.md")

    window = open_window!(Notes.EditorWindow, %{note: %{title: "Shopping", body: ""}})
    assert find!(tree(window), id: "save").attrs.disabled
    window |> change(:body, "Milk") |> click(:save)
    assert %{changed?: false, note: %{body: "Milk"}} = assigns(window)
    assert find!(tree(window), id: "save").attrs.disabled
  end

  defp blocks(file, heading),
    do: Readme.elixir_blocks(File.read!(Path.join(@root, file)), heading)

  # The application as it is written, `Application.start/2` included.
  defp start_app!(name) do
    start = {Module.concat(name, "Application"), :start, [:normal, []]}
    start_supervised!(%{id: name, start: start, type: :supervisor})
    window!(Module.concat(name, "Windows"), :main)
  end
end
