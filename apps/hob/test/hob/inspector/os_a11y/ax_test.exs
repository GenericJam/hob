defmodule Hob.Inspector.OSA11y.AXTest do
  use ExUnit.Case, async: true

  alias Hob.Inspector.OSA11y
  alias Hob.Inspector.OSA11y.AX

  # An element as the macOS reader returns it.
  defp element(parent, fields) do
    Map.merge(
      %{
        parent: parent,
        role: nil,
        subrole: nil,
        role_description: nil,
        identifier: nil,
        label: nil,
        title: nil,
        value: nil,
        help: nil,
        placeholder: nil,
        enabled: true,
        focused: false,
        selected: nil,
        expanded: nil,
        live: nil,
        mark: nil,
        position_in_set: nil,
        size_of_set: nil,
        rect: nil
      },
      Map.new(fields)
    )
  end

  defp read(elements, foreground \\ true) do
    window = element(nil, role: "AXWindow", title: "Profile")
    %{platform: "macos", api: "ax", foreground: foreground, nodes: [window | elements]}
  end

  test "a menu item is checked if it has the mark" do
    items = [
      element(0, role: "AXMenuItem", title: "Pinned", value: true, mark: "\u2713"),
      element(0, role: "AXMenuItem", title: "Muted", value: false)
    ]

    assert [%{nodes: [%{name: "Pinned", checked: true}, muted]}] = [OSA11y.read(read(items))]
    refute muted[:checked]
  end

  test "names roles as VoiceOver presents them, subroles first" do
    assert AX.role("AXCheckBox", "AXSwitch") == "switch"
    assert AX.role("AXCheckBox", "AXToggle") == "button"
    assert AX.role("AXCheckBox", "AXUnknown") == "checkbox"
    assert AX.role("AXRadioButton", "AXTabButton") == "tab"
    assert AX.role("AXTextField", "AXSecureTextField") == "textbox"
    assert AX.role("AXGroup", "AXApplicationStatus") == "status"
    assert AX.role("AXRow", "AXOutlineRow") == "treeitem"
    assert AX.role("AXHeading", "AXUnknown") == "heading"
    assert AX.role("AXUnknown", "AXUnknown") == nil
  end

  test "reads names, values, states, native roles and rects; AXUnknown gives way to its children" do
    tree =
      OSA11y.read(
        read([
          element(0, role: "AXUnknown", subrole: "AXUnknown"),
          element(1, role: "AXStaticText", value: "Profile"),
          element(1, role: "AXStaticText"),
          element(1,
            role: "AXTextField",
            subrole: "AXUnknown",
            role_description: "text field",
            identifier: "name",
            title: "Display name",
            value: "Ada",
            help: "Required",
            focused: true,
            rect: [32.0, 40.0, 200.0, 28.0]
          ),
          element(1,
            role: "AXCheckBox",
            subrole: "AXSwitch",
            identifier: "alerts",
            title: "Alerts",
            value: true
          ),
          element(1, role: "AXCheckBox", identifier: "copy", title: "Copy", value: false),
          element(1, role: "AXRadioButton", subrole: "AXTabButton", title: "One", value: true),
          element(1, role: "AXButton", identifier: "save", title: "Save", enabled: false),
          element(1, role: "AXTextField", placeholder: "Search", value: "")
        ])
      )

    assert %{platform: "macos", api: "ax", name: "Profile", focus: true} = tree

    assert tree.nodes == [
             %{role: "text", name: "Profile", native: %{ax_role: "AXStaticText"}},
             %{
               role: "textbox",
               name: "Display name",
               id: "name",
               value: "Ada",
               description: "Required",
               focused: true,
               rect: [32.0, 40.0, 200.0, 28.0],
               native: %{
                 ax_role: "AXTextField",
                 ax_subrole: "AXUnknown",
                 ax_role_description: "text field",
                 ax_identifier: "name"
               }
             },
             %{
               role: "switch",
               name: "Alerts",
               id: "alerts",
               checked: true,
               native: %{ax_role: "AXCheckBox", ax_subrole: "AXSwitch", ax_identifier: "alerts"}
             },
             %{
               role: "checkbox",
               name: "Copy",
               id: "copy",
               checked: false,
               native: %{ax_role: "AXCheckBox", ax_identifier: "copy"}
             },
             %{
               role: "tab",
               name: "One",
               selected: true,
               native: %{ax_role: "AXRadioButton", ax_subrole: "AXTabButton"}
             },
             %{
               role: "button",
               name: "Save",
               id: "save",
               enabled: false,
               native: %{ax_role: "AXButton", ax_identifier: "save"}
             },
             %{role: "textbox", name: "Search", native: %{ax_role: "AXTextField"}}
           ]
  end

  test "a radio's state is its value, else whether it is selected; correct radios differ in nothing" do
    inspector = [
      %{role: "radio", name: "Small", id: "small", checked: true},
      %{role: "radio", name: "Large", id: "large", checked: false},
      %{role: "textbox", name: "Code", id: "code", value: "00123"}
    ]

    os =
      OSA11y.read(
        read([
          element(0, role: "AXRadioButton", identifier: "small", title: "Small", value: true),
          element(0, role: "AXRadioButton", identifier: "large", title: "Large", selected: false),
          element(0, role: "AXTextField", identifier: "code", title: "Code", value: "00123")
        ])
      )

    assert [%{checked: true}, %{checked: false}, %{value: "00123"}] = os.nodes
    assert %{differences: []} = OSA11y.diff(inspector, os)
  end

  test "compares focus only in the key window" do
    assert %{focus: reason} = OSA11y.read(read([], false))
    assert reason =~ "key window"
  end

  test "takes the roles AX gives another's as matches" do
    inspector = [
      %{role: "listbox", name: "Fruit", id: "fruit"},
      %{role: "switch", name: "Alerts", id: "alerts", checked: true}
    ]

    os =
      OSA11y.read(
        read([
          element(0, role: "AXList", identifier: "fruit", title: "Fruit"),
          element(0,
            role: "AXCheckBox",
            subrole: "AXSwitch",
            identifier: "alerts",
            title: "Alerts",
            value: true
          )
        ])
      )

    assert %{differences: []} = OSA11y.diff(inspector, os)
  end

  test "the native scroll-container group pairs without hiding missing containers" do
    expected = [%{role: "scrollable", id: "panel"}]
    exposed = OSA11y.read(read([element(0, role: "AXGroup", identifier: "panel")]))

    assert %{differences: []} = OSA11y.diff(expected, exposed)

    assert [%{kind: "missing", element: %{id: "panel"}}] =
             OSA11y.diff(expected, %{exposed | nodes: []}).differences
  end

  test "reports an expanded state and a live setting that macOS doesn't give" do
    inspector = [
      %{role: "button", name: "More", id: "more", expanded: true},
      %{role: "status", name: "Saved", id: "status", live: "polite"}
    ]

    os =
      OSA11y.read(
        read([
          element(0, role: "AXButton", identifier: "more", title: "More"),
          element(0,
            role: "AXGroup",
            subrole: "AXApplicationStatus",
            identifier: "status",
            title: "Saved"
          )
        ])
      )

    assert %{differences: differences} = OSA11y.diff(inspector, os)
    assert Enum.map(differences, & &1.kind) |> Enum.sort() == ["live", "state"]
  end
end
