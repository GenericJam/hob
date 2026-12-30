# What each "gpui" means, for dev/rename_to_hob.exs.
#
# Paths here are the ones after the rename, so a rule finds its files on a second run too.

anywhere = ~r//
compat = ~r{/native/compat/}
ours = ~r{^(?!.*/native/compat/)}
rust = ~r{^(?!.*/native/compat/).*\.(?:rs|lock)$}
not_rust = ~r{^(?!.*/native/compat/)(?!.*\.(?:rs|toml|lock)$)}
toml = ~r{^(?!.*/native/compat/).*\.toml$}
rust_source = ~r{^apps/[a-z_]+/native/(?!compat/).*\.rs$}
codegen = ~r{^(?:codegen/|rustq\.exs|test/.*codegen)}
tests = ~r{^(?:apps/[a-z_]+/)?test/}

# Read or defined by Zed's crates (1662f5f, the revision we pin, and gpui 0.3.0) or by
# gpui-component. GPUI_HEADLESS is also a variable of gpui_platform_linux 0.3.0; ours is older
# and different, and becomes HOB_HEADLESS. GPUI_LEAK_DETECTION is read only by our own patch in
# the revision we pin, but gpui 0.3.0 reads it too, for the same purpose.
toolkit_environment = ~w(
  GPUI_BENCH_ALLOCATOR GPUI_BENCH_SCENE_STATS GPUI_DEVICE_ID GPUI_DISABLE_DIRECT_COMPOSITION
  GPUI_FONTS_GAMMA GPUI_FONTS_GRAYSCALE_ENHANCED_CONTRAST GPUI_FONTS_SUBPIXEL_ENHANCED_CONTRAST
  GPUI_FXC_PATH GPUI_LEAK_DETECTION GPUI_LINUX_DISPLAY_MODE_SCENARIO GPUI_MANIFEST_DIR
  GPUI_MEASUREMENTS GPUI_RESTART_ARGUMENTS GPUI_RESTART_EXECUTABLE GPUI_RESTART_PID
  GPUI_RUN_UNTIL_PARKED_LOG GPUI_SMOKE_COMPOSITOR GPUI_TREE_DEPTH GPUI_X11_SCALE_FACTOR
  GPUI_X11_SCALE_FACTOR_ENV
)

