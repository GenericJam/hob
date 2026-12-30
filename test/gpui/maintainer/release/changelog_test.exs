defmodule GPUI.Maintainer.Release.ChangelogTest do
  use ExUnit.Case, async: true

  alias GPUI.Maintainer.Release.Changelog

  test "extracts the exact version body without adjacent headings" do
    path = Path.join(System.tmp_dir!(), "gpui-changelog-#{System.unique_integer([:positive])}")

    File.write!(path, """
    # Changelog

    ## Unreleased

    ## 1.2.0-rc.1 - 2026-09-02

    ### Added

    - Public behavior.

    ## 1.1.0 - 2026-08-01

    - Previous behavior.
    """)

    on_exit(fn -> File.rm(path) end)

    assert Changelog.release_notes!(path, "1.2.0-rc.1 - 2026-09-02") ==
             "### Added\n\n- Public behavior.\n"
  end

  test "a heading with nothing after it neither starts nor ends a section" do
    path = Path.join(System.tmp_dir!(), "gpui-changelog-#{System.unique_integer([:positive])}")
    File.write!(path, "## 1.1.0 - \n\n- Undated.\n\n## 1.0.0\n\n- One.\n## \n- Two.\n")
    on_exit(fn -> File.rm(path) end)

    assert Changelog.release_notes!(path, "1.0.0") == "- One.\n## \n- Two.\n"

    assert_raise ArgumentError, ~r/missing changelog section/, fn ->
      Changelog.release_notes!(path, "1.1.0")
    end
  end

  test "releases from before hob are neither found nor part of hob's first notes" do
    path = Path.join(System.tmp_dir!(), "gpui-changelog-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm(path) end)
    before_hob = "# Before hob\n\nAnother project.\n\n## 0.1.0\n\n- Theirs.\n"

    File.write!(path, "# Changelog\n\n## Unreleased\n\n- New.\n\n" <> before_hob)

    assert_raise ArgumentError, ~r/missing changelog section/, fn ->
      Changelog.release_notes!(path, "0.1.0")
    end

    File.write!(path, "# Changelog\n\n## 0.1.0\n\n- Ours.\n\n" <> before_hob)
    assert Changelog.release_notes!(path, "0.1.0") == "- Ours.\n"
  end

  test "rejects missing release sections" do
    path = Path.join(System.tmp_dir!(), "gpui-changelog-#{System.unique_integer([:positive])}")
    File.write!(path, "# Changelog\n\n## Unreleased\n")
    on_exit(fn -> File.rm(path) end)

    assert_raise ArgumentError, fn -> Changelog.release_notes!(path, "1.0.0") end
  end
end
