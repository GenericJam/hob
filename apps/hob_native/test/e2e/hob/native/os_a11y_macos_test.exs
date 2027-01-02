defmodule Hob.Native.OSA11yMacOSE2ETest do
  # The controlled-form example started as an agent starts it (`HOB_INSPECT=1`, in its
  # own OS process), its window's NSAccessibility tree read over the inspector endpoint
  # (`os_a11y`) and compared with aria_snapshot, visible and headless.
  use ExUnit.Case, async: false

  alias Hob.TestSupport.Desktop.{HeadlessProcess, MacOS}

  import HeadlessProcess, only: [request!: 2, request!: 3]

  @moduletag :e2e
  @moduletag :tmp_dir
  @moduletag timeout: 240_000
  @moduletag skip: not match?({:unix, :darwin}, :os.type()) && "NSAccessibility: macOS only"

  @example "apps/hob/examples/with_views/controlled_form.exs"

  for headless <- [false, true] do
    @tag headless: headless
    test "AX has the form's controls with their roles, names, ids and states (headless: #{headless})",
         %{tmp_dir: tmp, headless: headless} do
      wire =
        HeadlessProcess.start!("Controlled Form", tmp, script: @example, headless: headless)

      request!(wire, "settle")
      nodes = os_nodes!(wire)

      assert %{
               "role" => "textbox",
               "name" => "Display name",
               "value" => "Ada Lovelace",
               "native" => %{"ax_role" => "AXTextField", "ax_identifier" => "display-name"},
               "rect" => [_x, _y, width, height]
             } = find!(nodes, "display-name")

      assert width > 0 and height > 0

      assert %{
               "role" => "switch",
               "name" => "Desktop notifications",
               "checked" => true,
               "native" => %{"ax_role" => "AXCheckBox", "ax_subrole" => "AXSwitch"}
             } = find!(nodes, "notifications")

      assert %{"role" => "button", "name" => "Save", "native" => %{"ax_role" => "AXButton"}} =
               find!(nodes, "save")

      # Against aria_snapshot: the controls agree, and so do the form's text runs (its
      # heading, the field's label and the status line): each is AXStaticText named by its
      # text (#102: AccessKit labels whose value is the text).
      report = request!(wire, "os_a11y")
      assert %{"platform" => "macos", "api" => "ax"} = report
      assert report["differences"] == []
      assert report["counts"] == %{}

      assert report["focus"]["compared"] == not headless

      # A click reaches the switch's AX value on the next frame.
      request!(wire, "click", %{"target" => "notifications"})

      assert %{"pass" => true} =
               request!(wire, "expect", %{"target" => %{"text" => "Unsaved"}, "visible" => true})

      assert %{"checked" => false} = find!(os_nodes!(wire), "notifications")

      request!(wire, "click", %{"target" => "notifications"})
      assert %{"checked" => true} = find!(os_nodes!(wire), "notifications")

      # AX reports keyboard focus only in the key window: a headless window never is one.
      request!(wire, "click", %{"target" => "display-name"})

      assert find!(os_nodes!(wire), "display-name")["focused"] ==
               if(headless, do: nil, else: true)
    end
  end

  for headless <- [false, true] do
    @tag headless: headless
    test "AX has an open dialog with its title and close button, and the focus in it (headless: #{headless})",
         %{tmp_dir: tmp, headless: headless} do
      title = "Hob AX Dialog #{System.unique_integer([:positive])}"
      wire = HeadlessProcess.start!(title, tmp, app: "dialog_app.exs", headless: headless)
      # AX reports keyboard focus only in the key window: a headless window never is one.
      focused = if headless, do: nil, else: true
      # An open dialog's focus is on the group with its content, inside the dialog.
      focus_in? = fn dialog -> Enum.any?(flatten([dialog]), & &1["focused"]) end

      request!(wire, "settle")
      refute Enum.any?(flatten(os_nodes!(wire)), &(&1["role"] == "dialog"))

      request!(wire, "click", %{"target" => "open"})

      assert %{"pass" => true} =
               request!(wire, "expect", %{"target" => "rename-name", "visible" => true})

      nodes = os_nodes!(wire)

      assert %{"name" => "Rename the note"} = dialog = dialog!(nodes)
      # What gets the focus says the title too. `differences` below leaves that group out.
      assert content_name(dialog) == "Rename the note"
      assert focus_in?.(dialog) == not headless
      assert %{"name" => "Name"} = find!(dialog["children"], "rename-name")
      assert %{"name" => "Close", "role" => "button"} = find!(nodes, "rename-close")
      assert request!(wire, "os_a11y")["differences"] == []

      request!(wire, "click", %{"target" => "rename-name"})
      nodes = os_nodes!(wire)
      assert find!(nodes, "rename-name")["focused"] == focused
      assert focus_in?.(dialog!(nodes)) == not headless

      request!(wire, "click", %{"target" => "retitle"})
      dialog = dialog!(os_nodes!(wire))
      assert {dialog["name"], content_name(dialog)} == {"Rename again", "Rename again"}
    end
  end

  # VoiceOver's cursor is on the heading around the button. Told of the button, it says nothing
  # (decisions/2027-01-02-voiceover-and-what-opens.md).
  test "a section opened with the keyboard has VoiceOver read its heading again", %{tmp_dir: tmp} do
    wire =
      HeadlessProcess.start!("Hob Component Gallery", tmp,
        script: "apps/hob/examples/component_gallery/run.exs",
        headless: false
      )

    request!(wire, "click", %{"target" => "story-accordion"})
    request!(wire, "activate")
    # The click opens it and gives its button the focus.
    request!(wire, "click", %{"target" => "security"})
    request!(wire, "settle")

    assert %{"children" => [button], "native" => %{"ax_role" => "AXHeading"}} =
             Enum.find(flatten(os_nodes!(wire)), fn node ->
               node["role"] == "heading" and match?([%{"name" => "Security"}], node["children"])
             end)

    assert %{"role" => "button", "focused" => true, "expanded" => true} = button

    hearing = MacOS.hear(wire["os_pid"], "AXLayoutChanged", 3)
    for _press <- 1..2, do: request!(wire, "press", %{"key" => "space"})
    # With its level, 3 in gpui-component.
    assert MacOS.heard(hearing) == ["AXHeading 3 Security", "AXHeading 3 Security"]
  end

  defp content_name(dialog) do
    assert [%{"name" => name}] = Enum.filter(dialog["children"], &(&1["role"] == "group"))
    name
  end

  defp dialog!(nodes) do
    case Enum.filter(flatten(nodes), &(&1["role"] == "dialog")) do
      [dialog] -> dialog
      found -> flunk("#{length(found)} dialogs in the AX tree:\n#{inspect(nodes, pretty: true)}")
    end
  end

  defp os_nodes!(wire) do
    %{"nodes" => nodes} = request!(wire, "os_a11y", %{"format" => "tree"})
    nodes
  end

  defp find!(nodes, id) do
    case Enum.find(flatten(nodes), &(&1["id"] == id)) do
      nil -> flunk("no ##{id} in the AX tree:\n#{inspect(nodes, pretty: true)}")
      node -> node
    end
  end

  defp flatten(nodes), do: Enum.flat_map(nodes, &[&1 | flatten(&1["children"] || [])])
end
