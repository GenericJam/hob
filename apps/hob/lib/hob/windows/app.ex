defmodule Hob.Windows.App do
  @moduledoc false
  # What `use Hob.Windows` makes: a module that says who the app is, and starts its windows.

  alias Hob.Application.Identity
  alias Hob.Window.Options

  @enforce_keys [:module, :otp_app, :name]
  defstruct [:module, :otp_app, :name, :id, :icon]

  @type t :: %__MODULE__{
          module: module(),
          otp_app: atom(),
          name: String.t(),
          id: String.t() | nil,
          icon: Hob.Application.Icon.t() | nil
        }

  # The module itself says these.
  @said_by_the_module [:name, :app, :app_name, :tasks_of]

  @doc "Checks what follows `use Hob.Windows` in `module`."
  @spec new!(module(), term()) :: t()
  def new!(module, opts) do
    :ok = Options.check_names!(opts, [:otp_app, :name, :id, :icon])
    otp_app = opts[:otp_app]

    unless is_atom(otp_app) and otp_app != nil do
      raise ArgumentError,
            "use Hob.Windows needs the name of your app in mix.exs, as in " <>
              "use Hob.Windows, otp_app: :notes"
    end

    name = Keyword.get(opts, :name, shown_name(otp_app))
    id = opts[:id]
    # The name and the icon are checked without an id too.
    _valid = Identity.new!(id: id || example_id(otp_app), name: name, icon: opts[:icon])
    %__MODULE__{module: module, otp_app: otp_app, name: name, id: id, icon: opts[:icon]}
  end

  defp shown_name(otp_app) do
    otp_app |> Atom.to_string() |> String.split("_", trim: true) |> Enum.map_join(" ", &capital/1)
  end

  defp capital(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest

  @example "com.example."

  defp example_id(otp_app),
    do: @example <> (otp_app |> Atom.to_string() |> String.replace("_", "-"))

  @doc "Whether an ID is one from the docs, which no app may be shipped with."
  @spec example_id?(String.t()) :: boolean()
  def example_id?(id), do: String.starts_with?(id, @example)

  @doc "The app that `module` stands for, or `nil` if it doesn't `use Hob.Windows`."
  @spec of(module()) :: t() | nil
  def of(module) when is_atom(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :__hob_app__, 0),
      do: module.__hob_app__()
  end

  @doc "The line that gives the app an ID."
  @spec line_with_id(t()) :: String.t()
  def line_with_id(app) do
    name = if app.name == shown_name(app.otp_app), do: "", else: " name: #{inspect(app.name)},"

    "use Hob.Windows, otp_app: #{inspect(app.otp_app)},#{name} id: #{inspect(example_id(app.otp_app))}"
  end

  @doc "What to put instead of the example in an ID."
  @spec id_advice() :: String.t()
  def id_advice do
    "Put a domain of yours for com.example, backwards, or io.github.YOUR_NAME. And don't change the id " <>
      "once people have the app: the system would take it for another one"
  end

  @doc "The options to start the windows of `app` with: those given, and for the rest the app's config."
  @spec start_options!(t(), term()) :: keyword()
  def start_options!(app, opts) do
    config = Application.get_env(app.otp_app, app.module, [])

    for given <- [opts, config] do
      unless Keyword.keyword?(given),
        do: raise(ArgumentError, "the options of #{inspect(app.module)} must be a keyword list")

      with [name | _] <- Enum.filter(@said_by_the_module, &Keyword.has_key?(given, &1)) do
        raise ArgumentError,
              "#{inspect(app.module)} takes no option #{inspect(name)}: its windows run under the " <>
                "module's name, and the app's own name follows use Hob.Windows"
      end
    end

    [native: Hob.Native.GPUI]
    |> Keyword.merge(config)
    |> Keyword.merge(opts)
    # The tasks that outlive their window are the module's, so the next process after a crash knows them.
    |> Keyword.merge(name: app.module, app: app.module, tasks_of: app.module)
  end

  @doc false
  defmacro define(opts), do: [who(opts), start(), opening(), the_others()]

  defp who(opts) do
    quote do
      @hob_app Hob.Windows.App.new!(__MODULE__, unquote(opts))

      @doc false
      def __hob_app__, do: @hob_app

      if @hob_app.id do
        @doc "Who the app is, for the system and for hob's mix tasks."
        @spec identity() :: Hob.Application.Identity.t()
        def identity,
          do: Hob.Application.Identity.new!(Map.take(@hob_app, [:id, :name, :icon]))
      end
    end
  end

  defp start do
    quote do
      @doc "For a supervisor, as in `children = [{#{inspect(__MODULE__)}, open: [...]}]`."
      @spec child_spec(keyword()) :: Supervisor.child_spec()
      def child_spec(opts) do
        spec = Hob.Windows.child_spec(Hob.Windows.App.start_options!(@hob_app, opts))
        # Not with the options of the config, which may have changed by a restart.
        %{spec | id: __MODULE__, start: {__MODULE__, :start_link, [opts]}}
      end

      @doc "Starts the app's windows. The options are those of `Hob.Windows.start_link/1`."
      @spec start_link(keyword()) :: GenServer.on_start()
      def start_link(opts \\ []),
        do: Hob.Windows.start_link(Hob.Windows.App.start_options!(@hob_app, opts))
    end
  end

  defp opening do
    quote do
      @doc "See `Hob.Windows.open/5`."
      @spec open(Hob.Socket.window_name(), module(), map(), keyword()) ::
              {:ok, Hob.Native.window_id(), pid()} | {:error, term()}
      def open(name, module, args \\ %{}, opts \\ []),
        do: Hob.Windows.open(__MODULE__, name, module, args, opts)

      @doc "See `Hob.Windows.focus/2`."
      @spec focus(Hob.Windows.target()) :: :ok | {:error, :not_found}
      def focus(target), do: Hob.Windows.focus(__MODULE__, target)

      @doc "See `Hob.Windows.close/3`."
      @spec close(Hob.Windows.target(), keyword()) ::
              :ok | {:error, :refused | :not_found | :timeout | :own_window}
      def close(target, opts \\ []), do: Hob.Windows.close(__MODULE__, target, opts)
    end
  end

  defp the_others do
    quote do
      @doc "See `Hob.Windows.whereis/2`."
      @spec whereis(Hob.Windows.target()) :: pid() | nil
      def whereis(target), do: Hob.Windows.whereis(__MODULE__, target)

      @doc "See `Hob.Windows.list/2`."
      @spec list(keyword()) :: [Hob.Windows.window_info()]
      def list(opts \\ []), do: Hob.Windows.list(__MODULE__, opts)

      @doc "See `Hob.Windows.set_ui_scale/2`."
      @spec set_ui_scale(number() | :system) :: :ok | {:error, term()}
      def set_ui_scale(scale), do: Hob.Windows.set_ui_scale(__MODULE__, scale)

      @doc "See `Hob.Windows.set_appearance/2`."
      @spec set_appearance(:system | :light | :dark) :: :ok | {:error, term()}
      def set_appearance(appearance), do: Hob.Windows.set_appearance(__MODULE__, appearance)

      @doc "See `Hob.Windows.appearance/1`."
      @spec appearance() :: %{
              chosen: :system | :light | :dark,
              drawn: :light | :dark | nil
            }
      def appearance, do: Hob.Windows.appearance(__MODULE__)

      @doc "See `Hob.Windows.reopen/1`."
      @spec reopen() :: :ok
      def reopen, do: Hob.Windows.reopen(__MODULE__)

      @doc "See `Hob.Windows.quit/1`."
      @spec quit() :: :ok
      def quit, do: Hob.Windows.quit(__MODULE__)
    end
  end
end
