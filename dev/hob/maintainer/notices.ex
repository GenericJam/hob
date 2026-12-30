defmodule Hob.Maintainer.Notices do
  @moduledoc """
  `THIRD_PARTY_NOTICES.md`: what is in the native library and the packages an app ships,
  under which licence, with the texts those licences ask to pass on.

  Making the file needs Cargo and the source of every crate. Checking it needs neither: its
  last line has digests of its contents and of everything it was made from.
  """

  alias Hob.Maintainer.{Command, NativeWorkspace, Paths}
  alias Hob.Maintainer.Notices.{ByHand, License}

  @file_name "apps/hob_native/priv/THIRD_PARTY_NOTICES.md"
  @targets ["x86_64-unknown-linux-gnu", "aarch64-apple-darwin", "x86_64-pc-windows-msvc"]
  # Features only add dependencies, so this build has what each of the published ones has.
  @features "gpui-component-host,inspect"
  @apps [:hob, :hob_components, :hob_native]

  # The crates of this repository. ztracing is hob's own few lines in place of Zed's crate.
  @own_crates ~w(hob_nif hob_core hob_components ztracing)
  @changed %{
    "gpui" => "https://github.com/zed-industries/zed",
    "gpui_linux" => "https://github.com/zed-industries/zed",
    "gpui_wgpu" => "https://github.com/zed-industries/zed",
    "gpui-component" => "https://github.com/longbridge/gpui-component",
    "taffy" => "https://crates.io/crates/taffy"
  }

  # Listed by Rust without a text. They are for Intel SGX enclaves and VEX robots.
  @std_left_out ~w(fortanix-sgx-abi vex-sdk)
  # cosmic-text has fonts for its tests and pictures; its code doesn't include them.
  @fonts_left_out ["cosmic-text 0.19.0"]

  @licence_name ~r/^(licen[sc]e|unlicense|copying|copyright|notice|patents?$|third.?party)/i
  @font_name ~r/\.(ttf|otf|ttc|woff2?)$/i
  @source_files ~w(.rs .c .h .xml)
  @tests ~r{(^|/)([\w-]*tests?|examples?|benches)/}

  @inputs [
    "LICENSE",
    "Cargo.lock",
    "Cargo.toml",
    "rust-toolchain.toml",
    "apps/*/native/Cargo.toml",
    "apps/hob_native/native/compat/*/Cargo.toml",
    # Read for `by_hand.ex`; the other files it reads have the version of their crate.
    "apps/hob_native/native/compat/gpui_linux/src/linux/x11/clipboard.rs",
    "dev/hob/maintainer/notices.ex",
    "dev/hob/maintainer/notices/*.ex",
    "dev/hob/maintainer/notices/texts/*"
  ]
  @last_line ~r/\A(.*)<!-- contents ([0-9a-f]{64}) made from ([0-9a-f]{64}) -->\n\z/s

  @type package :: %{
          name: String.t(),
          version: String.t(),
          license: String.t() | nil,
          source: String.t(),
          dir: Path.t() | nil,
          texts: [String.t()]
        }

  @doc "Where the file is: in `priv`, so that the release of an app carries it."
  @spec path() :: Path.t()
  def path, do: Path.join(Paths.root(), @file_name)

  @doc "Makes the file's contents. Fetches the sources of crates that aren't there yet."
  @spec generate!() :: String.t()
  def generate! do
    {changed, crates} = Enum.split_with(crates!(), &Map.has_key?(@changed, &1.name))
    check_decisions!(changed ++ crates)

    [
      {"Changed copies",
       "Copies of these crates are in `apps/hob_native/native/compat` of hob's repository. " <>
         "Each file changed there says so in a `HOB PATCH` comment.", changed},
      {"Crates", "In the library as their authors published them.", crates},
      {"Rust's standard library", "Rust's own list, which covers more systems than hob does.",
       standard_library!()},
      {"Elixir packages",
       "In the versions hob is tested with; the app's own are in its `mix.lock`. " <>
         "`file_system`, `req` and what `req` needs are there only when the app uses them.",
       elixir_packages()},
      {"In hob's Elixir code", "The colours that classes such as `bg-blue-500` name.",
       [tailwind()]}
    ]
    |> resolve_all!()
    |> render()
    |> seal(inputs())
  end

  @doc "Says what is wrong with the file's contents, given today's `inputs/0`; nil if nothing."
  @spec problem(String.t(), String.t()) :: String.t() | nil
  def problem(contents, inputs) do
    case Regex.run(@last_line, contents, capture: :all_but_first) do
      [body, sealed, made_from] ->
        cond do
          digest(body) != sealed -> "was edited after it was made"
          made_from != inputs -> "is out of date: something it is made from has changed"
          true -> nil
        end

      nil ->
        "doesn't end with its digests"
    end
  end

  @doc "Adds the last line."
  @spec seal(String.t(), String.t()) :: String.t()
  def seal(body, inputs), do: "#{body}<!-- contents #{digest(body)} made from #{inputs} -->\n"

  @doc "A digest of everything the file is made from: files in `root` and versions of packages."
  @spec inputs(Path.t()) :: String.t()
  def inputs(root \\ Paths.root()) do
    files = Enum.flat_map(@inputs, &(root |> Path.join(&1) |> Path.wildcard()))
    copies = root |> Path.join("apps/hob_native/native/compat/*") |> Path.wildcard()

    files =
      for file <- files ++ Enum.flat_map(copies, &licence_files/1),
          do: [Path.relative_to(file, root), 0, without_own_version(File.read!(file)), 0]

    packages =
      for %{name: name, version: version} <- [tailwind() | elixir_packages()],
          do: [name, 0, version, 0]

    digest([files, packages])
  end

  @doc """
  Works out which licence a package is used under and which texts go with it.

  `apache` is the text of Apache-2.0, for packages that come without one.
  """
  @spec resolve(package(), [ByHand.decision()], String.t()) :: {:ok, map()} | {:error, String.t()}
  def resolve(package, decisions, apache) do
    decisions = Enum.filter(decisions, &(label(package) in &1.for))
    license = package.license || Enum.find_value(decisions, & &1.license)

    files = Enum.flat_map(decisions, & &1.texts)
    by_hand = Enum.flat_map(files, &decided_texts(&1, package.dir))

    with {:ok, used_under, texts} <- License.choose(license, package.texts ++ by_hand, apache),
         nil <- Enum.find(texts, &(License.gnu?(&1) and &1 not in by_hand)) do
      texts = Enum.uniq_by(texts, &License.squeeze/1)
      {:ok, Map.merge(package, %{license: license, used_under: used_under, texts: texts})}
    else
      {:error, reason} -> {:error, "#{label(package)}: #{reason}"}
      _gnu_text -> {:error, "#{label(package)}: contains the text of a GNU licence"}
    end
  end

  @doc "The licence texts and notices in a package's folder, without those of its tests."
  @spec texts_in(Path.t()) :: [String.t()]
  def texts_in(dir), do: dir |> licence_files() |> Enum.map(&read_text/1)

  defp licence_files(dir) do
    for file <- files(dir),
        Path.basename(file) =~ @licence_name and Path.extname(file) not in @source_files,
        do: file
  end

  # `cargo metadata` lists what any feature of the workspace turns on, tests' included: some 60
  # crates more than are built. `cargo tree` resolves the features as a build does.
  defp crates! do
    packages = NativeWorkspace.metadata!().packages
    by_name = Map.new(packages, &{"#{&1.name} v#{&1.version}", &1})

    @targets
    |> Enum.flat_map(&tree/1)
    |> Enum.map(fn line -> line |> String.split() |> Enum.take(2) |> Enum.join(" ") end)
    |> Enum.uniq()
    |> Enum.map(&Map.fetch!(by_name, &1))
    |> Enum.sort_by(&{&1.name, &1.version})
    |> Enum.map(&Map.put(&1, :dir, no_fonts!(Path.dirname(&1.manifest_path), label(&1))))
    |> Enum.reject(&(&1.name in @own_crates))
    |> Enum.map(fn crate ->
      source = source(crate, packages)
      package({crate.name, crate.version}, crate.license, source, crate_texts(crate), crate.dir)
    end)
  end

  defp tree(target) do
    (~w(tree --package hob_nif --edges normal --prefix none --format {p} --no-default-features) ++
       ["--features", @features, "--target", target])
    |> NativeWorkspace.output!()
    |> String.split("\n", trim: true)
  end

  # The file says that there is no font, so one that turns up has to be looked at.
  defp no_fonts!(dir, label) do
    if label not in @fonts_left_out and Enum.any?(files(dir), &(&1 =~ @font_name)),
      do: Mix.raise("#{label} has fonts: are they in the library, and whose are they?")

    dir
  end

  # A crate from a Git repository can have its licence at the top of the repository.
  defp crate_texts(%{source: "git+" <> _url, dir: dir}) do
    Enum.find_value([dir, Path.join(dir, ".."), Path.join(dir, "../..")], [], fn folder ->
      if licence_at_top?(folder), do: texts_in(folder)
    end)
  end

  defp crate_texts(crate), do: texts_in(crate.dir)

  defp licence_at_top?(folder), do: folder |> File.ls!() |> Enum.any?(&(&1 =~ @licence_name))

  defp source(%{source: "registry+" <> _index} = crate, _packages),
    do: "https://crates.io/crates/#{crate.name}/#{crate.version}"

  defp source(%{source: "git+" <> url}, _packages) do
    [repository, commit] = String.split(url, "#")
    [repository | _query] = String.split(repository, "?", parts: 2)
    "#{repository} at #{String.slice(commit, 0, 12)}"
  end

  # Our copies come from the commit the other crates of the same repository are at.
  defp source(%{source: nil, name: name, version: version}, packages) do
    repository = Map.fetch!(@changed, name)
    sibling = Enum.find(packages, &String.starts_with?(&1.source || "", "git+" <> repository))
    if sibling, do: source(sibling, packages), else: "#{repository}/#{version}"
  end

  # A decision about a version that is no longer built needs another look.
  defp check_decisions!(crates) do
    decided = Enum.flat_map(ByHand.all(), & &1.for) ++ @fonts_left_out

    case decided -- Enum.map(crates, &label/1) do
      [] -> :ok
      gone -> Mix.raise("decided by hand, but not built any more: #{Enum.join(gone, ", ")}")
    end
  end

  # Only the compiler's own list says what is in its standard library.
  defp standard_library! do
    [_all, version] = Regex.run(~r/channel = "(.+)"/, read_root("rust-toolchain.toml"))
    # In the root, where rust-toolchain.toml chooses the toolchain.
    sysroot =
      "rustc"
      |> Command.output!(["--print", "sysroot"])
      |> String.split("\n", trim: true)
      |> List.last()

    unless Path.basename(sysroot) =~ version,
      do: Mix.raise("rustc is #{sysroot}, not the #{version} of rust-toolchain.toml")

    doc = Path.join(sysroot, "share/doc/rust")

    [_head | crates] =
      doc |> Path.join("COPYRIGHT-library.html") |> read_text() |> String.split("<h3>📦 ")

    texts =
      for id <- ~w(Apache-2.0 LLVM-exception Unicode-3.0),
          do: read_text(Path.join(doc, "licenses/#{id}.txt"))

    source = "https://github.com/rust-lang/rust"
    std = package({"The Rust Standard Library", version}, "Apache-2.0 OR MIT", source, texts)

    [std | crates |> Enum.map(&std_crate/1) |> Enum.reject(&(&1.name in @std_left_out))]
  end

  defp std_crate(html) do
    [_all, name, version] = Regex.run(~r/\A(.+?)-(\d.*?)<\/h3>/, html)
    [_all, license] = Regex.run(~r/<b>License:<\/b> (.*?)<\/p>/, html)
    texts = for [_all, text] <- Regex.scan(~r/<pre>(.*?)<\/pre>/s, html), do: unescape(text)

    package({name, version}, license, "https://crates.io/crates/#{name}/#{version}", texts)
  end

  defp unescape(html) do
    named = %{"amp" => "&", "lt" => "<", "gt" => ">", "quot" => "\""}

    Regex.replace(~r/&(?:#(\d+)|(\w+));/, html, fn
      _all, "", name -> Map.fetch!(named, name)
      _all, code, _name -> <<String.to_integer(code)::utf8>>
    end)
  end

  defp elixir_packages do
    for app <- @apps |> Enum.flat_map(&spec(&1, :applications)) |> needed([]) |> Enum.sort() do
      dir = app |> dep_dir() |> no_fonts!(app)
      {:ok, metadata} = :file.consult(Path.join(dir, "hex_metadata.config"))
      {_key, licenses} = List.keyfind(metadata, "licenses", 0)
      version = to_string(spec(app, :vsn))
      source = "https://hex.pm/packages/#{app}/#{version}"
      package({"#{app}", version}, Enum.join(licenses, " AND "), source, texts_in(dir), dir)
    end
  end

  # Everything in `deps/` that the applications need, and what those need.
  defp needed([], seen), do: seen

  defp needed([app | rest], seen) do
    if app in seen or not File.dir?(dep_dir(app)) do
      needed(rest, seen)
    else
      required = spec(app, :applications) -- spec(app, :optional_applications)
      needed(required ++ rest, [app | seen])
    end
  end

  defp dep_dir(app), do: Path.join([Paths.root(), "deps", Atom.to_string(app)])

  defp spec(app, key) do
    _loaded_already = Application.load(app)
    Application.spec(app, key) || Mix.raise("#{app} isn't compiled")
  end

  defp tailwind do
    source = "https://github.com/tailwindlabs/tailwindcss"
    version = Hob.Tailwind.Palette.tailwind_version()
    package({"Tailwind CSS", version}, "MIT", source, [our_text("tailwindcss.txt")])
  end

  defp package({name, version}, license, source, texts, dir \\ nil),
    do: %{name: name, version: version, license: license, source: source, texts: texts, dir: dir}

  defp decided_texts("ours:" <> name, _dir), do: [our_text(name)]

  defp decided_texts(pattern, dir) do
    files = dir |> Path.join(pattern) |> Path.wildcard()

    case Enum.flat_map(files, &(&1 |> read_text() |> copyrights(Path.extname(&1)))) do
      [] -> Mix.raise("#{dir} has no copyright in #{pattern}")
      texts -> texts
    end
  end

  defp our_text(name), do: read_root("dev/hob/maintainer/notices/texts/#{name}")

  # In source files, the comments with a copyright, without their comment signs.
  defp copyrights(text, extension) when extension in @source_files do
    for [comment] <- Regex.scan(~r/<copyright>.*?<\/copyright>|\/\*.*?\*\//s, text),
        comment =~ ~r/copyright/i do
      String.replace(comment, ~r/^\s*(<\/?copyright>|<!\[CDATA\[|\]\]>|\/?\*+\/?)+/m, "")
      |> String.replace(~r/\*+\/|<\/copyright>/, "")
    end
  end

  defp copyrights(text, _extension), do: [text]

  # A release changes hob's own version and nothing in the notices.
  defp without_own_version(text),
    do: String.replace(text, ~r/(name = "hob_(?:nif|core|components)"\nversion = )".*"/, "\\1")

  defp files(dir) do
    for file <- Path.wildcard(Path.join(dir, "**/*")),
        not (Path.relative_to(file, dir) =~ @tests),
        File.regular?(file),
        do: file
  end

  defp read_root(name), do: Paths.root() |> Path.join(name) |> read_text()

  defp read_text(file) do
    text = File.read!(file)
    if String.valid?(text), do: text, else: :unicode.characters_to_binary(text, :latin1)
  end

  defp resolve_all!(sections) do
    apache = read_root("apps/hob_native/native/compat/gpui/LICENSE-APACHE")

    sections =
      for {title, intro, packages} <- sections,
          do: {title, intro, Enum.map(packages, &resolve(&1, ByHand.all(), apache))}

    case for {_title, _intro, results} <- sections, {:error, reason} <- results, do: reason do
      [] -> for {title, intro, results} <- sections, do: {title, intro, Keyword.values(results)}
      reasons -> Mix.raise(Enum.join(["licences to look at:" | reasons], "\n  "))
    end
  end

  defp render(sections) do
    texts =
      for {_title, _intro, packages} <- sections, package <- packages, text <- package.texts do
        {text_id(text), text, label(package)}
      end

    """
    # Third-party notices

    An app made with hob ships hob and the work of the people named here: in hob's native library
    for Linux (x86-64), macOS (Apple silicon) and Windows (x86-64), and in the Elixir packages hob
    needs. Erlang/OTP, Elixir and an app's own dependencies aren't covered.

    Portions of this software are copyright © 2023 The FreeType Project (www.freetype.org). All
    rights reserved. This software is based in part on the work of the Independent JPEG Group.

    Made by `mix hob.notices`; changes made by hand are lost. The list has everything in the
    development builds of the library, which is more than a release has.

    ## hob

    #{fenced(read_root("LICENSE"))}

    ## Which licence

    Where a package offers several licences, hob uses the first of these whose text it has:
    #{Enum.join(License.allowed(), ", ")}. A package that offers Apache-2.0 and has no text at
    all is used under Apache-2.0. A package with none of these stops the tool.

    option-ext is under MPL-2.0 and unchanged; the address in the table has its source.

    No font is in the library or the packages. gpui looks for IBM Plex Sans and Lilex among an
    app's own files. Of the icons in gpui-component-assets, `github.svg` is GitHub's mark.

    ## Decided by hand

    #{Enum.map_join(ByHand.all(), "\n", &"- **#{Enum.join(&1.for, ", ")}**: #{&1.why}")}

    #{Enum.map_join(sections, "\n", &table/1)}
    ## Texts

    #{texts |> Enum.group_by(&elem(&1, 0)) |> Enum.sort() |> Enum.map_join("\n", &text/1)}
    """
  end

  defp table({title, intro, packages}) do
    rows =
      Enum.map_join(packages, "\n", fn package ->
        %{name: name, version: version, license: license, source: source} = package
        used_under = Enum.join(package.used_under, " AND ")
        texts = Enum.map_join(package.texts, " ", &"[#{text_id(&1)}](##{text_id(&1)})")
        "| #{name} | #{version} | #{license} | #{used_under} | #{source} | #{texts} |"
      end)

    """
    ## #{title}

    #{intro}

    | Name | Version | Licence | Used under | Source | Texts |
    | --- | --- | --- | --- | --- | --- |
    #{rows}
    """
  end

  defp text({id, [{_id, text, _label} | _same] = uses}) do
    """
    ### #{id}

    #{uses |> Enum.map(&elem(&1, 2)) |> Enum.uniq() |> Enum.join(", ")}

    #{fenced(text)}
    """
  end

  defp fenced(text) do
    text = text |> String.replace(~r/[ \t\r\f]+$/m, "") |> String.trim("\n")
    "~~~~~~~~text\n#{text}\n~~~~~~~~"
  end

  # From the words alone, so that texts differing only in their line breaks are one, and a new
  # crate doesn't renumber the others.
  defp text_id(text), do: "t" <> (text |> License.squeeze() |> digest() |> String.slice(0, 10))

  defp label(package), do: "#{package.name} #{package.version}"

  defp digest(data), do: :sha256 |> :crypto.hash(data) |> Base.encode16(case: :lower)
end