# `{name, files, what, :keep | :hob}`. The first rule with a match around a "gpui" decides.
rules = [
  # The toolkit's names
  {:toolkit_environment, anywhere,
   ~r/\b(?:(?:DEP_)?GPUI_(?:COMPONENT|KIT)_[A-Z_]+|#{Enum.join(toolkit_environment, "|")})\b/,
   :keep},
  {:toolkit_url, anywhere,
   ~r{\[GPUI\]\(https://(?:www\.gpui\.rs|github\.com/zed-industries/gpui)\)|zed-industries/gpui\b|longbridge/gpui-component\b|\bwww\.gpui\.rs\b},
   :keep},
  {:toolkit_crate, anywhere,
   ~r/gpui[-_]component(?!s(?![a-z]))|\bgpui_(?:platform|linux|macos|windows|wgpu|macros|util|apple|web|tokio|shared_string)\b/,
   :keep},
  {:toolkit_crate, anywhere, ~r/zed_gpui(?: as gpui\b)?|real[-_]gpui|package = "gpui"|\bgpui::/,
   :keep},
  {:toolkit_crate, toml, ~r/^gpui = \{/m, :keep},
  # The vendored crates' folders, also in our own comments
  {:toolkit_path, ours, ~r{\bcompat/gpui\b}, :keep},
  # The family name inside test/support/fixtures/digits.ttf
  {:name_in_a_binary_file, ours, ~r/\bGPUI Test Digits\b/, :keep},

  # The past
  {:porting_guide, ours, ~r/\bporting-from-gpui\b/, :keep},
  {:history_link, anywhere,
   ~r{(?:GenericJam|elixir-crab)/gpui(?:/(?:issues|pull)/\d|#\d)|gh (?:pr|issue) view \d+ -R [\w-]+/gpui\b},
   :keep},
  {:credit, anywhere,
   ~r{\[elixir-crab/gpui\]\(https://github\.com/elixir-crab/gpui\)|\bGPUI for Elixir\b|\bGPUI fork\b},
   :keep},

  # Vendored crates: only our notes in them name our things
  {:our_name_in_a_vendored_crate, compat,
   ~r{\bGPUI\.(?=[A-Z])|\bgpui_(?:nif|native|core|components|dev)\b|\bmix gpui\.}, :hob},
  {:vendored, compat, ~r/gpui/i, :keep},

  # The generators write Rust: there `GPUI` and `:gpui` are the crate
  {:toolkit_in_generators, codegen,
   ~r/defrustmod\(GPUI, as: :gpui\)|\bGPUI\.(?=[a-z]|Length\b)|\bGpui\.[A-Z]\w*\.t\b|rust_path\(\[:gpui \||\[:GPUI(?=\]| \|)/,
   :keep},
  {:toolkit_type, ours, ~r/\[:gpui, :(?=[A-Z]|accesskit\b)|%\{gpui: (?=:[A-Z]|atom|gpui_role)/,
   :keep},
  {:toolkit_type, ours, ~r/\bgpui_(?:role|orientation|live)\b/, :keep},

  # Functions of our Rust code named after the toolkit they drive
  {:toolkit_in_rust, rust_source,
   ~r/\b[a-z]+(?:_[a-z]+)*_gpui(?:_[a-z]+)*\b|\bgpui_(?:keystrokes|frame_token|command_sender)\b|vendored-gpui/,
   :keep},

  # What a running app prints
  {:our_message, ours,
   ~r/GPUI (?:panic|test crash|fatal (?:signal|exception)|native library)\b|["\/]gpui: |"GPUI: |`GPUI\R/,
   :hob},

  # This library's names
  {:our_repository, ours, ~r{GenericJam/gpui\b}, :hob},
  {:our_path, ours,
   ~r{\b(?:apps|lib|test|dev|codegen|tasks|integration|e2e|repo|a|Caches|\.cache)/gpui\b|\.\./gpui\b|\bgpui/|\\gpui\\},
   :hob},
  {:our_path, ours, ~r{(?:cache>|/tmp)/gpui\b}, :hob},
  {:our_environment, ours, ~r/\bGPUI_[A-Z]/, :hob},
  {:our_module, ours,
   ~r/GPUI(?=\.[A-Z{*<#])|\b(?:defmodule|alias|use|import|require) GPUI\b|[~_]GPUI\b|GPUI[A-Z][a-z]|\bStaleGPUI\b|\bGpui(?=\.[A-Z])/,
   :hob},
  {:our_module, ours, ~r/^\s*"?GPUI"?,?$|\[:GPUI, :[A-Z]|loaded\?\(GPUI\)|"GPUI"(?=[,\]])/m,
   :hob},
  {:our_identifier, ours, ~r/gpui_[a-z%#$\\]|_gpui\b|_gpui_|\bgpui_/, :hob},
  {:our_identifier, ours, ~r/\bgpui[A-Z]|__gpui[A-Z]/, :hob},
  {:our_name, ours, ~r/\bgpui-(?=[a-z*#])|-gpui-|--gpui-|GPUI-Test-CA/, :hob},
  {:our_mix_task, ours, ~r/\bgpui\.(?=[a-z{*<])|\bmix gpui\b/, :hob},
  {:our_id, ours, ~r/\bdev\.gpui\b/, :hob},
  {:our_atom, not_rust, ~r/:gpui\b/, :hob},
  {:our_atom, not_rust,
   ~r/"gpui"|'gpui'|~w\([^)]*?\bgpui\b|packages\.gpui\b|\bgpui: %\{|\bgpui = |\(gpui,|\[gpui,|--transport http gpui\b/,
   :hob},

  # Prose. What only the sentence tells is in reviewed.exs
  {:toolkit_in_prose, ours, ~r/\bGPUI application (?:loop|has initialized)\b/, :keep},
  {:toolkit_in_rust, rust, ~r/\b(?:GPUI|gpui)\b/, :keep},
  {:window_title, tests, ~r/"GPUI (?=[A-Z+])/, :hob},
  {:our_message, ours,
   ~r/\bGPUI (?:trace|reloaded|compiled|discarded|display rejected|inspector|dev (?:server|reload)|source reloading|could not reload|runtime (?:snapshot |#\{)|snapshot (?:has|contains)|test display|native test|remote app server|local display)/,
   :hob},
  {:our_message, ours, ~r/\b(?:unknown|unsupported|duplicate|invalid) GPUI\b/, :hob},
  {:our_prose, ours,
   ~r/\bGPUI\s+(?:applications?|apps?|repository|checkout|documentation|examples?|flow|snapshots?|dependency|path dependency|Component Gallery|Components|Dev|Native|Doctor|templates?|views?|sessions?|peers|SafeRPC)\b/,
   :hob},
  {:our_prose, ours, ~r/GPUI's native library|PNG GPUI can show/, :hob},
  {:our_prose, ours, ~r/^# GPUI$/m, :hob},
  {:toolkit_in_prose, ours,
   ~r/\b(?:Rust|[Rr]eal|[Pp]inned|[Vv]anilla|native|normal|patched|Zed's)[\s-]+GPUI\b/, :keep},
  {:toolkit_in_prose, ours,
   ~r{\bGPUI Component\b|\bGPUI's (?:AccessKit|accessibility|window scale|X11)\b|\bGPUI/AccessKit|\bgpui's (?:own|test-support|`FileDropEvent`|animation)},
   :keep}
]

%{
  rules: rules,

  # Text that isn't renamed at all
  untouched_files: [
    porting_guide: ~r{^docs/porting-from-gpui\.md$},
    history: ~r{^(?:decisions|notes)/},
    copyright: ~r{(?:^|/)LICENSE[^/]*$},
    third_party_names:
      ~r{^(?:apps/hob_native/priv/THIRD_PARTY_NOTICES\.md$|dev/hob/maintainer/notices(?:\.ex$|/))},
    this_tool: ~r{^dev/rename_to_hob(?:\.exs|/)}
  ],
  our_changelogs: ~r{^(?:apps/[a-z_]+/)?CHANGELOG\.md$},

  # File names that keep a "gpui"
  kept_paths: [
    porting_guide: ~r{^docs/porting-from-gpui\.md$},
    history: ~r{^(?:decisions|notes)/},
    this_tool: ~r{^dev/rename_to_hob(?:\.exs|/)},
    compat_folder: ~r{/native/compat/}
  ],
  # Binary files with a "gpui" inside, which stays
  kept_binaries: [
    name_in_a_binary_file: ~r{^apps/hob_native/test/support/fixtures/digits\.ttf$}
  ],
  toolkit_file_names:
    ~r/gpui[-_](?:component(?!s(?![a-z]))|platform|linux|macos|windows|wgpu|macros|util)/,
  fork_release_files: [
    {"checksum-Elixir.GPUI.Native.NIF.exs", "gpui_nif-v0.2.0-carascan"},
    {"native-sources.sha256", "d6e7d575efde59fdab334eb4dd5ef979b51849a0f1001561771b7592980957a5"}
  ],

  # Changes of more than the name, before the rules: `{files, from, to}`
  rewrites: [
    {anywhere, "GPUI-ELIXIR PATCH", "HOB PATCH"},
    {ours, "gpui-elixir", "hob"},
    {ours, "gpui_elixir", "hob"},
    {ours, "GPUIElixir", "Hob"},
    {~r{^apps/}, ~r{github\.com/elixir-crab/gpui(?!/)}, "github.com/GenericJam/hob"},
    # Windows' short name of "hob-dev-reload-long-directory"
    {ours, "GPUI-D~1", "HOB-DE~1"},
    # The accessibility guide's old name for this project
    {ours, ~r/\bgpui_ex\b/, "hob"},
    # A loaded release, in tests, can't be a -dev version
    {tests, ~r/(?<![\d.])0\.2\.0-carascan\.1\b/, "0.1.0"},
    {ours, ~r/(?<![\d.])0\.2\.0-carascan\.1\b/, "0.1.0-dev"},
    {~r{^apps/[a-z_]+/native/Cargo\.toml$}, ~r/^version = "0\.2\.0"$/m,
     ~s(version = "0.1.0-dev")},
    {~r{^Cargo\.lock$},
     ~r/(?<=^name = "gpui_(?:nif|core)"\nversion = |^name = "gpui_components"\nversion = )"0\.2\.0"/m,
     ~s("0.1.0-dev")}
  ],

  # Run after the files are renamed
  generators: [
    ~w(mix rustq.gen),
    ~w(mix hob.tailwind.palette),
    ~w(mix rust.fmt),
    ~w(mix format)
  ]
}
