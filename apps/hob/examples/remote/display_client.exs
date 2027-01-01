# Run from the repository root with:
#   HOB_APP_HOST=127.0.0.1 HOB_APP_PORT=5050 \
#     RUST_FONTCONFIG_DLOPEN=1 mix run examples/remote/display_client.exs

host = System.get_env("HOB_APP_HOST", "127.0.0.1")
port = System.get_env("HOB_APP_PORT", "5050") |> String.to_integer()

{:ok, client} =
  Hob.Remote.Client.start_link(
    host: host,
    port: port,
    display: Hob.Display.Native
  )

{:ok, %{windows: windows}} = Hob.Remote.Client.mount(client)
IO.puts("Hob local display connected to #{host}:#{port}; mounted #{length(windows)} window(s)")

Process.sleep(:infinity)
