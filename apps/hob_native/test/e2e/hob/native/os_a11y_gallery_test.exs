Hob.TestSupport.Examples.load!(:component_gallery)

defmodule Hob.Native.OSA11yGalleryE2ETest do
  # What macOS gives a screen reader for every page of the component gallery, compared with what
  # the inspector shows (`os_a11y`). The two are recorded apart, so a control can look right in the
  # inspector and be missing for a screen reader (#29, #33).
  #
  # The differences there are today are in `os_a11y_gallery_macos.txt`, one on a line. A new one
  # fails the test, and so does a line that is no longer true: take it out.
  use ExUnit.Case, async: false

  alias Examples.ComponentGallery.Catalog
  alias Hob.TestSupport.Desktop.HeadlessProcess

  import HeadlessProcess, only: [request!: 2, request!: 3]

  @moduletag :e2e
  @moduletag :tmp_dir
  @moduletag timeout: 240_000

  @gallery "apps/hob/examples/component_gallery/run.exs"
  @known Path.expand("../../../support/fixtures/os_a11y_gallery_macos.txt", __DIR__)

  # Stories with an overlay, and what opens it.
  @overlays %{"popover" => "show-popover", "dialog" => "show-dialog", "menu" => "show-menu"}

  # A list drawn for the first time was recorded without a size, and so left out, until something
  # drew the window again: on about every fourth visit.
  test "the inspector finds a list and a table every time their page is opened", %{tmp_dir: tmp} do
    wire = HeadlessProcess.start!("Hob Component Gallery", tmp, script: @gallery)

    for _visit <- 1..12,
        {story, id} <- [data_table: "gallery-table", virtual_list: "gallery-list"] do
      request!(wire, "click", %{"target" => "story-#{story}"})
      request!(wire, "settle")

      assert %{"nodes" => nodes} = request!(wire, "aria_snapshot", %{"format" => "tree"})
      assert id in Enum.map(flatten(nodes), & &1["id"])
    end
  end

  test "a click on an accordion's header opens its section", %{tmp_dir: tmp} do
    wire = HeadlessProcess.start!("Hob Component Gallery", tmp, script: @gallery)
    request!(wire, "click", %{"target" => "story-accordion"})

    header = fn ->
      %{"nodes" => nodes} = request!(wire, "aria_snapshot", %{"format" => "tree"})
      nodes |> flatten() |> Enum.find(&(&1["id"] == "security"))
    end

    assert %{"role" => "button", "name" => "Security", "expanded" => false} = header.()
    request!(wire, "click", %{"target" => "security"})
    request!(wire, "settle")
    assert %{"expanded" => true} = header.()
  end

  @tag skip: not match?({:unix, :darwin}, :os.type()) && "the list is for macOS"
  test "a screen reader gets what the inspector shows, on every page", %{tmp_dir: tmp} do
    wire = HeadlessProcess.start!("Hob Component Gallery", tmp, script: @gallery)

    pages = Enum.flat_map(Catalog.entries(), &differences(wire, &1.id))

    # The sidebar and the header are around every page: what is said about them is listed once.
    around =
      pages
      |> Enum.group_by(&elem(&1, 1), &elem(&1, 0))
      |> Enum.filter(&match?({_, [_, _ | _]}, &1))

    everywhere = MapSet.new(around, &elem(&1, 0))

    found =
      pages
      |> Enum.map(fn {page, said} ->
        if said in everywhere, do: "several pages | " <> said, else: page <> " | " <> said
      end)
      |> Enum.uniq()
      |> Enum.sort()

    known = @known |> File.read!() |> String.split("\n", trim: true)

    assert {found -- known, known -- found} == {[], []},
           "New differences between the inspector and macOS:\n" <>
             lines(found -- known) <>
             "\n\nIn #{Path.basename(@known)}, and no longer true:\n" <> lines(known -- found)
  end

  defp differences(wire, story) do
    request!(wire, "click", %{"target" => "story-#{story}"})
    closed = report(wire, story)

    case @overlays do
      %{^story => button} ->
        request!(wire, "click", %{"target" => button})
        opened = report(wire, "#{story}, open")
        request!(wire, "press", %{"key" => "escape"})
        closed ++ opened

      _no_overlay ->
        closed
    end
  end

  defp flatten(nodes), do: Enum.flat_map(nodes, &[&1 | flatten(&1["children"] || [])])

  defp report(wire, page) do
    request!(wire, "settle")

    for %{"kind" => kind, "element" => element, "message" => message} <-
          request!(wire, "os_a11y")["differences"] do
      # An `order` message has positions, which change with every element before them.
      said = if kind == "order", do: describe(element) <> ": read at another place", else: message
      {page, kind <> " | " <> said}
    end
  end

  # Without the counts in the gallery's own texts ("20 components").
  defp describe(element) do
    ~w(role name id) |> Enum.map_join(" ", &(element[&1] || "-")) |> String.replace(~r/\d+/, "N")
  end

  defp lines(lines), do: Enum.map_join(lines, "\n", &("  " <> &1))
end
