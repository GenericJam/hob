import Config

config :hob_native, build_native: true

# How long `assert_receive` waits before it fails. The default, 100 ms, is too short on a busy
# machine; a test that passes doesn't wait.
config :ex_unit, assert_receive_timeout: 5_000

cond do
  config_env() == :e2e ->
    config :hob_native, Hob.Native, host: :gpui_component

  config_env() == :test and config_target() == :native_test ->
    config :hob_native, Hob.Native, host: :gpui_component

  config_env() == :test ->
    config :hob_native, Hob.Native, host: :vanilla

  System.get_env("ZED_HEADLESS") == "1" ->
    config :hob_native, Hob.Native, host: :vanilla

  true ->
    config :hob_native, Hob.Native, host: :gpui_component
end
