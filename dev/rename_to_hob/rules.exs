# Rule lists for dev/rename_to_hob.exs.
# Returns a plain map so the script stays dependency-free.

keep_env_vars = [
  # From gpui-component and gpui-component-assets build scripts / runtime.
  "DEP_GPUI_COMPONENT_DEFAULT_ICONS_ICONS_DIR",
  "GPUI_COMPONENT_DEFAULT_ICONS_ICONS_DIR",
  "GPUI_COMPONENT_DEFAULT_ICONS_DIR",
  "GPUI_MEASUREMENTS",
  # From Zed revision 1662f5f (and compat/gpui).
  "GPUI_CLOSE_ONE_WINDOW",
  "GPUI_CURSOR_STYLE_CHANGED",
  "GPUI_DISABLE_DIRECT_COMPOSITION",
  "GPUI_DOCK_MENU_ACTION",
  "GPUI_END_SESSION",
  "GPUI_FORCE_UPDATE_WINDOW",
  "GPUI_FXC_PATH",
  "GPUI_GPU_DEVICE_LOST",
  "GPUI_KEYBOARD_LAYOUT_CHANGED",
  "GPUI_KEYDOWN",
  "GPUI_LEAK_DETECTION",
  "GPUI_MANIFEST_DIR",
  "GPUI_RUN_UNTIL_PARKED_LOG",
  "GPUI_TASK_DISPATCHED_ON_MAIN_THREAD",
  "GPUI_TREE_DEPTH",
  "GPUI_X11_SCALE_FACTOR_ENV",
  "GPUI_X11_SCALE_FACTOR",
  # From official gpui 0.3.0 crates (excluding GPUI_HEADLESS, which is ours in 1662f5f).
  "GPUI_BENCH_ALLOCATOR",
  "GPUI_BENCH_SCENE_STATS",
  "GPUI_DEVICE_ID",
  "GPUI_DISPLAYS_CHANGED",
  "GPUI_FONTS_GAMMA",
  "GPUI_FONTS_GRAYSCALE_ENHANCED_CONTRAST",
  "GPUI_FONTS_SUBPIXEL_ENHANCED_CONTRAST",
  "GPUI_KIT_DEFAULT_ICONS_ICONS_DIR",
  "GPUI_KIT_DEFAULT_ICONS_DIR",
  "GPUI_LINUX_DISPLAY_MODE_SCENARIO",
  "GPUI_PRESENTABILITY_CHANGED",
  "GPUI_RESTART_ARGUMENTS",
  "GPUI_RESTART_EXECUTABLE",
  "GPUI_RESTART_PID",
  "GPUI_SMOKE_COMPOSITOR"
]

# Ours (none of these appear in Zed 1662f5f or compat/).
# Note: official gpui_platform_linux 0.3.0 adds its own GPUI_HEADLESS; roadmap step 3
# will bridge HOB_HEADLESS to it when moving to 0.3.0.
rename_env_vars = [
  {"GPUI_APP_HOST", "HOB_APP_HOST"},
  {"GPUI_APP_PORT", "HOB_APP_PORT"},
  {"GPUI_BUILD_FROM_SOURCE", "HOB_BUILD_FROM_SOURCE"},
  {"GPUI_COMMANDS", "HOB_COMMANDS"},
  {"GPUI_CRASH_DIR", "HOB_CRASH_DIR"},
  {"GPUI_DESIGN_OPTIONS_E2E", "HOB_DESIGN_OPTIONS_E2E"},
  {"GPUI_DEV_RELOAD", "HOB_DEV_RELOAD"},
  {"GPUI_DEV_SERVER_FILE", "HOB_DEV_SERVER_FILE"},
  {"GPUI_DEV_TOKEN", "HOB_DEV_TOKEN"},
  {"GPUI_E2E_CAPTURE_DIR", "HOB_E2E_CAPTURE_DIR"},
  {"GPUI_HALT_E2E", "HOB_HALT_E2E"},
  {"GPUI_HEADLESS_E2E_OPEN", "HOB_HEADLESS_E2E_OPEN"},
  {"GPUI_HEADLESS_E2E_TITLE", "HOB_HEADLESS_E2E_TITLE"},
  {"GPUI_HEADLESS", "HOB_HEADLESS"},
  {"GPUI_INSPECT_FILE", "HOB_INSPECT_FILE"},
  {"GPUI_INSPECT", "HOB_INSPECT"},
  {"GPUI_NATIVE_HOST", "HOB_NATIVE_HOST"},
  {"GPUI_NIF_COMMIT", "HOB_NIF_COMMIT"},
  {"GPUI_NIF_VARIANT", "HOB_NIF_VARIANT"},
  {"GPUI_PACKAGE_VALIDATION_ROOT", "HOB_PACKAGE_VALIDATION_ROOT"},
  {"GPUI_PID_FILE", "HOB_PID_FILE"},
  {"GPUI_RELOAD_PATHS_FILE", "HOB_RELOAD_PATHS_FILE"},
  {"GPUI_REMOTE_SSL_CACERTFILE", "HOB_REMOTE_SSL_CACERTFILE"},
  {"GPUI_REMOTE_SSL_CERTFILE", "HOB_REMOTE_SSL_CERTFILE"},
  {"GPUI_REMOTE_SSL_KEYFILE", "HOB_REMOTE_SSL_KEYFILE"},
  {"GPUI_REMOTE_SSL_SERVER_NAME", "HOB_REMOTE_SSL_SERVER_NAME"},
  {"GPUI_REMOTE_SSL", "HOB_REMOTE_SSL"},
  {"GPUI_SCREENSHOTS_DIR", "HOB_SCREENSHOTS_DIR"},
  {"GPUI_SECRET_", "HOB_SECRET_"},
  {"GPUI_SKIP_NATIVE", "HOB_SKIP_NATIVE"},
  {"GPUI_SMOKE_DATA_DIR", "HOB_SMOKE_DATA_DIR"},
  {"GPUI_SMOKE_JOB", "HOB_SMOKE_JOB"},
  {"GPUI_STUBS", "HOB_STUBS"},
  {"GPUI_TEST_DIR", "HOB_TEST_DIR"},
  {"GPUI_THEME_COLORS_E2E", "HOB_THEME_COLORS_E2E"},
  {"GPUI_TRACE_HALT", "HOB_TRACE_HALT"},
  {"GPUI_UPDATE_SCREENSHOTS", "HOB_UPDATE_SCREENSHOTS"},
  {"GPUI_X", "HOB_X"}
]

