import Config

config :hob_native, build_native: true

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
