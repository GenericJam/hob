defmodule Hob.MixProject do
  use Mix.Project

  @version "0.1.0-rc.2"
  @source_url "https://github.com/GenericJam/hob"
  @umbrella_root __DIR__ |> Path.dirname() |> Path.dirname()
  # False when the package is fetched as a dependency (parent directory is not `apps`).
  @in_umbrella Path.basename(Path.dirname(__DIR__)) == "apps" and
                 File.exists?(Path.join(@umbrella_root, "mix.exs"))

  def project do
    [
      app: :hob,
      version: @version,
      build_path: project_path("_build", "_build"),
      config_path: project_path("config/config.exs", "config/config.exs"),
      deps_path: project_path("deps", "deps"),
      lockfile: project_path("mix.lock", "mix.lock"),
      elixir: "~> 1.20",
      elixirc_options: [check_cwd: false],
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      package: package(),
      description:
        "Renderer-independent application, session, snapshot, and declarative UI contracts for Hob.",
      source_url: @source_url,
      homepage_url: @source_url,
      docs: docs()
    ]
  end

  def application do
    [mod: {Hob.OTPApplication, []}, extra_applications: [:logger, :ssl, xmerl: :optional]]
  end

  defp project_path(umbrella_path, package_path) do
    if @in_umbrella, do: Path.join(@umbrella_root, umbrella_path), else: package_path
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  defp package do
    [
      name: "hob",
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files:
        ~w(lib priv native guides examples mix.exs README.md CHANGELOG.md LICENSE usage-rules.md) ++
          ~w(THIRD_PARTY_NOTICES.md),
      exclude_patterns: [~r{^native/target(?:/|$)}]
    ]
  end

  defp deps do
    [
      {:file_system, "~> 1.0", optional: true},
      {:req, "~> 0.5", optional: true},
      # Hob.Storage and Hob.Settings, for an app that keeps data.
      {:ecto_sqlite3, "~> 0.27", optional: true},
      {:phoenix_live_view, "~> 1.2.8"},
      # 0.1.15 to 0.1.17 hold plug at 1.20, which has CVE-2026-155471.
      {:safe_rpc, "~> 0.1.14 and < 0.1.15"},
      {:stream_data, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40.3", only: :dev, runtime: false}
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      # The packages are folders of one repository.
      source_url_pattern: "#{@source_url}/blob/v#{@version}/apps/hob/%{path}#L%{line}",
      filter_modules: &documented_module?/2,
      extras: [
        "README.md",
        "CHANGELOG.md",
        "guides/documentation.md",
        "guides/getting-started/first-application.md",
        "guides/concepts/sessions-snapshots-and-displays.md",
        "guides/concepts/processes.md",
        "guides/concepts/storage.md",
        "guides/concepts/plugins.md",
        "guides/ui/components.md",
        "guides/ui/templates-and-elements.md",
        "guides/ui/events.md",
        "guides/ui/forms-and-controls.md",
        "guides/ui/all-controls.md",
        "guides/ui/collections-and-data-views.md",
        "guides/ui/text-and-editing.md",
        "guides/ui/editable-text.md",
        "guides/ui/layout-styling-and-presentation.md",
        "guides/ui/presentation-primitives.md",
        "guides/ui/icons.md",
        "guides/ui/resources-and-display-actions.md",
        "guides/ui/windows-and-lifecycle.md",
        "guides/ui/commands-and-shortcuts.md",
        "guides/ui/overlays-and-menus.md",
        "guides/ui/menus.md",
        "guides/ui/history.md",
        "guides/ui/surfaces.md",
        "guides/remote/remote-displays.md",
        "guides/testing/overview.md",
        "guides/testing/application-tests.md",
        "guides/testing/native-tests.md",
        "guides/testing/desktop-e2e.md",
        "guides/testing/inspector.md",
        "guides/testing/stubs.md",
        "guides/testing/coverage-ownership.md",
        "guides/deployment/native-builds.md",
        "guides/internals/platform-support.md",
        "guides/internals/editable-text-internals.md",
        "guides/internals/accessibility.md",
        "guides/internals/text-projections.md",
        "guides/internals/transfers.md",
        "guides/internals/presentation-contracts.md",
        "guides/internals/decisions/declarative-motion.md",
        "guides/internals/decisions/window-chrome.md"
      ],
      groups_for_extras: [
        Introduction: ["README.md", "guides/documentation.md"],
        "Getting Started": ~r/guides\/getting-started\//,
        Concepts: ~r/guides\/concepts\//,
        UI: ~r/guides\/ui\//,
        Remote: ~r/guides\/remote\//,
        Testing: ~r/guides\/testing\//,
        Deployment: ~r/guides\/deployment\//,
        Internals: ~r/guides\/internals\//
      ],
      groups_for_modules: [
        Core: [
          Hob,
          Hob.Builder,
          Hob.Application,
          Hob.Application.Identity,
          Hob.Application.Icon,
          Mix.Tasks.Hob.Icon,
          Mix.Tasks.Hob.Doctor,
          Hob.Command,
          Hob.Snapshot,
          Hob.Snapshot.Window,
          Hob.Runtime,
          Hob.Runtime.Error,
          Hob.Runtime.Update,
          Hob.Tree,
          Hob.Debug,
          Hob.Dev.Reload,
          Hob.View
        ],
        "Window core": [
          Hob.Menu,
          Hob.Window,
          Hob.Event.Tag,
          Hob.Element.Name,
          Hob.Element.Places,
          Hob.Icon,
          Hob.Element.RefusedError,
          Hob.Template.MissingAssignError,
          Hob.Window.CrashReport.RedactedError,
          Hob.Window.External,
          Hob.Window.Options,
          Hob.Window.Shortcuts,
          Hob.Windows,
          Hob.Socket,
          Hob.Native,
          Hob.History,
          Hob.History.Assigns,
          Hob.History.Shortcuts
        ],
        Plugins: [
          Hob.Plugin,
          Hob.Plugin.Manifest,
          Hob.Plugin.Packaging,
          Hob.Plugin.SelfTest,
          Hob.Template.Control
        ],
        Surfaces: [
          Hob.Surface,
          Hob.Surface.Program
        ],
        Storage: [
          Hob.Storage,
          Hob.Storage.Problem,
          Hob.Settings,
          Hob.WindowPlacement,
          Hob.Paths
        ],
        "Advanced infrastructure": [Hob.Session],
        Text: [
          Hob.Text.Buffer,
          Hob.Text.Position,
          Hob.Text.Range,
          Hob.Text.Edit,
          Hob.Text.Selection,
          Hob.Text.Transaction,
          Hob.Text.Transaction.Result,
          Hob.Text.Snapshot,
          Hob.Text.Viewport,
          Hob.Text.CaretGeometry,
          Hob.Text.RangeGeometry,
          Hob.Text.Rectangle,
          Hob.Text.Decoration,
          Hob.Text.InlineProjection,
          Hob.Text.BlockProjection
        ],
        Displays: [Hob.Display],
        Elements: [
          Hob.Element,
          Hob.Event,
          Hob.Picture,
          Hob.Raster,
          Hob.ResourceRef,
          Hob.Stream,
          Hob.Schema.Extension,
          Hob.Schema.Extension.Support,
          Hob.StateStyle,
          Hob.Tailwind,
          Hob.Theme,
          Hob.Template,
          Hob.WindowSpec
        ],
        Remote: [
          Hob.Remote.Server,
          Hob.Remote.Client
        ],
        Testing: [
          Hob.Test,
          Hob.Test.UI,
          Hob.Test.Window,
          Hob.Test.Native,
          Hob.Test.Display,
          Hob.Stub,
          Hob.Stub.ReentryError,
          Hob.Stub.CancelledError,
          Hob.Stub.Req
        ],
        Inspection: [
          Hob.Inspector,
          Hob.Inspector.Locator,
          Hob.Inspector.Server,
          Hob.Inspector.Client,
          Hob.Inspector.NativeUI,
          Hob.Inspector.Diagnostics,
          Hob.Inspector.Log,
          Hob.Inspector.Trace,
          Hob.Inspector.Flow,
          Hob.Inspector.Flow.Codegen,
          Hob.Inspector.Screenshot,
          Hob.Inspector.PNG,
          Hob.Inspector.Perf,
          Hob.Inspector.Coverage,
          Hob.Inspector.OSA11y,
          Hob.Inspector.OSA11y.Tree,
          Hob.Inspector.OSA11y.UIA,
          Hob.Inspector.OSA11y.AX,
          Hob.Inspector.OSA11y.ATSPI,
          Mix.Tasks.Hob.Inspect
        ]
      ]
    ]
  end

  defp documented_module?(module, _metadata) do
    module in documented_modules()
  end

  defp documented_modules do
    [
      Hob,
      Hob.Builder,
      Hob.Accessibility,
      Hob.Native,
      Hob.Application,
      Hob.Application.Identity,
      Hob.Application.Icon,
      Mix.Tasks.Hob.Icon,
      Mix.Tasks.Hob.Doctor,
      Hob.Schema,
      Hob.Schema.Registry,
      Hob.Schema.Component,
      Hob.Schema.Extension,
      Hob.Schema.Extension.Support,
      Hob.Command,
      Hob.Session,
      Hob.Snapshot,
      Hob.Snapshot.Window,
      Hob.Runtime,
      Hob.Runtime.Error,
      Hob.Runtime.Update,
      Hob.Tree,
      Hob.Debug,
      Hob.Dev.Reload,
      Hob.View,
      Hob.Menu,
      Hob.Plugin,
      Hob.Plugin.Manifest,
      Hob.Plugin.Packaging,
      Hob.Plugin.SelfTest,
      Hob.Window,
      Hob.Event.Tag,
      Hob.Element.Name,
      Hob.Element.Places,
      Hob.Icon,
      Hob.Element.RefusedError,
      Hob.Template.MissingAssignError,
      Hob.Window.CrashReport.RedactedError,
      Hob.Window.External,
      Hob.Window.Options,
      Hob.Window.Shortcuts,
      Hob.Windows,
      Hob.Socket,
      Hob.History,
      Hob.History.Assigns,
      Hob.History.Shortcuts,
      Hob.Surface,
      Hob.Surface.Program,
      Hob.Storage,
      Hob.Storage.Problem,
      Hob.Settings,
      Hob.WindowPlacement,
      Hob.Paths,
      Hob.Text.Buffer,
      Hob.Text.Position,
      Hob.Text.Range,
      Hob.Text.Edit,
      Hob.Text.Selection,
      Hob.Text.Transaction,
      Hob.Text.Transaction.Result,
      Hob.Text.Snapshot,
      Hob.Text.Viewport,
      Hob.Text.CaretGeometry,
      Hob.Text.RangeGeometry,
      Hob.Text.Rectangle,
      Hob.Text.Decoration,
      Hob.Text.InlineProjection,
      Hob.Text.BlockProjection,
      Hob.Text.StyleRun,
      Hob.Text.RichRun,
      Hob.Transfer.Payload,
      Hob.Transfer.Event,
      Hob.Display,
      Hob.Color,
      Hob.Element,
      Hob.Event,
      Hob.Picture,
      Hob.Raster,
      Hob.ResourceRef,
      Hob.Stream,
      Hob.StateStyle,
      Hob.Tailwind,
      Hob.Theme,
      Hob.Template,
      Hob.Template.Control,
      Hob.WindowSpec,
      Hob.Remote.Server,
      Hob.Remote.Client,
      Hob.Test,
      Hob.Test.UI,
      Hob.Test.Window,
      Hob.Test.Native,
      Hob.Test.Display,
      Hob.Stub,
      Hob.Stub.ReentryError,
      Hob.Stub.CancelledError,
      Hob.Stub.Req,
      Hob.Inspector,
      Hob.Inspector.Locator,
      Hob.Inspector.Server,
      Hob.Inspector.Client,
      Hob.Inspector.NativeUI,
      Hob.Inspector.Diagnostics,
      Hob.Inspector.Log,
      Hob.Inspector.Trace,
      Hob.Inspector.Flow,
      Hob.Inspector.Flow.Codegen,
      Hob.Inspector.Screenshot,
      Hob.Inspector.PNG,
      Hob.Inspector.Perf,
      Hob.Inspector.Coverage,
      Hob.Inspector.OSA11y,
      Hob.Inspector.OSA11y.Tree,
      Hob.Inspector.OSA11y.UIA,
      Hob.Inspector.OSA11y.AX,
      Hob.Inspector.OSA11y.ATSPI,
      Hob.Inspector.A11y,
      Hob.Inspector.Announcements,
      Hob.Inspector.Recorder,
      Hob.Inspector.Recording,
      Mix.Tasks.Hob.Inspect,
      Mix.Tasks.Hob.Release.Check
    ]
  end
end