toolkit_tokens = [
  # Rust crates, Cargo features, host identifiers, and RustQ representations of toolkit types.
  "gpui-component-assets",
  "gpui-component-host-contract",
  "gpui-component-host",
  "gpui-component-inspect",
  "gpui-component-nodes",
  "gpui-component-registry",
  "gpui-component-schema",
  "gpui-component-slider",
  "gpui-component",
  "gpui_component",
  "gpui_platform",
  "gpui_linux",
  "gpui_macos",
  "gpui_windows",
  "gpui_wgpu",
  "gpui_macros",
  "gpui_util",
  "gpui_apple",
  "zed_gpui",
  "real-gpui",
  "real_gpui_disabled",
  "real_gpui_only",
  "gpui_role",
  "gpui_orientation",
  "gpui_live",
  "Gpui.AnyElement.t",
  "Gpui.DefiniteLength.t",
  "Gpui.Div.t",
  "Gpui.Length.t",
  # Toolkit paths and URLs.
  "https://github.com/zed-industries/zed",
  "https://github.com/zed-industries/gpui",
  "https://github.com/longbridge/gpui-component",
  "https://www.gpui.rs",
  "compat/gpui-component",
  "compat/gpui_linux",
  "compat/gpui_wgpu",
  "compat/gpui",
  # Rust crate references in Elixir schema/codegen and Rust sources.
  "[:gpui, :Role,",
  "[:gpui, :Orientation]",
  "[:gpui, :accesskit, :Live]",
  "[:gpui, :FontWeight,",
  "%{gpui: gpui_role}",
  "package = \"gpui\"",
  "crate::gpui",
  "use zed_gpui as gpui",
  "use super::{decoration_fit, gpui}",
  "use super::{gpui, Style}",
  "cargo tree -i gpui",
  "gpui::"
]

# Notice: order matters when replacements share prefixes. Longest/most specific first.
# `apps/gpui_native` is renamed before `compat/gpui` is protected so
# `apps/gpui_native/native/compat/gpui` becomes `apps/hob_native/native/compat/gpui`.
pre_protect_replacements = [
  {"GPUI-ELIXIR PATCH", "HOB PATCH"},
  {"apps/gpui_components", "apps/hob_components"},
  {"apps/gpui_native", "apps/hob_native"},
  {"apps/gpui_dev", "apps/hob_dev"},
  {"apps/gpui", "apps/hob"},
  {"gpui_nif", "hob_nif"},
  {"gpui_components", "hob_components"},
  {"gpui_native", "hob_native"},
  {"gpui_dev", "hob_dev"},
  {"gpui_core", "hob_core"}
]

