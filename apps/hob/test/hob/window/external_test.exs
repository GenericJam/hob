defmodule Hob.Window.ExternalTest do
  use ExUnit.Case, async: true

  alias Hob.Window.External

  defp url(url, schemes \\ []),
    do: External.check(:open_url, url, %{schemes: ["https", "http", "mailto" | schemes]})

  defp file(path, programs? \\ false),
    do: External.check(:open_file, path, %{programs: programs?})

  describe "a link" do
    test "is opened as it is, with one of the three schemes or one the app names" do
      for link <- [
            "https://example.com/a%20b?c=d#e",
            "HTTP://EXAMPLE.COM",
            "http://localhost:4000",
            "mailto:a@example.com?subject=Hi"
          ] do
        assert url(link) == {:ok, link}
      end

      assert url("tel:+123") == {:error, :scheme_not_allowed}
      assert url("tel:+123", ["tel"]) == {:ok, "tel:+123"}
    end

    test "with another scheme is refused, and some whatever the app says" do
      for link <- ["file:///etc/passwd", "javascript:alert(1)", "JavaScript:alert(1)", "data:,a"] do
        assert url(link) == {:error, :scheme_not_allowed}
        scheme = link |> String.split(":") |> hd() |> String.downcase()
        refute External.allowable?(scheme)
        assert url(link, [scheme]) == {:error, :scheme_not_allowed}
      end

      for link <- ["ms-msdt:/id", "search-ms:query=a", "vnc://a", "smb://a/b"],
          do: assert(url(link) == {:error, :scheme_not_allowed})
    end

    test "to a mail that would put a file into it is refused, however the header is written" do
      for query <- [
            "?attach=/home/me/.ssh/id_rsa",
            "?subject=Hi&attachment=/etc/passwd",
            "?ATTACH=/a",
            "?%61ttach=/a",
            "?subject=Hi&%41ttachmen%74=/a",
            "?subject=Hi%26attach%3D/a",
            "?subject=Hi;attach=/a",
            "%3Fattach=/a",
            "?%20attach%20=/a"
          ],
          do:
            assert(
              {query, url("mailto:a@example.com" <> query)} == {query, {:error, :invalid_url}}
            )

      for query <- ["?subject=attach", "?body=See%20the%20attachment%3A%20a"] do
        link = "mailto:a@example.com" <> query
        assert url(link) == {:ok, link}
      end

      # Only a mail has headers.
      assert url("https://example.com/?attach=1") == {:ok, "https://example.com/?attach=1"}
    end

    test "that isn't a whole one, or has in it what a program could take for something else" do
      for link <- [
            "",
            "example.com",
            "//example.com",
            "https:",
            "https://",
            "https:///path",
            "https://a b",
            " https://a",
            "https://a\n",
            "https://a\0b",
            <<"https://a", 255>>,
            "-https://a",
            "--help",
            "C:\\Windows\\System32\\calc.exe"
          ] do
        assert {:error, reason} = url(link)
        assert {link, reason} in [{link, :invalid_url}, {link, :scheme_not_allowed}]
      end
    end
  end

  test "each system has its endings of programs, and of what opens something else" do
    endings = %{
      linux: ~w(desktop AppImage deb rpm flatpakref flatpakrepo snap run),
      macos:
        ~w(app command COMMAND terminal pkg workflow inetloc fileloc webloc url mobileconfig dmg saver
                action shortcut kext bundle plugin wflow),
      windows:
        ~w(exe EXE bat cmd com lnk url ps1 msi scr hta reg library-ms searchconnector-ms search-ms
                  application rdp xll theme themepack desktopthemepackfile)
    }

    for {system, endings} <- endings, ending <- ["jar", "jnlp" | endings] do
      assert {system, ending, External.program_name?("invoice.pdf." <> ending, system)} ==
               {system, ending, true}
    end

    for system <- [:linux, :macos, :windows],
        name <- ["a.pdf", "exe", "url", "a b.txt", "a.exe.txt", "a.", ""],
        do: assert({system, name, External.program_name?(name, system)} == {system, name, false})

    # Windows leaves these out.
    for name <- ["a.exe.", "a.exe . .", "a.exe:b.txt", "a.exe::$DATA"],
        do: assert({name, External.program_name?(name, :windows)} == {name, true})
  end

  describe "a file" do
    @describetag :tmp_dir

    defp write(dir, name, text \\ "text", mode \\ 0o644) do
      path = Path.join(dir, name)
      File.write!(path, text)
      File.chmod!(path, mode)
      path
    end

    test "is opened, and what isn't one is told apart", %{tmp_dir: dir} do
      pdf = write(dir, "a b.pdf", "%PDF-1.7")
      assert file(pdf) == {:ok, pdf}
      assert file(Path.join(dir, "gone.pdf")) == {:error, :not_found}
      assert file(dir) == {:error, :folder}
    end

    test "that has the ending of a program is refused on its system, unless the app says so", %{
      tmp_dir: dir
    } do
      endings =
        case :os.type() do
          {:win32, _} ->
            ~w(exe EXE bat cmd com lnk url ps1 msi scr hta reg jar jnlp library-ms searchconnector-ms
               search-ms application rdp xll theme themepack desktopthemepackfile)

          {:unix, :darwin} ->
            ~w(command COMMAND terminal pkg workflow jar jnlp inetloc fileloc webloc url mobileconfig dmg
               saver action shortcut kext bundle plugin wflow)

          _linux ->
            ~w(desktop Desktop AppImage jar jnlp deb rpm flatpakref flatpakrepo snap run)
        end

      for ending <- endings do
        path = write(dir, "invoice.pdf." <> ending)
        assert {ending, file(path)} == {ending, {:error, :program}}
        assert file(path, true) == {:ok, path}
      end
    end

    @tag :unix
    test "that can be run is refused by how it begins, and the x bit alone says nothing", %{
      tmp_dir: dir
    } do
      for {name, begins} <- [
            {"script", "#!/bin/sh\n"},
            {"elf", <<0x7F, "ELF", 2>>},
            {"mac", <<0xCF, 0xFA, 0xED, 0xFE>>}
          ] do
        path = write(dir, name, begins, 0o755)
        assert {name, file(path)} == {name, {:error, :program}}
        assert file(path, true) == {:ok, path}
        # It is read then, and not run.
        File.chmod!(path, 0o644)
        assert file(path) == {:ok, path}
      end

      # As from a drive that is formatted for Windows.
      pdf = write(dir, "from a stick.pdf", "%PDF-1.7", 0o777)
      assert file(pdf) == {:ok, pdf}
      empty = write(dir, "empty.txt", "", 0o777)
      assert file(empty) == {:ok, empty}
    end

    @tag :unix
    test "is the one a link leads to, whatever the link is called", %{tmp_dir: dir} do
      script = write(dir, "script", "#!/bin/sh\n", 0o755)
      File.ln_s!("script", Path.join(dir, "first"))
      File.ln_s!(Path.join(dir, "first"), Path.join(dir, "photo.jpg"))
      assert file(Path.join(dir, "photo.jpg")) == {:error, :program}
      assert file(Path.join(dir, "photo.jpg"), true) == {:ok, script}

      File.ln_s!("round", Path.join(dir, "round"))
      assert file(Path.join(dir, "round")) == {:error, :eloop}
    end

    @tag :unix
    test "that is a pipe is refused, and nothing waits for it", %{tmp_dir: dir} do
      pipe = Path.join(dir, "pipe")
      {_output, 0} = System.cmd("mkfifo", [pipe])
      assert file(pipe) == {:error, :not_a_file}
    end

    test "is shown whatever it is, if it is there", %{tmp_dir: dir} do
      for path <- [write(dir, "a.exe"), dir],
          do: assert(External.check(:show_file, path, %{}) == {:ok, path})

      gone = Path.join(dir, "gone")
      assert External.check(:show_file, gone, %{}) == {:error, :not_found}
    end

    if match?({:unix, :linux}, :os.type()) do
      test "can have a name that isn't UTF-8", %{tmp_dir: dir} do
        path = write(dir, <<"caf", 233, ".pdf">>)
        assert file(path) == {:ok, path}

        link = Path.join(dir, "link.pdf")
        :ok = :file.make_symlink(path, link)
        assert file(link) == {:ok, path}
      end
    end
  end
end
