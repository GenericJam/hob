defmodule Hob.Plugin.Manifest do
  @moduledoc """
  Reads a plugin's `priv/hob_plugin.exs`: one map of plain data, described in the guide
  [Plugins](plugins.md).

  The file looks like Elixir, but nothing in it is run. It is parsed, and anything that isn't a
  literal (a call, a variable, an interpolated string) is reported as a problem.

  The only atoms a manifest can hold are the format's own words, the name of the application it
  belongs to, and that application's modules. Any other name stays text and is reported. So a
  file can't fill the atom table, and it can't name `System` or another plugin's module as
  something for hob to call. (Elixir's parser itself makes the atoms for one-letter sigils such
  as `~q`: 52 at most.)
  """

  alias Hob.Plugin.Packaging

  defmodule Unreadable do
    @moduledoc false
    # Stands in a manifest for what can't be data, so that every problem is found in one pass.
    # `as` is how a problem shows it.
    defstruct [:as]
  end

  @path "priv/hob_plugin.exs"

  # Control characters, some of which act on a terminal, and the marks that change the direction
  # of text, which can make a name or a path look like another one.
  defguardp is_hidden(char)
            when char in 0..0x1F or char in 0x7F..0x9F or char in 0x202A..0x202E or
                   char in 0x2066..0x2069

  @info_plist {:optional, {:texts_by_key, :info_plist}, %{}}
  @entitlements {:optional, {:texts_by_key, :entitlements}, %{}}
  @modules {:optional, {:list, :module}, []}
  @words {:optional, {:list, :word}, []}
  @paths {:optional, {:list, :path}, []}

  @macos [info_plist: @info_plist, entitlements: @entitlements, libraries: @paths]
  @windows [capabilities: @words, restricted_capabilities: @words, libraries: @paths]
  @linux [debian_packages: @words, libraries: @paths]

  @packaging [
    macos: {:optional, {:map, @macos}, %{}},
    windows: {:optional, {:map, @windows}, %{}},
    linux: {:optional, {:map, @linux}, %{}}
  ]

  # {:required, type} or {:optional, type, default}. Problems are listed in this order.
  @format {:map,
           [
             plugin_spec_version: {:required, {:one_of, [1]}},
             name: {:required, :app},
             kind: {:required, {:one_of, [:elixir, :service, :surface]}},
             description: {:required, :text},
             selftest: {:optional, :module, nil},
             nifs: @modules,
             surfaces:
               {:optional,
                {:list, {:map, [name: {:required, :word}, module: {:required, :module}]}}, []},
             on_start: {:optional, :module, nil},
             supervised: @modules,
             packaging: {:optional, {:map, @packaging}, %{}}
           ]}

  @typedoc "A valid manifest, with every optional field filled in."
  @type t :: %{
          plugin_spec_version: 1,
          name: atom(),
          kind: :elixir | :service | :surface,
          description: String.t(),
          selftest: module() | nil,
          nifs: [module()],
          surfaces: [%{name: String.t(), module: module()}],
          on_start: module() | nil,
          supervised: [module()],
          packaging: %{
            macos: %{info_plist: map(), entitlements: map(), libraries: [String.t()]},
            windows: %{
              capabilities: [String.t()],
              restricted_capabilities: [String.t()],
              libraries: [String.t()]
            },
            linux: %{debian_packages: [String.t()], libraries: [String.t()]}
          }
        }

  @typedoc "Everything wrong with a manifest, one sentence each."
  @type problems :: [String.t(), ...]

  @doc "Reads the manifest that the application `app` ships. Doesn't start `app` or load its code."
  @spec read(atom()) :: {:ok, t()} | {:error, problems()}
  def read(app) when is_atom(app) do
    with :ok <- load_application(app),
         {:ok, directory} <- directory(app),
         {:ok, text} <- read_file(Path.join(directory, @path)) do
      parse(text, app, Application.spec(app, :modules))
    end
  end

  @doc """
  Parses and checks the text of a manifest that belongs to `app`, whose modules are `modules`.

  `modules` can be `nil`, which is what `Application.spec/2` has for an application that isn't
  loaded: such a manifest can't name any.
  """
  @spec parse(binary(), atom(), [module()] | nil) :: {:ok, t()} | {:error, problems()}
  def parse(text, app, nil), do: parse(text, app, [])

  def parse(text, app, modules) when is_binary(text) and is_list(modules) do
    with {:ok, quoted} <- quote_text(text) do
      names = Map.new([app | modules] ++ words(@format), &{Atom.to_string(&1), &1})
      quoted |> to_data(names) |> validate(app, modules)
    end
  end

  @doc "Checks a manifest that is already a term, and fills in the optional fields it left out."
  @spec validate(term(), atom(), [module()]) :: {:ok, t()} | {:error, problems()}
  def validate(term, app, modules) do
    case problems(@format, term, "", {app, modules}) ++ kind_problems(term) do
      [] -> {:ok, fill(@format, term)}
      problems -> {:error, Enum.map(problems, &visible/1)}
    end
  end

  defp load_application(app) do
    case Application.load(app) do
      :ok ->
        :ok

      {:error, {:already_loaded, ^app}} ->
        :ok

      {:error, {~c"no such file or directory", _file}} ->
        {:error, ["isn't installed: is it in deps?"]}

      {:error, reason} ->
        {:error, ["can't load the application: #{inspect(reason)}"]}
    end
  end

  defp directory(app) do
    case :code.lib_dir(app) do
      {:error, :bad_name} -> {:error, ["its directory has another name than the application"]}
      directory -> {:ok, directory}
    end
  end

  defp read_file(path) do
    case File.read(path) do
      {:ok, text} -> {:ok, text}
      {:error, reason} -> {:error, ["can't read #{path}: #{:file.format_error(reason)}"]}
    end
  end

  # -- Text to data --

  # With this encoder the parser makes no atoms: every name in the text comes back as
  # {:name, text, line}, which to_data/2 looks up.
  defp quote_text(text) do
    encoder = fn name, meta -> {:ok, {:name, name, meta[:line]}} end

    if String.valid?(text) do
      case Code.string_to_quoted(text, static_atoms_encoder: encoder, emit_warnings: false) do
        {:ok, quoted} -> {:ok, quoted}
        {:error, {meta, message, token}} -> {:error, [syntax_error(meta, message, token)]}
      end
    else
      {:error, ["the file isn't UTF-8 text"]}
    end
  rescue
    # For some mistakes (`kind:true`, a missing comma) the parser builds its message from the
    # name, and fails because it isn't the atom it expects. The failed call has the name and line.
    ArgumentError -> {:error, [misplaced_name(__STACKTRACE__)]}
  end

  defp misplaced_name([{_module, _function, [{:name, name, line}], _location} | _callers]),
    do: "line #{line}: syntax error at #{visible(name)}"

  defp misplaced_name(_stacktrace), do: "the file isn't valid Elixir syntax"

  defp syntax_error(meta, message, token) do
    text =
      if is_tuple(message),
        do: Enum.join(Tuple.to_list(message), found(token)),
        else: "#{message}#{found(token)}"

    # Some of the parser's messages have examples on lines of their own.
    "line #{meta[:line]}: #{text |> String.split() |> Enum.join(" ") |> visible()}"
  end

  # The parser prints what it found as its own tuples, with names as the encoder above made them.
  defp found("{atom," <> _rest = token), do: name_in(token, ":")
  defp found("{name," <> _rest = token), do: name_in(token, "")
  defp found("{sigil," <> _rest), do: "a sigil"
  defp found("{bin_heredoc," <> _rest), do: "text in quotes"
  defp found("[<<" <> _rest), do: "text in quotes"
  defp found("[{{" <> _rest), do: "text in quotes"
  defp found(token), do: token

  # Erlang writes the name as <<"abc">>, <<"é"/utf8>> or, for other alphabets, as <<208,186>>, and
  # breaks a long one over several lines.
  defp name_in(token, before) do
    case Regex.run(~r/\{name,<<(?:"(.*?)"(?:\/utf8)?|([\d,]+))>>,\d+\}/su, token) do
      [_all, name] -> before <> name
      [_all, "", bytes] -> before <> from_bytes(bytes)
      nil -> "a long name"
    end
  end

  defp from_bytes(bytes),
    do: bytes |> String.split(",") |> Enum.map_join(&<<String.to_integer(&1)>>)

  # Problems quote the file, and are read in a terminal.
  defp visible(text) do
    for <<char::utf8 <- text>>, into: "" do
      if is_hidden(char) or not String.printable?(<<char::utf8>>),
        do: "\\u{#{Integer.to_string(char, 16)}}",
        else: <<char::utf8>>
    end
  end

  defp to_data({:name, name, line}, names) when is_binary(name) and is_integer(line) do
    Map.get(names, name, %Unreadable{as: ":" <> name})
  end

  defp to_data({:__aliases__, meta, parts}, names) do
    if Enum.all?(parts, &match?({:name, _name, _line}, &1)) do
      name = Enum.map_join(parts, ".", &elem(&1, 1))
      Map.get(names, "Elixir." <> name, %Unreadable{as: name})
    else
      code(meta)
    end
  end

  defp to_data({:%{}, meta, pairs}, names) do
    if Enum.all?(pairs, &match?({_key, _value}, &1)) do
      pairs
      |> Enum.map(&to_data(&1, names))
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn
        {key, [value]} -> {key, value}
        {key, _several} -> {key, %Unreadable{as: "two values"}}
      end)
    else
      code(meta)
    end
  end

  defp to_data({:{}, _meta, items}, names), do: items |> to_data(names) |> List.to_tuple()
  defp to_data({:-, _meta, [number]}, _names) when is_number(number), do: -number
  defp to_data({:__block__, _meta, []}, _names), do: %Unreadable{as: "nothing"}
  defp to_data({:__block__, _meta, _several}, _names), do: %Unreadable{as: "several expressions"}
  defp to_data({_form, meta, _args}, _names), do: code(meta)
  defp to_data({left, right}, names), do: {to_data(left, names), to_data(right, names)}
  defp to_data(list, names) when is_list(list), do: Enum.map(list, &to_data(&1, names))
  defp to_data(literal, _names), do: literal

  defp code(meta) do
    %Unreadable{as: "code on line #{meta[:line]}; a manifest is data, and nothing in it is run"}
  end

  defp words({:map, fields}) do
    Enum.flat_map(fields, fn {key, field} -> [key | words(elem(field, 1))] end)
  end

  defp words({:list, type}), do: words(type)
  defp words({:one_of, values}), do: Enum.filter(values, &is_atom/1)
  defp words(_type), do: []

  # -- Checking --

  defp problems({:map, fields}, value, at, own) when is_map(value) and not is_struct(value) do
    unknown =
      for key <- Map.keys(value), not List.keymember?(fields, key, 0), do: unknown_key(key, at)

    known =
      Enum.flat_map(fields, fn {key, field} ->
        case {value, field} do
          {%{^key => default}, {:optional, _type, default}} -> []
          {%{^key => given}, _field} -> problems(elem(field, 1), given, join(at, key), own)
          {_value, {:required, _type}} -> ["#{join(at, key)} is missing"]
          {_value, {:optional, _type, _default}} -> []
        end
      end)

    Enum.sort(unknown) ++ known
  end

  defp problems({:list, type}, [_ | _] = value, at, own) do
    if List.improper?(value) do
      ["#{at} must be a list, got an improper one"]
    else
      value
      |> Enum.with_index(1)
      |> Enum.flat_map(fn {item, n} -> problems(type, item, "#{at}, item #{n}", own) end)
    end
  end

  defp problems({:texts_by_key, field}, value, at, own)
       when is_map(value) and not is_struct(value) do
    value
    |> Enum.flat_map(fn {key, given} ->
      if line?(key) do
        problems(value_type(field, key), given, join(at, key), own)
      else
        ["#{at} has the key #{show(key)}; keys must be text in quotes, on one line"]
      end
    end)
    |> Enum.sort()
  end

  defp problems(type, value, at, {app, modules}) do
    if ok?(type, value, app, modules) do
      []
    else
      subject = if at == "", do: "the manifest", else: at
      ["#{subject} must be #{wanted(type, app)}, got #{show(value)}"]
    end
  end

  defp value_type(field, key),
    do: if(Packaging.usage_description?(field, key), do: :text, else: :plist_value)

  defp ok?({:one_of, values}, value, _app, _modules), do: value in values
  defp ok?({:list, _type}, value, _app, _modules), do: value == []
  defp ok?(:app, value, app, _modules), do: value == app
  defp ok?(:module, value, _app, modules), do: is_atom(value) and value in modules
  defp ok?(:text, value, _app, _modules), do: text?(value)
  defp ok?(:word, value, _app, _modules), do: line?(value) and not (value =~ ~r/\s/u)
  defp ok?(:path, value, _app, _modules), do: line?(value) and inside?(value)

  defp ok?(:plist_value, value, _app, _modules) do
    is_boolean(value) or is_number(value) or text?(value) or
      (is_list(value) and not List.improper?(value) and Enum.all?(value, &text?/1))
  end

  defp ok?(_map_type, _value, _app, _modules), do: false

  defp wanted({:one_of, values}, _app), do: Enum.map_join(values, " or ", &inspect/1)
  defp wanted({:list, _type}, _app), do: "a list"
  defp wanted(:app, app), do: "#{inspect(app)}, the application that ships it"
  defp wanted(:module, app), do: "a module of #{inspect(app)}"
  defp wanted(:text, _app), do: "text"
  defp wanted(:word, _app), do: "text without spaces"
  defp wanted(:path, _app), do: "a path inside the plugin, such as \"priv/native/libx.so\""
  defp wanted(:plist_value, _app), do: "text, a number, true, false or a list of texts"
  defp wanted(_map_type, _app), do: "a map"

  defp kind_problems(%{kind: kind} = manifest) do
    has_nifs? = Map.get(manifest, :nifs, []) != []
    has_surfaces? = Map.get(manifest, :surfaces, []) != []

    case kind do
      :elixir when has_nifs? or has_surfaces? ->
        ["a plugin of kind :elixir has no nifs or surfaces; make it a :service or a :surface"]

      :service when has_surfaces? ->
        ["a plugin of kind :service has no surfaces; make it a :surface"]

      :service when not has_nifs? ->
        ["a plugin of kind :service must list its NIF modules in nifs"]

      :surface when not has_surfaces? ->
        ["a plugin of kind :surface must list at least one of surfaces"]

      _other ->
        []
    end
  end

  defp kind_problems(_manifest), do: []

  # For a person to read, so it can have line breaks and tabs.
  defp text?(value) do
    is_binary(value) and String.printable?(value) and String.trim(value) != "" and
      no_hidden?(value, ~c"\n\t")
  end

  # A name or a path, which ends up in lists and commands.
  defp line?(value), do: text?(value) and no_hidden?(value, [])

  defp no_hidden?(text, allowed) do
    hidden = for <<char::utf8 <- text>>, is_hidden(char), char not in allowed, do: char
    hidden == []
  end

  # Looks at the text alone, and the same on every system: a manifest is checked where it is
  # written and where the app is packaged. A backslash and a colon mean something on Windows.
  defp inside?(path) do
    not (path =~ ~r/[\\:]/) and Enum.all?(String.split(path, "/"), &(&1 not in ["", ".", ".."]))
  end

  defp unknown_key(key, ""), do: "#{show(key)} isn't a field of a manifest"
  defp unknown_key(key, at), do: "#{show(key)} isn't a field of #{at}"

  defp join("", key), do: "#{key}"
  defp join(at, key), do: "#{at}.#{key}"

  defp show(%Unreadable{as: text}), do: text

  defp show(value) when is_map(value) and not is_struct(value), do: "a map"
  defp show([_ | _]), do: "a list"
  defp show(value) when is_tuple(value), do: "a tuple"
  defp show(value), do: inspect(value, printable_limit: 60)

  defp fill({:map, fields}, value) do
    Map.new(fields, fn
      {key, {:required, _type}} -> {key, Map.fetch!(value, key)}
      {key, {:optional, type, default}} -> {key, fill(type, Map.get(value, key, default))}
    end)
  end

  defp fill(_type, value), do: value
end