code_replacements = [
  # Release download URLs & workflow flags belonging to hob (before issue-link protection).
  {"https://github.com/GenericJam/gpui/releases/download/",
   "https://github.com/GenericJam/hob/releases/download/"},
  {"-R GenericJam/gpui --ref", "-R GenericJam/hob --ref"},
  {"-R GenericJam/gpui -D apps/hob_native", "-R GenericJam/hob -D apps/hob_native"},
  {"https://hexdocs.pm/gpui", "https://hexdocs.pm/hob"},
  # Module names and runtime strings.
  {"Elixir.GPUI.Native.NIF", "Elixir.Hob.Native.NIF"},
  {"Elixir.Mix.Tasks.Gpui.", "Elixir.Mix.Tasks.Hob."},
  {"Mix.Tasks.Gpui.", "Mix.Tasks.Hob."},
  {"Mix.Tasks.Gpui", "Mix.Tasks.Hob"},
  {"GPUI.", "Hob."},
  {"~GPUI", "~HOB"},
  {"sigil_GPUI", "sigil_HOB"},
  {"GPUIAccessibleControl", "HobAccessibleControl"},
  {"GPUIElixirFullScreenObserver", "HobFullScreenObserver"},
  {"GPUIElixirScaledScreen", "HobScaledScreen"},
  {"GPUIElixirTextSizeObserver", "HobTextSizeObserver"},
  {"GPUIInput", "HobInput"},
  {"GPUIPrecompiledConsumerTest", "HobPrecompiledConsumerTest"},
  {"GPUIPrecompiledConsumer", "HobPrecompiledConsumer"},
  {"GPUIProtocol", "HobProtocol"},
  {"GPUITest", "HobTest"},
  {"GPUITextSurface", "HobTextSurface"},
  # Internal element IDs, action namespaces, and template/tailwind hooks.
  {"gpui-elixir-", "hob-"},
  {"gpui_elixir_input", "hob_input"},
  {"gpui_elixir", "hob"},
  {"__gpuiTailwindColors", "__hobTailwindColors"},
  {"__gpui_template_bindings__", "__hob_template_bindings__"},
  {"$gpui_stub_in_fake", "$hob_stub_in_fake"},
  # Apps, packages, atoms, message tags, error tags, and internal Rust functions.
  {"gpui_release_tools", "hob_release_tools"},
  {"gpui_precompiled_consumer", "hob_precompiled_consumer"},
  {"gpui_modules_fixture", "hob_modules_fixture"},
  {"gpui_observatory_ets_fixture", "hob_observatory_ets_fixture"},
  {"gpui_no_such_application", "hob_no_such_application"},
  {"gpui_inspector_log", "hob_inspector_log"},
  {"invalid_gpui_stubs", "invalid_hob_stubs"},
  {"gpui_stubs", "hob_stubs"},
  {"gpui_app", "hob_app"},
  {"gpui_reload", "hob_reload"},
  {"gpui_remote_accept_error", "hob_remote_accept_error"},
  {"gpui_remote_accepted", "hob_remote_accepted"},
  {"gpui_snapshot", "hob_snapshot"},
  {"gpui_system_text_scale", "hob_system_text_scale"},
  {"gpui_runtime_stopped", "hob_runtime_stopped"},
  {"gpui_runtime_start_failed", "hob_runtime_start_failed"},
  {"gpui_command_timeout", "hob_command_timeout"},
  {"gpui_command_sender", "hob_command_sender"},
  {"gpui_host_start_timeout", "hob_host_start_timeout"},
  {"gpui_host_start_failed", "hob_host_start_failed"},
  {"gpui_main_thread_bridge_unavailable", "hob_main_thread_bridge_unavailable"},
  {"gpui_main_thread_unavailable", "hob_main_thread_unavailable"},
  {"stop_gpui_on_halt", "stop_hob_on_halt"},
  {"shutdown_gpui", "shutdown_hob"},
  {"run_gpui", "run_hob"},
  {"await_gpui_frame_after", "await_hob_frame_after"},
  {"await_gpui_frame", "await_hob_frame"},
  {"gpui_frame_token", "hob_frame_token"},
  {"open_gpui_window", "open_hob_window"},
  {"update_gpui_window", "update_hob_window"},
  {"close_gpui_window", "close_hob_window"},
  {"activate_gpui_window", "activate_hob_window"},
  {"inject_gpui_input", "inject_hob_input"},
  {"gpui_keystrokes", "hob_keystrokes"},
  {"gpui_inspect", "hob_inspect"},
  {"gpui_smoke", "hob_smoke"},
  {"gpui_monkey", "hob_monkey"},
  {"gpui_screenshots", "hob_screenshots"},
  {"gpui_dependency", "hob_dependency"},
  {"gpui_dir", "hob_dir"},
  {"gpui_ex", "hob"},
  # Bundle IDs, reverse-DNS test IDs, 8.3 short directory example, stderr log prefix.
  {"dev.gpui.", "dev.hob."},
  {"GPUI-D~1", "HOB-DE~1"},
  {"\"gpui: ", "\"hob: "},
  {"`gpui: ", "`hob: "},
  # Cache, data, temp, and build directories.
  {":filename.basedir(:user_cache, \"gpui\")", ":filename.basedir(:user_cache, \"hob\")"},
  {"<user cache>/gpui/", "<user cache>/hob/"},
  {"`gpui/crashes`", "`hob/crashes`"},
  {"/tmp/gpui-crashes/", "/tmp/hob-crashes/"},
  # Paths and globs.
  {"dev/mix/tasks/gpui", "dev/mix/tasks/hob"},
  {"dev/gpui/", "dev/hob/"},
  {"codegen/gpui/", "codegen/hob/"},
  {"lib/gpui/", "lib/hob/"},
  {"lib/gpui.ex", "lib/hob.ex"},
  {"test/gpui/", "test/hob/"},
  {"test/gpui_test.exs", "test/hob_test.exs"},
  {"test/gpui ", "test/hob "},
  {"../gpui/", "../hob/"},
  {"\"../gpui\"", "\"../hob\""},
  {"gpui-*.tar", "hob-*.tar"},
  {"gpui_doctor_test.exs", "hob_doctor_test.exs"},
  {"gpui_icon_test.exs", "hob_icon_test.exs"},
  {"gpui_inspect_alias_test.exs", "hob_inspect_alias_test.exs"},
  {"gpui_test_native_test.exs", "hob_test_native_test.exs"},
  # Mix tasks.
  {"gpui.doctor", "hob.doctor"},
  {"gpui.icon", "hob.icon"},
  {"gpui.inspect", "hob.inspect"},
  {"gpui.gen.flow_test", "hob.gen.flow_test"},
  {"gpui.monkey", "hob.monkey"},
  {"gpui.record", "hob.record"},
  {"gpui.server", "hob.server"},
  {"gpui.smoke", "hob.smoke"},
  {"gpui.dev", "hob.dev"},
  {"gpui.tailwind.palette", "hob.tailwind.palette"},
  {"gpui.test.", "hob.test."},
  {"gpui.release.", "hob.release."},
  {"gpui.visual.capture", "hob.visual.capture"},
  # Our hyphenated prefixes (threads, temp dirs, drivers, RustQ target names).
  {"gpui-agent-", "hob-agent-"},
  {"gpui-announcement", "hob-announcement"},
  {"gpui-app-icon-", "hob-app-icon-"},
  {"gpui-application", "hob-application"},
  {"gpui-archive-test-", "hob-archive-test-"},
  {"gpui-archive-", "hob-archive-"},
  {"gpui-atspi-e2e-", "hob-atspi-e2e-"},
  {"gpui-atspi-timeout-", "hob-atspi-timeout-"},
  {"gpui-atspi-timeout", "hob-atspi-timeout"},
  {"gpui-capture-", "hob-capture-"},
  {"gpui-changelog-", "hob-changelog-"},
  {"gpui-clicks-", "hob-clicks-"},
  {"gpui-command", "hob-command"},
  {"gpui-compose-headless-", "hob-compose-headless-"},
  {"gpui-compose-", "hob-compose-"},
  {"gpui-core-style-application", "hob-core-style-application"},
  {"gpui-core-style", "hob-core-style"},
  {"gpui-cover-", "hob-cover-"},
  {"gpui-coverage-e2e-", "hob-coverage-e2e-"},
  {"gpui-coverage-", "hob-coverage-"},
  {"gpui-covered-", "hob-covered-"},
  {"gpui-crash-e2e-", "hob-crash-e2e-"},
  {"gpui-crash-", "hob-crash-"},
  {"gpui-crashes", "hob-crashes"},
  {"gpui-decode", "hob-decode"},
  {"gpui-dependency-inventory", "hob-dependency-inventory"},
  {"gpui-design-options-e2e-", "hob-design-options-e2e-"},
  {"gpui-desktop-driver", "hob-desktop-driver"},
  {"gpui-dev-reload-long-directory", "hob-dev-reload-long-directory"},
  {"gpui-dev-reload-", "hob-dev-reload-"},
  {"gpui-dev-server-", "hob-dev-server-"},
  {"gpui-dev-trace-", "hob-dev-trace-"},
  {"gpui-dialog-inspect-", "hob-dialog-inspect-"},
  {"gpui-display-scale-", "hob-display-scale-"},
  {"gpui-drop-files-", "hob-drop-files-"},
  {"gpui-e2e-driver", "hob-e2e-driver"},
  {"gpui-file-drop-", "hob-file-drop-"},
  {"gpui-file-picker-", "hob-file-picker-"},
  {"gpui-frame", "hob-frame"},
  {"gpui-gestures-", "hob-gestures-"},
  {"gpui-glibc-test-", "hob-glibc-test-"},
  {"gpui-glibc-", "hob-glibc-"},
  {"gpui-headless-open-", "hob-headless-open-"},
  {"gpui-image-palette-", "hob-image-palette-"},
  {"gpui-masked-flow-", "hob-masked-flow-"},
  {"gpui-masked-inspect-", "hob-masked-inspect-"},
  {"gpui-masked-runflow-trace-", "hob-masked-runflow-trace-"},
  {"gpui-masked-trace-", "hob-masked-trace-"},
  {"gpui-monkey-e2e-", "hob-monkey-e2e-"},
  {"gpui-motion-", "hob-motion-"},
  {"gpui-multiline-enter-", "hob-multiline-enter-"},
  {"gpui-native-test", "hob-native-test"},
  {"gpui-no-cargo", "hob-no-cargo"},
  {"gpui-no-such-file-", "hob-no-such-file-"},
  {"gpui-package-icons-", "hob-package-icons-"},
  {"gpui-package-refused-", "hob-package-refused-"},
  {"gpui-package-small-", "hob-package-small-"},
  {"gpui-packages-", "hob-packages-"},
  {"gpui-perf-e2e-", "hob-perf-e2e-"},
  {"gpui-precompiled-", "hob-precompiled-"},
  {"gpui-reload-paths-", "hob-reload-paths-"},
  {"gpui-scale-", "hob-scale-"},
  {"gpui-screenshot-e2e-", "hob-screenshot-e2e-"},
  {"gpui-screenshot-test-", "hob-screenshot-test-"},
  {"gpui-scroll-", "hob-scroll-"},
  {"gpui-smoke-e2e-", "hob-smoke-e2e-"},
  {"gpui-smoke-test-", "hob-smoke-test-"},
  {"gpui-state-styles-e2e-", "hob-state-styles-e2e-"},
  {"gpui-states-headless-", "hob-states-headless-"},
  {"gpui-states-", "hob-states-"},
  {"gpui-stream-", "hob-stream-"},
  {"gpui-stub-flow-", "hob-stub-flow-"},
  {"gpui-stub-trace-", "hob-stub-trace-"},
  {"gpui-stubs-e2e-", "hob-stubs-e2e-"},
  {"gpui-test-crash", "hob-test-crash"},
  {"gpui-text-scale", "hob-text-scale"},
  {"gpui-text-fields-", "hob-text-fields-"},
  {"gpui-theme-colors-e2e-", "hob-theme-colors-e2e-"},
  {"gpui-trace-test-", "hob-trace-test-"},
  {"gpui-uia-client", "hob-uia-client"},
  {"gpui-ui-scale-", "hob-ui-scale-"},
  {"gpui-virtual-", "hob-virtual-"},
  {"gpui-visual-dark", "hob-visual-dark"},
  {"gpui-visual", "hob-visual"},
  {"gpui-app", "hob-app"}
]

