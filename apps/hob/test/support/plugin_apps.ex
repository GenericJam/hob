defmodule Hob.TestSupport.PluginApps do
  @moduledoc """
  Throw-away plugins: real OTP applications, compiled into a scratch folder and put on the code
  path, with their modules not loaded, as a dependency's are when an app starts.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  @doc """
  Builds the application `app` under `dir` with the modules in `source`, and `manifest`, a term or
  the file's text, as its `priv/hob_plugin.exs`. `nil` leaves the file out.
  """
  @spec build(Path.t(), atom(), String.t(), term()) :: :ok
  def build(dir, app, source, manifest) do
    root = Path.join(dir, Atom.to_string(app))
    ebin = Path.join(root, "ebin")
    File.mkdir_p!(ebin)

    modules =
      for {module, beam} <- Code.compile_string(source) do
        File.write!(Path.join(ebin, "#{module}.beam"), beam)
        unload(module)
        module
      end

    spec = {:application, app, vsn: ~c"1.2.3", modules: modules, applications: [:kernel, :stdlib]}
    File.write!(Path.join(ebin, "#{app}.app"), :io_lib.format(~c"~p.~n", [spec]))
    if manifest, do: write_manifest(root, manifest)
    Code.prepend_path(ebin)

    on_exit(fn ->
      Application.unload(app)
      Code.delete_path(ebin)
      Enum.each(modules, &unload/1)
    end)
  end

  defp write_manifest(root, manifest) do
    text = if is_binary(manifest), do: manifest, else: inspect(manifest, limit: :infinity)
    File.mkdir_p!(Path.join(root, "priv"))
    File.write!(Path.join(root, "priv/hob_plugin.exs"), text)
  end

  defp unload(module) do
    :code.purge(module)
    :code.delete(module)
    :code.purge(module)
  end
end
