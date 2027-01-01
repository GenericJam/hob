# Run from the repository root with:
#   RUST_FONTCONFIG_DLOPEN=1 mix run apps/hob/examples/with_views/hello_window.exs

Code.require_file("support/hello_window.exs", __DIR__)

children = [WithViews.HelloWindow.App]
{:ok, supervisor} = Supervisor.start_link(children, strategy: :one_for_one)
[{_, runtime, _, _}] = Supervisor.which_children(supervisor)

IO.puts("Hello Hob is running. Press Ctrl+C twice to exit.")
Hob.Dev.Reload.wait(runtime, files: [Path.join(__DIR__, "support/hello_window.exs")])
