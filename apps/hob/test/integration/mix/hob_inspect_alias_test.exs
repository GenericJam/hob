defmodule Mix.Tasks.Hob.InspectAliasTest do
  # `mix hob.inspect` in an application project, with the alias the inspector guide
  # gives it: it runs the Hob the app was last built with instead of compiling a changed
  # dependency first, and builds Hob only in a project where it never was.
  use ExUnit.Case, async: true

  @moduletag :tmp_dir
  @moduletag timeout: 120_000

  # As the inspector guide ("From a terminal") writes it.
  @alias """
    def project do
      [
        app: :inspect_alias_app,
        version: "0.1.0",
        deps: [{:hob, path: "../hob"}],
        aliases: ["hob.inspect": &hob_inspect/1]
      ]
    end

    defp hob_inspect(args) do
      Mix.Task.run("deps.loadpaths", ["--no-deps-check"])
      if !Code.ensure_loaded?(Mix.Tasks.Hob.Inspect), do: Mix.Task.rerun("deps.loadpaths")
      Mix.Task.run("hob.inspect", args)
    end
  """

  # An app depending on a `hob` path dependency whose only source is `source`.
  defp app!(tmp, source) do
    hob = Path.join(tmp, "hob")
    File.mkdir_p!(Path.join(hob, "lib"))

    File.write!(Path.join(hob, "mix.exs"), """
    defmodule StaleHob.MixProject do
      use Mix.Project
      def project, do: [app: :hob, version: "0.0.0"]
    end
    """)

    File.write!(Path.join([hob, "lib", "source.ex"]), source)
    app = Path.join(tmp, "app")
    File.mkdir_p!(app)

    File.write!(Path.join(app, "mix.exs"), """
    defmodule InspectAliasApp.MixProject do
      use Mix.Project
    #{@alias}
    end
    """)

    app
  end

  defp inspect_list(app, tmp) do
    System.cmd(System.find_executable("mix"), ["hob.inspect", "list"],
      cd: app,
      env: [
        {"MIX_ENV", "dev"},
        {"XDG_CACHE_HOME", Path.join(tmp, "cache")},
        {"HOB_INSPECT_FILE", nil},
        {"MIX_BUILD_PATH", nil},
        {"MIX_BUILD_ROOT", nil},
        {"MIX_DEPS_PATH", nil}
      ]
    )
  end

  test "a Hob built before: compiles nothing, though its sources changed, and prints only JSON",
       %{tmp_dir: tmp} do
    # Hob's compiled modules in the app's _build; its sources since no longer compile.
    app = app!(tmp, ~s[raise "compiled the dependency"\n])
    built = Path.join(app, "_build/dev/lib/hob")
    File.mkdir_p!(built)
    File.cp_r!(Application.app_dir(:hob, "ebin"), Path.join(built, "ebin"))

    {stdout, status} = inspect_list(app, tmp)

    assert status == 0, stdout
    assert {:ok, endpoints} = JSON.decode(stdout)
    # macOS and Windows don't read XDG_CACHE_HOME: there the list has whatever apps are open.
    if match?({:unix, :linux}, :os.type()),
      do: assert(endpoints == []),
      else: assert(Enum.all?(endpoints, &is_map/1))

    refute File.exists?(Path.join(built, ".mix"))
  end

  test "a Hob never built in the project: builds it, then runs the task", %{tmp_dir: tmp} do
    task = """
    defmodule Mix.Tasks.Hob.Inspect do
      use Mix.Task
      def run(args), do: IO.puts("task ran: " <> Enum.join(args, " "))
    end
    """

    app = app!(tmp, task)
    {stdout, status} = inspect_list(app, tmp)

    assert status == 0, stdout
    assert stdout =~ "task ran: list"

    assert File.exists?(
             Path.join(app, "_build/dev/lib/hob/ebin/Elixir.Mix.Tasks.Hob.Inspect.beam")
           )
  end
end
