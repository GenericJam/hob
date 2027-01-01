defmodule Hob.Icon do
  @moduledoc """
  Icons, by the names of [Lucide](https://lucide.dev/icons), or from the app's own SVG files.

      <.icon name="trash" class="size-4" />
      <.icon file="priv/icons/logo.svg" class="size-6" label="Acme" />

  An icon has the colour of the text around it, also under the pointer, in a disabled control and in
  the dark. `text-...` on the icon gives it another. Without a size it is 16 points, as with `size-4`.

  `import Hob.UI` brings `icon/1`. An app without hob's controls imports it from here.

  ## Names

  A name that stands in a template is looked up while the template is compiled, and the app carries
  only the icons it names. A name that isn't there is a compile error with the nearest one. Lucide's
  older names, such as `trash-2` and `home`, are good too.

  `name={@icon}` is known only as it is drawn. Such a name is looked up in the whole set, which is then
  read once and takes some 400 KB. One that isn't there raises in `render/1`.

  ## Files

  `file=` takes a path in the app's project, and the file is read while the template is compiled. The
  app needs it no more when it runs, and a change to it compiles the module again. An icon is drawn in
  one colour, from paths and the other plain shapes. A file with anything else, such as a gradient or a
  text, is a compile error that names it and its line.

  ## For screen readers

  An icon is decoration, and screen readers aren't told of it. Where it says something that no text
  beside it says, give it a `label`.
  """

  @behaviour Hob.Template.Control

  alias Hob.Element
  alias Hob.Icon.Heroicons
  alias Hob.Icon.SVG
  alias Hob.Template.Control

  @enforce_keys [:name, :drawing]
  defstruct [:name, :drawing]

  @typedoc "An icon that was looked up. `name` is as it was written, or the path of a file."
  @type t :: %__MODULE__{name: String.t(), drawing: String.t()}

  @set "priv/icons/lucide.etf"
  @tags "priv/icons/lucide-tags.etf"
  @most_hints 3

  @controls %{
    icon: %Control{
      attributes: [:id, :name, :file, :label],
      required: [[:name, :file]],
      inside: :none,
      icons: [:name],
      icon_files: [:file]
    }
  }

  @impl Control
  def __controls__, do: @controls

  @doc """
  Draws an icon: one of Lucide's by its `name`, or an SVG of the app's own by its `file`.

  `label` is what a screen reader says for it. Without one it is decoration. `class`, `style` and `id` are
  as on any element.
  """
  @spec icon(map()) :: Element.t()
  def icon(assigns) when is_map(assigns) do
    icon = given!(assigns)

    attrs =
      for {key, value} <- Map.take(assigns, [:id, :label, :class, :style]),
          value != nil,
          do: {key, value}

    unless is_nil(assigns[:label]) or is_binary(assigns[:label]),
      do:
        raise(
          ArgumentError,
          "the label of an icon is a text; it is #{Hob.ValueKind.name(assigns.label)}"
        )

    %Element{type: :ui_icon, attrs: [icon: icon.name, drawing: icon.drawing] ++ attrs}
  end

  defp given!(%{file: %__MODULE__{} = icon}), do: icon

  defp given!(%{file: file}) when file != nil,
    do:
      raise(
        ArgumentError,
        "file= of an icon stands in a ~HOB template, as file=\"priv/icons/logo.svg\""
      )

  defp given!(%{name: name}), do: get!(name)
  defp given!(_neither), do: raise(ArgumentError, "an icon needs a name")

  @doc "The version of Lucide whose icons these are."
  @spec version() :: String.t()
  def version, do: set().version

  @doc "Every name of Lucide, without the older ones."
  @spec names() :: [String.t()]
  def names, do: set().icons |> Map.keys() |> Enum.sort()

  @doc "The icon called `name`. Raises `ArgumentError` with the nearest names if there is none."
  @spec get!(String.t() | t()) :: t()
  def get!(%__MODULE__{} = icon), do: icon

  def get!(name) when is_binary(name) do
    case fetch(name) do
      {:ok, icon} -> icon
      {:error, message} -> raise ArgumentError, message
    end
  end

  def get!(other),
    do: raise(ArgumentError, "the name of an icon is a text; it is #{Hob.ValueKind.name(other)}")

  @doc "The icon called `name`, or a message with the nearest names."
  @spec fetch(String.t()) :: {:ok, t()} | {:error, String.t()}
  def fetch(name) when is_binary(name) do
    %{icons: icons, older: older} = set()

    case icons do
      %{^name => drawing} ->
        {:ok, %__MODULE__{name: name, drawing: drawing}}

      %{} when is_map_key(older, name) ->
        {:ok, %__MODULE__{name: name, drawing: icons[older[name]]}}

      _unknown ->
        {:error, unknown(name, icons, older)}
    end
  end

  @doc """
  An icon from an SVG file of the app's own, for what takes an `icon`:

      require Hob.Icon

      <.button id="home" label="Acme" icon={Hob.Icon.from_file("priv/icons/logo.svg")} />

  The file is read while the app is compiled, as with `file=`, so its path is written there as text.
  """
  defmacro from_file(path) do
    unless is_binary(path),
      do: raise(ArgumentError, "Hob.Icon.from_file/1 takes a path that stands there as text")

    case read_in(path, __CALLER__) do
      {:ok, icon} ->
        Macro.escape(icon)

      {:error, message} ->
        raise CompileError, file: __CALLER__.file, line: __CALLER__.line, description: message
    end
  end

  @doc false
  # Puts an icon that a control was given where the native side looks for it.
  @spec put_drawing(map()) :: map()
  def put_drawing(assigns) do
    case Map.drop(assigns, [:icon, :drawing]) do
      without when is_map_key(assigns, :icon) and assigns.icon != nil ->
        icon = get!(assigns.icon)
        Map.merge(without, %{icon: icon.name, drawing: icon.drawing})

      without ->
        without
    end
  end

  @doc false
  # While a module is compiled, which is done again when the file changes.
  @spec read_in(Path.t(), Macro.Env.t()) :: {:ok, t()} | {:error, String.t()}
  def read_in(path, %Macro.Env{module: module}) do
    if module != nil and Module.open?(module),
      do: Module.put_attribute(module, :external_resource, Path.expand(path))

    read(path)
  end

  @doc false
  @spec read(Path.t()) :: {:ok, t()} | {:error, String.t()}
  def read(path) do
    with {:ok, svg} <- File.read(path),
         {:ok, drawing} <- SVG.read(svg) do
      {:ok, %__MODULE__{name: path, drawing: drawing}}
    else
      {:error, {line, message}} -> {:error, "#{path}:#{line}: #{message}"}
      {:error, reason} -> {:error, "#{path}: #{:file.format_error(reason)} (from #{File.cwd!()})"}
    end
  end

  # The set is for names that are known only at run time, and for the compiler.
  defp set do
    with nil <- :persistent_term.get(__MODULE__, nil) do
      set = load(@set)
      :persistent_term.put(__MODULE__, set)
      set
    end
  end

  defp load(path),
    do: :hob |> Application.app_dir(path) |> File.read!() |> :erlang.binary_to_term([:safe])

  # ── Names that aren't there ───────────────────────────────────────────────

  # Lucide has no logos.
  @logos ~w(
    android angular aws bitbucket discord docker dribbble elixir facebook figma gitea github gitlab google
    instagram linkedin mastodon microsoft npm phoenix python react reddit rust slack spotify telegram tiktok
    twitch twitter ubuntu whatsapp windows youtube
  )
  # What people call an icon, and neither its name nor Lucide's words for it say.
  @meant %{
    "danger" => "triangle-alert",
    "error" => "circle-x",
    "failure" => "circle-x",
    "success" => "circle-check",
    "warning" => "triangle-alert"
  }
  # The sets that names are often written with.
  @sets ~r/\A(?:lucide|mdi|bi|tabler|ph|fa[srbl]?|material-symbols)[-:]/

  defp unknown("hero-" <> heroicon = name, icons, older) do
    plain = String.replace(heroicon, ~r/-(solid|outline|mini|micro)\z/, "")
    lucide = Heroicons.in_lucide(plain) || if(is_map_key(icons, plain), do: plain)
    hints = if lucide, do: [lucide], else: hints(plain, icons, older)
    "#{inspect(name)} is a name of Heroicons, and hob has the icons of Lucide#{instead(hints)}"
  end

  defp unknown(name, icons, older) do
    plain = String.replace(name, @sets, "")

    if plain in @logos,
      do:
        "there is no icon #{inspect(name)}: Lucide has no logos. Use an SVG of your own, " <>
          ~s(<.icon file="priv/icons/#{plain}.svg" />),
      else: "there is no icon #{inspect(name)}#{instead(hints(plain, icons, older))}"
  end

  defp instead([]), do: "; the names are at https://lucide.dev/icons"
  defp instead(hints), do: "; did you mean #{Enum.map_join(hints, " or ", &inspect/1)}?"

  # `Trash2` and `trash_2`, then what Lucide says an icon is for, then the spelling.
  defp hints(name, icons, older) do
    plain =
      name
      |> Macro.underscore()
      |> String.replace(~r/[_\s]+/, "-")
      |> String.replace(~r/(?<=[a-z])(?=\d)/, "-")

    cond do
      is_map_key(icons, plain) or is_map_key(older, plain) -> [plain]
      meant = @meant[plain] -> [meant]
      true -> by_tag(plain) ++ List.wrap(nearest(plain, icons, older))
    end
  end

  defp by_tag(word) do
    for({name, tags} <- load(@tags), word in tags, do: name)
    |> Enum.sort_by(&{String.length(&1), &1})
    |> Enum.take(@most_hints)
  end

  defp nearest(name, icons, older),
    do: Hob.Nearest.find(name, Map.keys(icons) ++ Map.keys(older))
end
