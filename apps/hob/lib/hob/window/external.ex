defmodule Hob.Window.External do
  @moduledoc """
  What `Hob.Socket.open_url/3`, `open_file/3` and `show_file/3` may hand to the system.

  A link or a file can come from outside, and the system does whatever belongs to it: it starts a
  program, or another app with what the link says. So only what is known to be harmless goes through,
  unless the app names more.

  It is no protection against a hostile file: the lists of endings are never complete, a program can
  have a fault that a picture uses, and the file can be another one a moment later.
  """

  import Bitwise

  @kinds [:open_url, :open_file, :show_file]

  # These run or show what is in the link itself, or open files past `open_file/3`.
  @never ~w(data file javascript vbscript)

  # What a double click runs or installs, and what opens something else that is written in it. Java can be
  # on any system.
  @programs %{
    any: ~w(jar jnlp),
    linux: ~w(appimage deb desktop flatpakref flatpakrepo rpm run snap),
    macos: ~w(action app applescript bundle command dmg dylib fileloc inetloc kext
              mobileconfig mpkg osascript pkg plugin prefpane saver scpt scptd shortcut
              terminal tool url webloc wflow workflow),
    windows: ~w(appinstaller application appref-ms appx appxbundle bat chm cmd com cpl
              desktopthemepackfile diagcab exe gadget hta img inf ins iso isp jse
              library-ms lnk mde msc msi msix msixbundle msp mst pif ps1 ps1xml ps2 ps2xml
              psc1 psc2 psd1 psm1 rdp reg rgs scf scr sct search-ms searchconnector-ms
              settingcontent-ms shb shs theme themepack url vb vbe vbs vhd vhdx website ws
              wsc wsf wsh xbap xll)
  }

  # ELF, a script, and the five beginnings of a Mac's programs.
  @beginnings [
    <<0x7F, "ELF">>,
    "#!",
    <<0xFEEDFACE::32>>,
    <<0xFEEDFACF::32>>,
    <<0xCEFAEDFE::32>>,
    <<0xCFFAEDFE::32>>,
    <<0xCAFEBABE::32>>
  ]

  @type kind :: :open_url | :open_file | :show_file
  @type options :: %{schemes: [String.t()], programs: boolean()}
  @type refusal ::
          :invalid_url
          | :scheme_not_allowed
          | :not_found
          | :folder
          | :not_a_file
          | :program
          | File.posix()

  @doc "What is asked for, and the kind of the event that answers it."
  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @doc "Whether an app may allow links with this scheme."
  @spec allowable?(term()) :: boolean()
  def allowable?(scheme),
    do: is_binary(scheme) and scheme =~ ~r/\A[a-z][a-z0-9+.-]*\z/ and scheme not in @never

  @doc """
  What to hand over: the link as it is, or the file a path leads to in the end. It reads the disk, which
  can take for ever on a network drive that is gone.
  """
  @spec check(kind(), binary(), options()) :: {:ok, binary()} | {:error, refusal()}
  def check(:open_url, url, %{schemes: schemes}) do
    with true <- String.printable?(url) and not (url =~ ~r/[\s\x00-\x20\x7f]/u),
         {:ok, %URI{scheme: scheme} = uri} when is_binary(scheme) <- URI.new(url) do
      scheme = String.downcase(scheme)

      cond do
        scheme in @never or scheme not in schemes -> {:error, :scheme_not_allowed}
        scheme in ["http", "https"] and uri.host in [nil, ""] -> {:error, :invalid_url}
        scheme == "mailto" and attaches?(url) -> {:error, :invalid_url}
        true -> {:ok, url}
      end
    else
      _not_a_link -> {:error, :invalid_url}
    end
  end

  def check(:open_file, path, %{programs: programs?}) do
    with {:ok, file} <- target(path, 40), do: file(file, info(file), programs?)
  end

  # It opens nothing, so any file will do.
  def check(:show_file, path, _options),
    do: with({:ok, _info} <- info(path), do: {:ok, path})

  # Some mail programs put the file that such a header names into the mail. Decoded as a whole, because
  # a program may decode the link before it takes it apart.
  defp attaches?(url) do
    case :uri_string.percent_decode(url) do
      decoded when is_binary(decoded) -> decoded =~ ~r/[?&;]\s*attach(ment)?\s*=/i
      _not_decodable -> true
    end
  end

  @doc "Whether a file with this name is a program on `system`, going by its ending."
  @spec program_name?(String.t(), :linux | :macos | :windows) :: boolean()
  def program_name?(name, system) do
    ending =
      name
      |> plain(system)
      |> String.split(".")
      |> tl_or_empty()
      |> List.last("")
      |> String.downcase(:ascii)

    ending in @programs.any or ending in @programs[system] or ending in pathext(system)
  end

  @doc "What an author does about a refusal, for the log."
  @spec advice(term()) :: String.t()
  def advice(:invalid_url),
    do:
      "it isn't a whole link, or a mailto that attaches a file; characters other than ASCII " <>
        "have to be encoded"

  def advice(:scheme_not_allowed),
    do: "only https, http and mailto are opened; name others, as in schemes: [\"tel\"]"

  def advice(:program),
    do: "it can be run; give programs: true if it is a program your app made or knows"

  def advice(:folder), do: "it is a folder; show_file/3 shows one"
  def advice(:not_found), do: "there is no such file"
  def advice(:not_a_file), do: "it is a device or a pipe"
  def advice(_reason), do: "the system couldn't"

  # An ending says nothing if the path only leads to the file.
  defp target(_path, 0), do: {:error, :eloop}

  defp target(path, left) do
    case raw(:file.read_link_info(path, [:raw])) do
      {:ok, info} when elem(info, 2) == :symlink -> path |> next() |> follow(left - 1)
      {:ok, _info} -> {:ok, path}
      {:error, reason} -> {:error, reason}
    end
  end

  defp follow({:ok, path}, left), do: target(path, left)
  defp follow({:error, reason}, _left), do: {:error, reason}

  defp next(path) do
    with {:ok, name} <- raw(:file.read_link_all(path)),
         {:ok, name} <- binary(name),
         do: {:ok, Path.expand(name, Path.dirname(path))}
  end

  # A name that isn't UTF-8 comes as a binary. On Windows one can have half a character in it.
  defp binary(name) when is_binary(name), do: {:ok, name}

  defp binary(name) do
    case :unicode.characters_to_binary(name) do
      name when is_binary(name) -> {:ok, name}
      _half -> {:error, :einval}
    end
  end

  defp info(path), do: raw(:file.read_file_info(path, [:raw]))

  # `[:raw]` goes past the one process all other file operations share, and one that hangs.
  defp raw({:error, :enoent}), do: {:error, :not_found}
  defp raw(other), do: other

  defp file(_path, {:error, reason}, _programs?), do: {:error, reason}

  defp file(path, {:ok, info}, programs?) do
    # The ending before the folder, which an app on a Mac is.
    case {elem(info, 2), path |> Path.basename() |> program_name?(system())} do
      {_kind, true} when not programs? -> {:error, :program}
      {:directory, false} -> {:error, :folder}
      {:directory, true} -> {:ok, path}
      {:regular, _ending?} -> regular(path, elem(info, 7), programs?)
      _device -> {:error, :not_a_file}
    end
  end

  defp regular(path, mode, programs?),
    do: if(not programs? and runs?(path, mode), do: {:error, :program}, else: {:ok, path})

  defp tl_or_empty([_name | endings]), do: endings

  # Windows leaves dots and spaces at the end of a name out, and what follows a colon is a stream of
  # the same file.
  defp plain(name, :windows),
    do: name |> :binary.split(":") |> hd() |> String.trim_trailing(" ") |> undotted()

  defp plain(name, _system), do: name

  defp undotted(name) do
    shorter = name |> String.trim_trailing(".") |> String.trim_trailing(" ")
    if shorter == name, do: name, else: undotted(shorter)
  end

  defp pathext(:windows) do
    for ending <- "PATHEXT" |> System.get_env("") |> String.split(";", trim: true),
        do: ending |> String.trim_leading(".") |> String.downcase(:ascii)
  end

  defp pathext(_system), do: []

  # On a drive formatted for Windows every file can have the x bit, so it says nothing by itself.
  defp runs?(path, mode) do
    system() != :windows and (mode &&& 0o111) != 0 and
      path |> beginning() |> String.starts_with?(@beginnings)
  end

  defp beginning(path) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      read = :file.read(file, 4)
      :file.close(file)
      with {:ok, bytes} <- read, do: bytes
    end
    |> case do
      bytes when is_binary(bytes) -> bytes
      _unreadable -> ""
    end
  end

  defp system do
    case :os.type() do
      {:win32, _name} -> :windows
      {:unix, :darwin} -> :macos
      _other -> :linux
    end
  end
end