code_regex_replacements = [
  # Elixir module / atom / config / message tags.
  {~r/\b(defmodule|use|alias|import|require) GPUI\b/, "\\1 Hob"},
  {~r/(\{\s*|\[\s*|,\s*|\(\s*):GPUI\b/, "\\1:Hob"},
  {~r/(\{\s*|\[\s*|,\s*|\(\s*|app:\s*|config\s+|get_env\(|put_env\(|delete_env\(|compile_env\(|fetch_env!?\(|app_dir\(|ensure_all_started\(|start\(|load\(|stop\(|in_project\(|Path\.app\(|hex\(|public_dependency\(|name:\s*):gpui\b/,
   "\\1:hob"},
  {~r/(\bPath\.join\(\[?[^\n]*)"gpui"(\s*[\],\)])/, "\\1\"hob\"\\2"},
  {~r/name:\s*"gpui"/, "name: \"hob\""},
  {~r/"GPUI"(?=\s*[,\]]|\s*$)/, "\"Hob\""},
  {~r/(["`])gpui(["`])(?=\s*[,\]]|\s+in\b)/, "\\1hob\\2"},
  {~r/(\bGPUI\b)(?=\s*,\s*\[)/, "Hob"},
  {~r/~w\(([^)]*)\bgpui\b([^)]*)\)/, "~w(\\1hob\\2)"}
]

# General prose phrases where "GPUI" clearly means this Elixir library ("Hob").
prose_replacements = [
  {"Testing GPUI applications", "Testing Hob applications"},
  {"GPUI applications", "Hob applications"},
  {"GPUI application", "Hob application"},
  {"GPUI apps", "Hob apps"},
  {"GPUI app", "Hob app"},
  {"GPUI templates", "Hob templates"},
  {"GPUI template", "Hob template"},
  {"GPUI snapshot", "Hob snapshot"},
  {"GPUI flow", "Hob flow"},
  {"GPUI trace", "Hob trace"},
  {"GPUI repository", "Hob repository"},
  {"GPUI checkout", "Hob checkout"},
  {"GPUI dev server", "Hob dev server"},
  {"GPUI reloaded", "Hob reloaded"},
  {"GPUI dev reload", "Hob dev reload"},
  {"GPUI source reloading", "Hob source reloading"},
  {"GPUI could not reload", "Hob could not reload"},
  {"GPUI compiled", "Hob compiled"},
  {"GPUI discarded a view update", "Hob discarded a view update"},
  {"GPUI display rejected a view update", "Hob display rejected a view update"},
  {"GPUI runtime ", "Hob runtime "},
  {"GPUI documentation", "Hob documentation"},
  {"Contribute to GPUI", "Contribute to Hob"},
  {"GPUI examples", "Hob examples"},
  {"GPUI Component Gallery", "Hob Component Gallery"},
  {"GPUI Components", "Hob Components"},
  {"GPUI Native", "Hob Native"},
  {"# GPUI Dev", "# Hob Dev"},
  {"# GPUI\n", "# Hob\n"},
  {"Hello, GPUI", "Hello, Hob"},
  {"Hello GPUI", "Hello Hob"},
  {"GPUI remote app server", "Hob remote app server"},
  {"GPUI local display", "Hob local display"},
  {"remote GPUI ", "remote Hob "},
  {"unsupported GPUI ", "unsupported Hob "},
  {"unknown GPUI ", "unknown Hob "},
  {"duplicate GPUI ", "duplicate Hob "},
  {"invalid GPUI ", "invalid Hob "},
  {"GPUI SafeRPC", "Hob SafeRPC"},
  {"GPUI interaction tests", "Hob interaction tests"},
  {"GPUI pixel length", "Hob pixel length"},
  {"GPUI RGB color", "Hob RGB color"},
  {"GPUI image elements", "Hob image elements"},
  {"GPUI element styles", "Hob element styles"},
  {"GPUI element values", "Hob element values"},
  {"GPUI view", "Hob view"},
  {"GPUI windows", "Hob windows"},
  {"GPUI separates", "Hob separates"},
  {"GPUI keeps", "Hob keeps"},
  {"GPUI requires", "Hob requires"},
  {"GPUI rejects", "Hob rejects"},
  {"GPUI exposes", "Hob exposes"},
  {"GPUI provides", "Hob provides"},
  {"GPUI transfers", "Hob transfers"},
  {"GPUI motion", "Hob motion"},
  {"GPUI presentation extensions", "Hob presentation extensions"},
  {"GPUI behavior", "Hob behavior"},
  {"GPUI can run", "Hob can run"},
  {"GPUI supports", "Hob supports"},
  {"GPUI finds", "Hob finds"},
  {"GPUI puts", "Hob puts"},
  {"GPUI scales", "Hob scales"},
  {"GPUI compilation", "Hob compilation"},
  {"GPUI path dependency", "Hob path dependency"},
  {"GPUI dependency", "Hob dependency"},
  {"GPUI from a local checkout", "Hob from a local checkout"},
  {"GPUI itself", "Hob itself"},
  {"GPUI's internal schema", "Hob's internal schema"},
  {"GPUI's native library", "Hob's native library"},
  {"GPUI's public Elixir API", "Hob's public Elixir API"},
  {"GPUI's own", "Hob's own"},
  {"GPUI as a dependency", "Hob as a dependency"},
  {"a GPUI checkout", "a Hob checkout"},
  {"the GPUI ", "the Hob "},
  {"of GPUI\n", "of Hob\n"},
  {"with GPUI\n", "with Hob\n"}
]

# File-specific replacements, keyed by normalized (post-rename) relative path.
file_specific_replacements = [
  {"mix.exs",
   [
     {~s(@version "0.2.0-carascan.1"), ~s(@version "0.1.0-dev")},
     {"# The carascan fork's coordinated version: the upstream release it is based on, then\n  # `-carascan.N`, raised for each fork release (tag `v<version>`; see\n  # apps/hob/guides/deployment/native-builds.md, \"Fork releases\").",
      "# Coordinated version for hob packages and the precompiled NIF release."}
   ]},
  {"apps/hob/mix.exs",
   [
     {~s(@version "0.2.0-carascan.1"), ~s(@version "0.1.0-dev")},
     {~s(@source_url "https://github.com/elixir-crab/gpui"),
      ~s(@source_url "https://github.com/GenericJam/hob")}
   ]},
  {"apps/hob_components/mix.exs",
   [
     {~s(@version "0.2.0-carascan.1"), ~s(@version "0.1.0-dev")},
     {~s(@source_url "https://github.com/elixir-crab/gpui"),
      ~s(@source_url "https://github.com/GenericJam/hob")}
   ]},
  {"apps/hob_native/mix.exs",
   [
     {~s(@version "0.2.0-carascan.1"), ~s(@version "0.1.0-dev")},
     {~s(@source_url "https://github.com/elixir-crab/gpui"),
      ~s(@source_url "https://github.com/GenericJam/hob")}
   ]},
  {"apps/hob_dev/mix.exs",
   [
     {~s(@version "0.2.0-carascan.1"), ~s(@version "0.1.0-dev")},
     {~s(@source_url "https://github.com/elixir-crab/gpui"),
      ~s(@source_url "https://github.com/GenericJam/hob")}
   ]},
  {"apps/hob/native/Cargo.toml",
   [
     {~s(version = "0.2.0"), ~s(version = "0.1.0-dev")}
   ]},
  {"apps/hob_components/native/Cargo.toml",
   [
     {~s(version = "0.2.0"), ~s(version = "0.1.0-dev")}
   ]},
  {"apps/hob_native/native/Cargo.toml",
   [
     {~s(version = "0.2.0"), ~s(version = "0.1.0-dev")}
   ]},
  {".github/workflows/precompiled-nif.yml",
   [
     {~s(tags: ["v*-carascan.*"]), ~s(tags: ["v*"])},
     {~s(if [ "$GITHUB_REF_NAME" != "v$VERSION" ] || [[ "$VERSION" != *-carascan.* ]]; then),
      ~s(if [ "$GITHUB_REF_NAME" != "v$VERSION" ]; then)},
     {"# The carascan fork's precompiled NIFs: every published variant (`vanilla`,\n# `gpui-component` and their development `-inspect` builds) for each target, built from\n# the fork's sources. A `v<version>` tag of a fork version (`0.2.0-carascan.N`) publishes",
      "# Hob's precompiled NIFs: every published variant (`vanilla`,\n# `gpui-component` and their development `-inspect` builds) for each target, built from\n# hob's sources. A `v<version>` tag (`0.1.0-dev` etc.) publishes"},
     {"tag $GITHUB_REF_NAME must be v<fork version>;", "tag $GITHUB_REF_NAME must be v<version>;"}
   ]},
  {"apps/hob/README.md",
   [
     {~s({:hob, "== 0.2.0"}), ~s({:hob, "== 0.1.0-dev"})},
     {~s({:hob_native, "== 0.2.0"}), ~s({:hob_native, "== 0.1.0-dev"})},
     {"## Why GPUI", "## Why Hob"}
   ]},
  {"apps/hob_components/README.md",
   [
     {"https://github.com/elixir-crab/gpui", "https://github.com/GenericJam/hob"},
     {"controls for GPUI,", "controls for Hob,"}
   ]},
  {"apps/hob_dev/README.md",
   [
     {"https://github.com/elixir-crab/gpui", "https://github.com/GenericJam/hob"},
     {~s({:hob_native, "== 0.2.0"}), ~s({:hob_native, "== 0.1.0-dev"})},
     {~s({:hob_dev, "== 0.2.0"), ~s({:hob_dev, "== 0.1.0-dev")},
     {"GPUI dev server", "Hob dev server"},
     {"With GPUI from a local checkout", "With Hob from a local checkout"},
     {"next to your GPUI dependency", "next to your Hob dependency"}
   ]},
  {"apps/hob/test/hob/inspector/diagnostics_test.exs",
   [
     {~s(version: "0.2.0-carascan.1"), ~s(version: "0.1.0-dev")},
     {"v0.2.0-carascan.1", "v0.1.0-dev"}
   ]},
  {"apps/hob/test/hob/mix/hob_doctor_test.exs",
   [
     {"0.2.0-carascan.1", "0.1.0-dev"}
   ]},
  {"apps/hob_native/test/test/hob/native/precompiled_test.exs",
   [
     {~s(@version "0.2.0-carascan.1"), ~s(@version "0.1.0-dev")},
     {"v0.2.0-carascan.1", "v0.1.0-dev"},
     {~s|String.replace(@artifact, "carascan.1", "carascan.2")|,
      ~s|String.replace(@artifact, "0.1.0-dev", "0.1.0-dev.2")|},
     {"Path.join(tmp, \"gpui\")", "Path.join(tmp, \"hob\")"},
     {"gpui as a git dependency", "hob as a git dependency"}
   ]},
  {"README.md",
   [
     {"its modules are still called `Hob.*`", "its modules are now called `Hob.*`"},
     {"[the Hob documentation]", "[the documentation]"},
     {"**Works today**, as `Hob.*`", "**Works today**, as `Hob.*`"}
   ]},
  {"AGENTS.md",
   [
     {"still called `Hob.*`", "now called `Hob.*`"},
     {"(GPUI as a dependency)", "(Hob as a dependency)"},
     {"rebuilds GPUI and its", "rebuilds Hob and its"},
     {"from the Hob checkout", "from the Hob checkout"},
     {"`hob` itself", "`hob` itself"},
     {"These rules came with the fork. They still use `GPUI` names and `carascan`, the fork's branch;\nhere the branch is `main`.",
      "These rules came with the fork. Code names were renamed to `Hob`/`hob`; `carascan` refers to the fork's historical branch, and here the branch is `main`."},
     {"the Hob repository", "the Hob repository"}
   ]},
  {"apps/hob/guides/deployment/native-builds.md",
   [
     {"v0.2.0-carascan.N", "v<version>"},
     {"`0.2.0-carascan.1`", "`0.1.0-dev`"},
     {"the Hob repository's", "the Hob repository's"},
     {"depend on GPUI by path", "depend on Hob by path"},
     {"GPUI is a private, unreleased project", "Hob is an unreleased project"}
   ]},
  {"apps/hob/guides/internals/platform-support.md",
   [
     {"GPUI is a private, unreleased project", "Hob is an unreleased project"}
   ]},
  {"apps/hob/guides/testing/inspector.md",
   [
     {"GPUI a path dependency", "Hob a path dependency"},
     {"first rebuilds GPUI, its native library", "first rebuilds Hob, its native library"},
     {"runs the GPUI the app was", "runs the Hob the app was"},
     {"run the GPUI it was built with", "run the Hob it was built with"},
     {"where GPUI was never built", "where Hob was never built"},
     {"only once GPUI has been built", "only once Hob has been built"},
     {"GPUI checkout:", "Hob checkout:"},
     {"from the Hob checkout's root", "from the Hob checkout's root"}
   ]},
  {"apps/hob/lib/hob/inspector/diagnostics.ex",
   [
     {"(GPUI itself when", "(Hob itself when"}
   ]},
  {"apps/hob/lib/hob/inspector/server.ex",
   [
     {"e.g. a GPUI ", "e.g. a Hob "}
   ]},
  {"apps/hob/lib/hob/inspector/coverage.ex",
   [
     {"leaving out GPUI's own", "leaving out Hob's own"}
   ]},
  {"apps/hob/guides/ui/commands-and-shortcuts.md",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/examples/features/resource_ref_image.exs",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/examples/features/run_editable_text_surface.exs",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/examples/features/run_rich_transcript.exs",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/examples/getting_started/01_hello_window.exs",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/examples/getting_started/03_supervised_updates.exs",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/examples/remote/display_client.exs",
   [
     {"# Run from the GPUI repository with:", "# Run from the Hob repository with:"}
   ]},
  {"apps/hob/lib/hob/native/precompiled.ex",
   [
     {"the GPUI repository", "the Hob repository"}
   ]},
  {".cargo/config.toml",
   [
     {"path dependencies on GPUI included", "path dependencies on Hob included"}
   ]},
  {"apps/hob_native/native/src/app_icon.rs",
   [
     {"\"gpui: the application icon", "\"hob: the application icon"}
   ]},
  {"apps/hob_native/native/src/runtime.rs",
   [
     {"\"gpui: the application", "\"hob: the application"}
   ]},
  {"apps/hob_native/native/src/window.rs",
   [
     {"\"gpui: chosen path", "\"hob: chosen path"},
     {"\"gpui: path dialog", "\"hob: path dialog"}
   ]},
  {"apps/hob_dev/test/hob/dev_server/crash_test.exs",
   [
     {"gpui_nif.so", "hob_nif.so"}
   ]},
  {"apps/hob_dev/test/support/fake_app.exs",
   [
     {"\"gpui_", "\"hob_"}
   ]}
]

# Audit rules: every remaining case-insensitive "gpui" hit must match one of these.
# Order matters: first match wins.
audit_keep_rules = [
  {:compat_vendored, "Vendored upstream crate and patch notes under compat/ (only patch markers renamed)",
   fn path, _line, _match -> String.contains?(path, "/native/compat/") end},
  {:decision_history, "Historical decision record",
   fn path, _line, _match -> String.starts_with?(path, "decisions/") end},
  {:notes_history, "Historical engineering note or pre-0.2 plan",
   fn path, _line, _match -> String.starts_with?(path, "notes/") end},
  {:changelog_released, "Released version entry in CHANGELOG.md",
   fn path, _line, _match ->
     path == "CHANGELOG.md" or Regex.match?(~r{^apps/[^/]+/CHANGELOG\.md$}, path)
   end},
  {:script_self, "Rename script and its rule lists",
   fn path, _line, _match ->
     path == "dev/rename_to_hob.exs" or String.starts_with?(path, "dev/rename_to_hob/")
   end},
  {:upstream_repo_url, "Upstream Zed, gpui-component, or gpui.rs URL",
   fn _path, line, _match ->
     String.contains?(line, "zed-industries/gpui") or
       String.contains?(line, "zed-industries/zed") or
       String.contains?(line, "longbridge/gpui-component") or
       String.contains?(line, "www.gpui.rs")
   end},
  {:history_issue_or_fork_ref, "Historical link to GenericJam/gpui or elixir-crab/gpui issue/PR/fork",
   fn _path, line, _match ->
     Regex.match?(~r{(?:GenericJam|elixir-crab)/gpui(?:/(?:issues|pull)/\d+|#\d+)}, line) or
       String.contains?(line, "gh pr view 1 -R GenericJam/gpui") or
       String.contains?(line, "a fork of\n") or
       String.contains?(line, "[elixir-crab/gpui](https://github.com/elixir-crab/gpui)")
   end},
  {:upstream_attribution, "Credit to Danila Poyarkov's GPUI for Elixir",
   fn _path, line, _match ->
     String.contains?(line, "GPUI for Elixir") or String.contains?(line, "dannote")
   end},
  {:toolkit_env_var, "Environment variable or constant owned by Zed GPUI or gpui-component",
   fn _path, line, _match ->
     Enum.any?(keep_env_vars, &String.contains?(line, &1))
   end},
  {:toolkit_crate_or_feature, "Rust GPUI / gpui-component crate, cargo feature, or host variant",
   fn _path, line, _match ->
     Regex.match?(
       ~r{\b(?:gpui-component(?:-assets|-host(?:-contract)?|-inspect|-nodes|-registry|-schema|-slider)?|gpui_component|gpui_platform|gpui_linux|gpui_macos|gpui_windows|gpui_wgpu|gpui_macros|gpui_util|gpui_apple|zed_gpui|real-gpui|real_gpui_disabled|real_gpui_only|gpui_role|gpui_orientation|gpui_live|gpui::|Gpui\.(?:AnyElement|DefiniteLength|Div|Length)\.t)\b},
       line
     ) or String.contains?(line, "compat/gpui") or String.contains?(line, "package = \"gpui\"") or
       String.contains?(line, "[:gpui,") or String.contains?(line, "%{gpui:") or
       String.contains?(line, "as gpui") or String.contains?(line, "crate::gpui")
   end}
]

%{
  skip_paths: [
    "dev/rename_to_hob.exs",
    "dev/rename_to_hob",
    "decisions",
    "notes",
    "LICENSE",
    "apps/gpui/LICENSE",
    "apps/gpui_components/LICENSE",
    "apps/gpui_native/LICENSE",
    "apps/gpui_dev/LICENSE",
    "apps/hob/LICENSE",
    "apps/hob_components/LICENSE",
    "apps/hob_native/LICENSE",
    "apps/hob_dev/LICENSE"
  ],
  skip_exact_files: ["Cargo.lock", "mix.lock"],
  binary_extensions: ~w(.png .jpg .jpeg .gif .ico .icns .ttf .otf .woff .woff2 .tar .gz .so .dll .dylib .beam .ez),
  generated_patterns: [
    ~r{^apps/(?:gpui|hob)/lib/(?:gpui|hob)/native/(?:generated|facade|test_driver)\.ex$},
    ~r{^apps/(?:gpui|hob)/lib/(?:gpui|hob)/tailwind/palette\.ex$},
    ~r{^apps/(?:gpui|hob|gpui_components|hob_components|gpui_native|hob_native)/native/src/generated/.*\.rs$}
  ],
  stale_release_files: [
    {"checksum-Elixir.GPUI.Native.NIF.exs", "gpui_nif-v0.2.0-carascan"},
    {"native-sources.sha256", "d6e7d575efde59fdab334eb4dd5ef979b51849a0f1001561771b7592980957a5"}
  ],
  path_segment_renames: %{
    "gpui" => "hob",
    "gpui_components" => "hob_components",
    "gpui_native" => "hob_native",
    "gpui_dev" => "hob_dev",
    "gpui.ex" => "hob.ex",
    "gpui.doctor.ex" => "hob.doctor.ex",
    "gpui.icon.ex" => "hob.icon.ex",
    "gpui.inspect.ex" => "hob.inspect.ex",
    "gpui.gen.flow_test.ex" => "hob.gen.flow_test.ex",
    "gpui.monkey.ex" => "hob.monkey.ex",
    "gpui.record.ex" => "hob.record.ex",
    "gpui.server.ex" => "hob.server.ex",
    "gpui.smoke.ex" => "hob.smoke.ex",
    "gpui_doctor_test.exs" => "hob_doctor_test.exs",
    "gpui_icon_test.exs" => "hob_icon_test.exs",
    "gpui_inspect_alias_test.exs" => "hob_inspect_alias_test.exs",
    "gpui_test_native_test.exs" => "hob_test_native_test.exs",
    "gpui_test.exs" => "hob_test.exs"
  },
  compat_markers: [{"GPUI-ELIXIR PATCH", "HOB PATCH"}],
  keep_env_vars: keep_env_vars,
  rename_env_vars: rename_env_vars,
  toolkit_tokens: toolkit_tokens,
  protected_regexes: [
    ~r{https://github\.com/(?:GenericJam|elixir-crab)/gpui/(?:issues|pull)/\d+},
    ~r{(?:GenericJam|elixir-crab)/gpui#\d+},
    ~r{gh pr view \d+ -R GenericJam/gpui},
    ~r{\[elixir-crab/gpui\]\(https://github\.com/elixir-crab/gpui\)},
    ~r{Danila Poyarkov[^\n]*GPUI for Elixir},
    ~r|use super::\{[^}\n]*\bgpui\b[^}\n]*\}|,
    ~r{\buse crate::gpui\b},
    ~r{\buse gpui\b},
    ~r{\bas gpui\b}
  ],
  pre_protect_replacements: pre_protect_replacements,
  code_replacements: code_replacements,
  code_regex_replacements: code_regex_replacements,
  prose_replacements: prose_replacements,
  file_specific_replacements: file_specific_replacements,
  audit_keep_rules: audit_keep_rules
}
