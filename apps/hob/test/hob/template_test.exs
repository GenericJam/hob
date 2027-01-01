defmodule Hob.TemplateTest do
  use ExUnit.Case, async: false

  setup do
    previous = Application.get_env(:hob, :unknown_classes)
    Application.put_env(:hob, :unknown_classes, :keep)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:hob, :unknown_classes, previous),
        else: Application.delete_env(:hob, :unknown_classes)
    end)
  end

  import Hob.Template, only: [sigil_HOB: 2]

  def card(assigns) do
    %Hob.Element{type: :card, attrs: [title: assigns.title], children: assigns.children}
  end

  defmodule Demo.Card do
    def render(assigns) do
      %Hob.Element{type: :remote_card, attrs: [title: assigns.title], children: assigns.children}
    end
  end

  defmodule Demo.Components do
    def badge(assigns) do
      %Hob.Element{type: :badge, attrs: [label: assigns.label], children: assigns.children}
    end
  end

  def columns(assigns) do
    columns =
      for column <- Map.get(assigns, :col, []),
          do: %Hob.Element{type: :col, attrs: column.attrs, children: column.children}

    %Hob.Element{type: :columns, children: columns}
  end

  test "builds element trees from HEEx-style templates" do
    assert %Hob.Element{
             type: :div,
             attrs: [style: [display: :flex, flex_direction: :column, align_items: :center]],
             children: [%Hob.Element{type: :text, children: ["Hello"]}]
           } =
             ~HOB"""
             <div class="flex flex-col items-center">
               <text>Hello</text>
             </div>
             """
  end

  test "builds and validates neutral anchored layers" do
    payload =
      ~HOB"""
      <layer
        id="completion"
        anchor="bottom_left"
        position_mode="window"
        position_x={240}
        position_y={120}
        offset_y={6}
        fit="snap_with_margin"
        margin={8}
        priority={12}
      >
        <div class="w-[320px] h-12" />
      </layer>
      """
      |> Hob.Element.to_payload()

    assert payload.type == :layer
    assert payload.attrs.id == "completion"
    assert payload.attrs.anchor == "bottom_left"
    assert payload.attrs.position_mode == "window"
    assert payload.attrs.position_x == 240
    assert payload.attrs.position_y == 120
    assert payload.attrs.offset_y == 6
    assert payload.attrs.fit == "snap_with_margin"
    assert payload.attrs.margin == 8
    assert payload.attrs.priority == 12
    assert [%{type: :div}] = payload.children

    assert_raise ArgumentError, "layer requires exactly one child", fn ->
      ~HOB"""
      <layer id="empty" />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/integer from 0 through 1024/, fn ->
      ~HOB"""
      <layer id="too-high" priority={1025}><div /></layer>
      """
      |> Hob.Element.to_payload()
    end
  end

  test "keeps ordinary positioning Tailwind-like and layer geometry explicit" do
    ordinary =
      ~HOB"""
      <div class="relative w-full h-full">
        <div class="absolute top-2 right-2" />
      </div>
      """
      |> Hob.Element.to_payload()

    assert ordinary.attrs.style == [position: :relative, width: :full, height: :full]
    assert [%{attrs: %{style: child_style}}] = ordinary.children
    assert child_style == [position: :absolute, top: [:px, 8.0], right: [:px, 8.0]]

    layer =
      ~HOB"""
      <layer id="runtime-layer" position_x={120} position_y={80}>
        <div class="w-40 rounded-lg bg-slate-800" />
      </layer>
      """
      |> Hob.Element.to_payload()

    refute Map.has_key?(layer.attrs, :style)
    assert layer.attrs.position_x == 120
    assert layer.attrs.position_y == 80
    assert [%{attrs: %{style: layer_child_style}}] = layer.children
    assert layer_child_style[:width] == [:px, 160.0]
    assert layer_child_style[:border_radius] == [:px, 8.0]
    assert layer_child_style[:background] == [:rgb, 0x1E293B]
  end

  test "serializes bounded neutral accessibility metadata" do
    role = "button"
    label = "Retry connection"

    payload =
      ~HOB"""
      <div
        id="retry"
        accessibility_role={role}
        accessibility_label={label}
        accessibility_description="Attempts to reconnect to the remote host"
        phx-click="retry"
      />
      """
      |> Hob.Element.to_payload()

    assert payload.attrs.accessibility_role == "button"
    assert payload.attrs.accessibility_label == "Retry connection"

    assert payload.attrs.accessibility_description ==
             "Attempts to reconnect to the remote host"

    assert_raise ArgumentError, ~r/one of.*button/, fn ->
      ~HOB"""
      <div id="bad-role" accessibility_role="made_up" />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/accessibility metadata requires a non-empty string id/, fn ->
      ~HOB"""
      <div accessibility_role="button" accessibility_label="Retry" />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/requires :accessibility_role/, fn ->
      ~HOB"""
      <div id="unnamed-role" accessibility_label="Retry" />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/at most 512 bytes/, fn ->
      %Hob.Element{
        type: :div,
        attrs: [
          id: "long-label",
          accessibility_role: "button",
          accessibility_label: String.duplicate("a", 513)
        ]
      }
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/at most 2048 bytes/, fn ->
      %Hob.Element{
        type: :div,
        attrs: [
          id: "long-description",
          accessibility_role: "button",
          accessibility_description: String.duplicate("a", 2049)
        ]
      }
      |> Hob.Element.to_payload()
    end
  end

  test "validates and serializes role-constrained accessibility states" do
    payload =
      ~HOB"""
      <div
        id="notifications"
        accessibility_role="switch"
        accessibility_label="Notifications"
        accessibility_checked={:mixed}
        phx-click="toggle"
      />
      """
      |> Hob.Element.to_payload()

    assert payload.attrs.accessibility_checked == "mixed"

    tree_item =
      ~HOB"""
      <item
        id="project-1"
        accessibility_role="tree_item"
        accessibility_label="Project"
        accessibility_selected={true}
        accessibility_expanded={false}
      />
      """
      |> Hob.Element.to_payload()

    assert tree_item.attrs.accessibility_selected
    refute tree_item.attrs.accessibility_expanded

    splitter =
      ~HOB"""
      <div
        id="divider"
        accessibility_role="splitter"
        accessibility_label="Resize sidebar"
        accessibility_orientation="vertical"
      />
      """
      |> Hob.Element.to_payload()

    assert splitter.attrs.accessibility_orientation == "vertical"

    slider =
      ~HOB"""
      <div
        id="volume"
        accessibility_role="slider"
        accessibility_label="Volume"
        accessibility_value="75 percent"
      />
      """
      |> Hob.Element.to_payload()

    assert slider.attrs.accessibility_value == "75 percent"

    assert_raise ArgumentError, ~r/accessibility_checked.*role "button"/, fn ->
      ~HOB"""
      <div
        id="bad-check"
        accessibility_role="button"
        accessibility_checked={true}
        phx-click="bad"
      />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/accessibility_selected.*role "switch"/, fn ->
      ~HOB"""
      <div
        id="bad-selected"
        accessibility_role="switch"
        accessibility_selected={true}
        phx-click="bad"
      />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/true, false, or :mixed/, fn ->
      %Hob.Element{
        type: :div,
        attrs: [
          id: "bad-state",
          accessibility_role: "switch",
          accessibility_checked: :yes,
          "phx-click": "bad"
        ]
      }
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/at most 512 bytes/, fn ->
      %Hob.Element{
        type: :div,
        attrs: [
          id: "long-value",
          accessibility_role: "slider",
          accessibility_value: String.duplicate("v", 513)
        ]
      }
      |> Hob.Element.to_payload()
    end
  end

  test "interactive accessibility roles require an event while structural roles remain semantic" do
    assert_raise ArgumentError, ~r/role "switch" requires phx-click/, fn ->
      ~HOB"""
      <div id="inert-switch" accessibility_role="switch" accessibility_label="Inert" />
      """
      |> Hob.Element.to_payload()
    end

    structural =
      ~HOB"""
      <div id="region" accessibility_role="group" accessibility_label="Information" />
      """
      |> Hob.Element.to_payload()

    assert structural.attrs.accessibility_role == "group"
    refute Map.has_key?(structural.attrs, :"phx-click")
  end

  test "a live region is named by its text unless it has a label" do
    status =
      ~HOB"""
      <div id="status" accessibility_role="status" accessibility_live="polite">
        <text>Saved to</text>
        <span>  Documents</span>
        <button id="undo" phx-click="undo"><text>Undo</text></button>
      </div>
      """
      |> Hob.Element.to_payload()

    assert status.attrs.accessibility_role == "status"
    assert status.attrs.accessibility_live == "polite"
    assert status.attrs.accessibility_label == "Saved to Documents Undo"

    labelled =
      ~HOB"""
      <div id="alert" accessibility_role="status" accessibility_live="assertive" accessibility_label="Out of paper">
        <text>The scanner is out of paper</text>
      </div>
      """
      |> Hob.Element.to_payload()

    assert labelled.attrs.accessibility_label == "Out of paper"
    assert labelled.attrs.accessibility_live == "assertive"

    long =
      %Hob.Element{
        type: :div,
        attrs: [id: "long", accessibility_role: "status", accessibility_live: "polite"],
        children: [String.duplicate("é", 300)]
      }
      |> Hob.Element.to_payload()

    assert byte_size(long.attrs.accessibility_label) == 512

    empty =
      ~HOB"""
      <div id="empty" accessibility_role="status" accessibility_live="polite" />
      """
      |> Hob.Element.to_payload()

    refute Map.has_key?(empty.attrs, :accessibility_label)

    assert_raise ArgumentError, ~r/accessibility_live requires :accessibility_role/, fn ->
      ~HOB"""
      <div id="unannounced" accessibility_live="polite"><text>Saved</text></div>
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/accessibility_live/, fn ->
      ~HOB"""
      <div id="shouting" accessibility_role="status" accessibility_live="rude" />
      """
      |> Hob.Element.to_payload()
    end
  end

  test "serializes disabled accessibility state only for supported roles" do
    disabled =
      ~HOB"""
      <div
        id="notifications-disabled"
        accessibility_role="switch"
        accessibility_label="Notifications"
        accessibility_checked={true}
        accessibility_disabled={true}
        phx-click="toggle"
      />
      """
      |> Hob.Element.to_payload()

    assert disabled.attrs.accessibility_disabled
    assert disabled.attrs.accessibility_checked == "true"

    assert_raise ArgumentError, ~r/accessibility_disabled.*role "group"/, fn ->
      ~HOB"""
      <div id="disabled-group" accessibility_role="group" accessibility_disabled={true} />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/accessibility_disabled.*boolean/, fn ->
      %Hob.Element{
        type: :div,
        attrs: [
          id: "invalid-disabled",
          accessibility_role: "switch",
          accessibility_disabled: :yes,
          "phx-click": "toggle"
        ]
      }
      |> Hob.Element.to_payload()
    end
  end

  test "serializes opt-in bounds observation on identified containers" do
    payload =
      ~HOB"""
      <div id="anchor" phx-bounds-change="anchor-bounds" class="w-24 h-8" />
      """
      |> Hob.Element.to_payload()

    assert payload.attrs.id == "anchor"
    assert payload.attrs[:"phx-bounds-change"] == "anchor-bounds"
    assert payload.attrs.style == [width: [:px, 96.0], height: [:px, 32.0]]

    assert_raise ArgumentError, ~r/requires a non-empty string id/, fn ->
      ~HOB"""
      <div phx-bounds-change="missing-id" />
      """
      |> Hob.Element.to_payload()
    end
  end

  test "serializes neutral native window control regions" do
    for control <- ~w(drag close maximize minimize) do
      payload =
        ~HOB"""
        <div window_control={control}><text>{control}</text></div>
        """
        |> Hob.Element.to_payload()

      assert payload.attrs.window_control == control
    end

    assert_raise ArgumentError, ~r/window_control/, fn ->
      ~HOB"""
      <div window_control="menu" />
      """
      |> Hob.Element.to_payload()
    end
  end

  test "serializes application drag sources and identified drop targets" do
    payload =
      ~HOB"""
      <div
        id="page-3"
        drag_id="page-3"
        drag_label="2 pages"
        drag_image="thumb-3"
        drop_axis="horizontal"
        phx-item-drag-start="drag_started"
        phx-item-drag-end="drag_ended"
        phx-item-drag-over="drag_over"
        phx-item-drop="dropped"
      />
      """
      |> Hob.Element.to_payload()

    assert payload.attrs == %{
             id: "page-3",
             drag_id: "page-3",
             drag_label: "2 pages",
             drag_image: "thumb-3",
             drop_axis: "horizontal",
             "phx-item-drag-start": "drag_started",
             "phx-item-drag-end": "drag_ended",
             "phx-item-drag-over": "drag_over",
             "phx-item-drop": "dropped"
           }

    assert_raise ArgumentError, ~r/phx-item-drop requires a non-empty string id/, fn ->
      ~HOB"""
      <div phx-item-drop="dropped" />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/drop_axis/, fn ->
      ~HOB"""
      <div id="target" drop_axis="diagonal" phx-item-drop="dropped" />
      """
      |> Hob.Element.to_payload()
    end
  end

  test "serializes bounded monotonic motion contracts on identified containers" do
    payload =
      ~HOB"""
      <div
        id="notice"
        motion_request={2}
        motion_duration={240}
        motion_delay={40}
        motion_easing="ease_in_out"
        motion_from_opacity={0.25}
        motion_from_x={-12}
        motion_from_y={8}
      />
      """
      |> Hob.Element.to_payload()

    assert payload.attrs == %{
             id: "notice",
             motion_request: 2,
             motion_duration: 240,
             motion_delay: 40,
             motion_easing: "ease_in_out",
             motion_from_opacity: 0.25,
             motion_from_x: -12,
             motion_from_y: 8
           }

    assert_raise ArgumentError, ~r/motion_request requires a non-empty string id/, fn ->
      ~HOB"""
      <div motion_request={1} />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/motion_duration.*no greater than 10000/, fn ->
      ~HOB"""
      <div id="slow" motion_request={1} motion_duration={10_001} />
      """
      |> Hob.Element.to_payload()
    end

    assert_raise ArgumentError, ~r/motion_from_opacity.*0.0 through 1.0/, fn ->
      ~HOB"""
      <div id="opaque" motion_request={1} motion_from_opacity={1.5} />
      """
      |> Hob.Element.to_payload()
    end
  end

  test "serializes semantic accessibility on primitive buttons" do
    button =
      ~HOB"""
      <button id="save" phx-click="save" accessibility_label="Save changes">
        <text>Save</text>
      </button>
      """
      |> Hob.Element.to_payload()

    assert button.attrs.accessibility_label == "Save changes"
    assert button.attrs[:"phx-click"] == "save"
  end

  test "serializes monotonic focus contracts on focusable primitives" do
    button =
      ~HOB"""
      <button
        id="trigger"
        focus_request={2}
        phx-focus="trigger-focused"
        phx-blur="trigger-blurred"
      >
        <text>Trigger</text>
      </button>
      """
      |> Hob.Element.to_payload()

    assert button.attrs.id == "trigger"
    assert button.attrs.focus_request == 2
    assert button.attrs[:"phx-focus"] == "trigger-focused"
    assert button.attrs[:"phx-blur"] == "trigger-blurred"

    input =
      ~HOB"""
      <text_input id="search" value="" focus_request={1} phx-focus="search-focused" />
      """
      |> Hob.Element.to_payload()

    assert input.attrs.id == "search"
    assert input.attrs.focus_request == 1

    assert_raise ArgumentError, ~r/focus behavior requires a non-empty string id/, fn ->
      ~HOB"""
      <button phx-focus="missing-id"><text>Missing</text></button>
      """
      |> Hob.Element.to_payload()
    end
  end

  test "serializes Tailwind palette alpha through the canonical payload path" do
    payload =
      ~HOB"""
      <div class="bg-black/40 border border-white/10 text-slate-300/70" />
      """
      |> Hob.Element.to_payload()

    assert payload.attrs.style == [
             background: [:rgba, 0x00000066],
             border_width: [:px, 1.0],
             border_color: [:rgba, 0xFFFFFF1A],
             color: [:rgba, 0xCBD5E1B3]
           ]
  end

  test "merges normalized classes with dynamic styles at runtime" do
    dynamic_style = [background: {:rgb, 0xFFFFFF}]

    assert %Hob.Element{
             attrs: [
               style: [
                 display: :flex,
                 gap: {:px, 8.0},
                 background: {:rgb, 0xFFFFFF}
               ]
             ]
           } =
             ~HOB"""
             <div class="flex gap-2" style={dynamic_style} />
             """
  end

  test "preserves unknown classes after style normalization" do
    assert %Hob.Element{attrs: attrs} =
             compiled(~S|<div class="flex unknown-class" />|)

    assert attrs[:style] == [display: :flex]
    assert attrs[:class] == "unknown-class"
  end

  test "supports every tag declared by the native component schema" do
    # The ui_ ones are written as components (`<Hob.UI.frost>`), never as tags.
    tags = Enum.reject(Hob.Schema.tags(), &String.starts_with?(Atom.to_string(&1), "ui_"))
    assert :text_surface in tags

    for tag <- tags do
      {element, _binding} =
        Code.eval_string(~s|import Hob.Template; ~HOB"<#{tag}></#{tag}>"|)

      assert %Hob.Element{type: ^tag, attrs: [], children: []} = element
    end
  end

  test "keeps the text elements of a list's items" do
    assert %Hob.Element{
             type: :list,
             children: [
               %Hob.Element{
                 type: :item,
                 children: [
                   %Hob.Element{type: :span},
                   %Hob.Element{type: :text}
                 ]
               }
             ]
           } =
             ~HOB"""
             <list>
               <item>
                 <span>Label</span>
                 <text>+</text>
               </item>
             </list>
             """
  end

  test "normalizes styles on text and image elements" do
    assert %Hob.Element{
             type: :div,
             children: [
               %Hob.Element{
                 type: :text,
                 attrs: [style: [color: {:rgb, 0xFFFFFF}, font_weight: :bold]]
               },
               %Hob.Element{type: :img, attrs: image_attrs}
             ]
           } =
             ~HOB"""
             <div>
               <text class="text-white font-bold">Styled</text>
               <img class="w-10 h-12" raster={%{}} />
             </div>
             """

    assert image_attrs[:style] == [width: {:px, 40.0}, height: {:px, 48.0}]
  end

  test "supports body interpolation" do
    name = "OTP"

    assert %Hob.Element{children: ["Hello ", "OTP"]} =
             ~HOB"""
             <text>Hello {name}</text>
             """
  end

  test "calls module render components" do
    assert %Hob.Element{
             type: :remote_card,
             attrs: [title: "Hello"],
             children: [%Hob.Element{type: :text, children: ["Body"]}]
           } =
             ~HOB"""
             <Hob.TemplateTest.Demo.Card title="Hello">
               <text>Body</text>
             </Hob.TemplateTest.Demo.Card>
             """
  end

  test "calls remote function components" do
    assert %Hob.Element{
             type: :badge,
             attrs: [label: "New"],
             children: []
           } =
             ~HOB"""
             <Hob.TemplateTest.Demo.Components.badge label="New" />
             """
  end

  test "calls local function components" do
    assert %Hob.Element{
             type: :card,
             attrs: [title: "Local"],
             children: [%Hob.Element{type: :text, children: ["Body"]}]
           } =
             ~HOB"""
             <.card title="Local">
               <text>Body</text>
             </.card>
             """
  end

  test "builds namespaced native UI components" do
    checked = true
    options = [{"Rust", "rust"}, %{label: "Elixir", value: "elixir"}]

    assert %Hob.Element{
             type: :div,
             children: [
               %Hob.Element{
                 type: :ui_button,
                 attrs: button_attrs,
                 children: []
               },
               %Hob.Element{type: :ui_checkbox, attrs: checkbox_attrs},
               %Hob.Element{type: :ui_input, attrs: input_attrs},
               %Hob.Element{type: :ui_select, attrs: select_attrs},
               %Hob.Element{type: :ui_combobox, attrs: combobox_attrs},
               %Hob.Element{type: :ui_switch, attrs: switch_attrs},
               %Hob.Element{type: :ui_radio_group, attrs: radio_attrs},
               %Hob.Element{
                 type: :ui_accordion,
                 attrs: accordion_attrs,
                 children: [
                   %Hob.Element{type: :ui_accordion_item, attrs: accordion_item_attrs}
                 ]
               },
               %Hob.Element{type: :ui_tabs, attrs: tabs_attrs},
               %Hob.Element{type: :ui_slider, attrs: slider_attrs}
             ]
           } =
             ~HOB"""
             <div>
               <Hob.UI.button id="save" variant="primary" phx-click="save">Save</Hob.UI.button>
               <Hob.UI.checkbox
                 id="remember"
                 label="Remember me"
                 checked={checked}
                 phx-change="remember"
               />
               <Hob.UI.input
                 id="name"
                 label="Name"
                 value="Ada"
                 placeholder="Name"
                 cleanable={true}
                 phx-change="name_changed"
               />
               <Hob.UI.select
                 id="language"
                 label="Language"
                 value="rust"
                 options={options}
                 phx-change="language_changed"
               />
               <Hob.UI.combobox
                 id="framework"
                 label="Framework"
                 options={["Phoenix", "LiveView"]}
                 search_placeholder="Search frameworks"
                 phx-change="framework_changed"
                 phx-search="framework_searched"
               />
               <Hob.UI.switch
                 id="notifications"
                 label="Notifications"
                 checked={true}
                 phx-change="notifications_changed"
               />
               <Hob.UI.radio_group
                 id="plan"
                 label="Plan"
                 value="pro"
                 options={[
                   %{label: "Free", value: "free"},
                   %{label: "Pro", value: "pro", disabled: true}
                 ]}
                 orientation="horizontal"
                 phx-change="plan_changed"
               />
               <Hob.UI.accordion
                 id="details"
                 expanded={["account"]}
                 phx-change="details_changed"
               >
                 <Hob.UI.accordion_item id="account" title="Account">
                   <text>Account details</text>
                 </Hob.UI.accordion_item>
               </Hob.UI.accordion>
               <Hob.UI.tabs
                 id="section"
                 value="general"
                 options={[{"General", "general"}, {"Advanced", "advanced"}]}
                 variant="underline"
                 phx-change="section_changed"
               />
               <Hob.UI.slider
                 id="volume"
                 label="Volume"
                 value={25}
                 min={0}
                 max={50}
                 step={0.5}
                 phx-change="volume_changed"
                 phx-release="volume_released"
               />
             </div>
             """

    assert button_attrs[:id] == "save"
    assert button_attrs[:label] == "Save"
    assert button_attrs[:variant] == "primary"
    assert button_attrs[:"phx-click"] == "save"
    assert checkbox_attrs[:id] == "remember"
    assert checkbox_attrs[:checked]
    assert checkbox_attrs[:"phx-change"] == "remember"
    assert input_attrs[:id] == "name"
    assert input_attrs[:value] == "Ada"
    assert input_attrs[:cleanable]
    assert input_attrs[:"phx-change"] == "name_changed"
    assert select_attrs[:id] == "language"
    assert select_attrs[:value] == "rust"

    assert select_attrs[:options] == [
             %{disabled: false, label: "Rust", value: "rust"},
             %{disabled: false, label: "Elixir", value: "elixir"}
           ]

    assert select_attrs[:"phx-change"] == "language_changed"
    assert combobox_attrs[:id] == "framework"

    assert combobox_attrs[:options] == [
             %{label: "Phoenix", value: "Phoenix"},
             %{label: "LiveView", value: "LiveView"}
           ]

    assert combobox_attrs[:search_placeholder] == "Search frameworks"
    assert combobox_attrs[:"phx-change"] == "framework_changed"
    assert combobox_attrs[:"phx-search"] == "framework_searched"
    assert switch_attrs[:id] == "notifications"
    assert switch_attrs[:checked]
    assert switch_attrs[:"phx-change"] == "notifications_changed"
    assert radio_attrs[:id] == "plan"
    assert radio_attrs[:value] == "pro"
    assert radio_attrs[:orientation] == "horizontal"
    assert Enum.at(radio_attrs[:options], 1).disabled
    assert radio_attrs[:"phx-change"] == "plan_changed"
    assert accordion_attrs[:id] == "details"
    assert accordion_attrs[:expanded] == ["account"]
    assert accordion_attrs[:bordered]
    assert accordion_attrs[:"phx-change"] == "details_changed"
    assert accordion_item_attrs[:id] == "account"
    assert accordion_item_attrs[:title] == "Account"
    assert tabs_attrs[:id] == "section"
    assert tabs_attrs[:value] == "general"
    assert tabs_attrs[:variant] == "underline"
    assert tabs_attrs[:"phx-change"] == "section_changed"
    assert slider_attrs[:id] == "volume"
    assert slider_attrs[:value] == 25.0
    assert slider_attrs[:min] == 0.0
    assert slider_attrs[:max] == 50.0
    assert slider_attrs[:step] == 0.5
    assert slider_attrs[:"phx-change"] == "volume_changed"
    assert slider_attrs[:"phx-release"] == "volume_released"
  end

  describe ":if and :for directives" do
    test ":if renders an element or component only when its expression is truthy" do
      for shown <- [true, false, nil, "yes"] do
        directive = ~HOB"""
        <div>
          <text :if={shown}>Saved</text>
          <.card :if={shown} title="Card"><text>Body</text></.card>
          <text>Always</text>
        </div>
        """

        title = "Card"
        saved = if shown, do: ~HOB"<text>Saved</text>", else: []
        card = if shown, do: ~HOB"<.card title={title}><text>Body</text></.card>", else: []

        assert directive == ~HOB"<div>{saved}{card}<text>Always</text></div>"
        assert length(directive.children) == if(shown, do: 3, else: 1)
      end
    end

    test ":for repeats an element per item and :key becomes each one's id" do
      items = [%{id: 7, name: "Seven"}, %{id: 9, name: "Nine"}]

      directive = ~HOB"""
      <div>
        <text>Header</text>
        <text :for={item <- items} :key={item.id}>{item.name}</text>
      </div>
      """

      rows = for item <- items, do: ~HOB"<text id={to_string(item.id)}>{item.name}</text>"
      assert directive == ~HOB"<div><text>Header</text>{rows}</div>"

      assert [_header, %{attrs: [id: "7"], children: ["Seven"]}, %{attrs: [id: "9"]}] =
               directive.children

      assert %Hob.Element{children: []} = ~HOB"<div><text :for={_item <- []}>x</text></div>"
    end

    test ":if beside :for filters the items, and patterns destructure them" do
      pairs = [{"a", 1}, {"b", 0}, {"c", 3}]

      assert %Hob.Element{
               children: [
                 %Hob.Element{attrs: [id: "a"], children: ["1"]},
                 %Hob.Element{attrs: [id: "c"], children: ["3"]}
               ]
             } =
               ~HOB"""
               <div>
                 <text :for={{name, count} <- pairs} :if={count > 0} :key={name}>{to_string(count)}</text>
               </div>
               """
    end

    test "an :if beside :for is one filter, whatever its literal value" do
      items = ["a", "b"]

      none = ~HOB"<div><text :for={item <- items} :if={nil}>{item}</text></div>"
      assert none.children == []

      # Lists are truthy, even ones holding `false`.
      listed = ~HOB"<div><text :for={item <- items} :if={[false]}>{item}</text></div>"
      assert length(listed.children) == 2

      empty_list = ~HOB"<div><text :for={item <- items} :if={[]}>{item}</text></div>"
      assert length(empty_list.children) == 2
    end

    test "directives nest and repeat components, using the outer item inside" do
      groups = [%{name: "Fruit", items: ["Apple", "Pear"]}, %{name: "Empty", items: []}]

      assert %Hob.Element{
               type: :div,
               children: [
                 %Hob.Element{
                   type: :card,
                   attrs: [title: "Fruit"],
                   children: [
                     %Hob.Element{type: :badge, attrs: [label: "Fruit: Apple"]},
                     %Hob.Element{type: :badge, attrs: [label: "Fruit: Pear"]}
                   ]
                 },
                 %Hob.Element{
                   type: :card,
                   attrs: [title: "Empty"],
                   children: [%Hob.Element{type: :text, children: ["Nothing"]}]
                 }
               ]
             } =
               ~HOB"""
               <div>
                 <.card :for={group <- groups} title={group.name}>
                   <Hob.TemplateTest.Demo.Components.badge
                     :for={item <- group.items}
                     label={group.name <> ": " <> item}
                   />
                   <text :if={group.items == []}>Nothing</text>
                 </.card>
               </div>
               """
    end

    test "slot entries take :if and :for" do
      fields = ["Name", "Size"]
      show_date? = "Date" in fields

      assert %Hob.Element{
               type: :columns,
               children: [
                 %Hob.Element{type: :col, attrs: [label: "Name"], children: ["Name"]},
                 %Hob.Element{type: :col, attrs: [label: "Size"], children: ["Size"]},
                 %Hob.Element{type: :col, attrs: [label: "Kind"]}
               ]
             } =
               ~HOB"""
               <.columns>
                 <:col :for={field <- fields} label={field}>{field}</:col>
                 <:col :if={show_date?} label="Date" />
                 <:col label="Kind" />
               </.columns>
               """
    end

    test "keyed items keep their ids when unrelated assigns change or the list reorders" do
      render = fn assigns ->
        ~HOB"""
        <div>
          <text>{assigns.status}</text>
          <text_input
            :for={file <- assigns.files}
            :key={"file-" <> file.id}
            value={file.name}
            phx-change="rename"
          />
        </div>
        """
      end

      files = [%{id: "a", name: "notes.txt"}, %{id: "b", name: "photo.png"}]
      before = render.(%{status: "Idle", files: files})
      later = render.(%{status: "Scanning", files: files})

      assert tl(before.children) == tl(later.children)

      reordered = render.(%{status: "Idle", files: Enum.reverse(files)})

      ids_and_values = fn tree ->
        for %Hob.Element{type: :text_input, attrs: attrs} <- tree.children,
            do: {attrs[:id], attrs[:value]}
      end

      assert ids_and_values.(reordered) == Enum.reverse(ids_and_values.(before))
      assert ids_and_values.(before) == [{"file-a", "notes.txt"}, {"file-b", "photo.png"}]
    end

    test "misused directives are compile errors" do
      errors = [
        {~S|<div><text :for={items}>x</text></div>|, ~r/:for expects a generator/},
        {~S|<div><text :for={a <- [1], b <- [2]}>x</text></div>|,
         ~r/:for takes one generator \(item <- items\); nest elements/},
        {~S|<div><text :for={a <- [1, 2], a > 1}>x</text></div>|,
         ~r/:for takes one generator and no filters; filter with :if beside it/},
        {~S|<div><text :key={1}>x</text></div>|, ~r/:key names the items of a :for/},
        {~S|<div><text :for={a <- [1]} :key={a} id="x">x</text></div>|,
         ~r/give either :key or id/},
        {~S|<div><text :if="true">x</text></div>|, ~r/:if expects an expression in braces/},
        {~S|<div><text :if={true} :if={false}>x</text></div>|, ~r/duplicate Hob attribute ":if"/},
        {~S|<div><text :unless={true}>x</text></div>|,
         ~r/unknown Hob template directive :unless; supported: :if, :else, :for and :key/},
        {~S|<.columns><:col :for={a <- [1]} :key={a} /></.columns>|,
         ~r/:key is not supported on slot entries/},
        {~S|<div><text>a</text><text :else>b</text></div>|,
         ~r/:else must follow a sibling with :if/},
        {~S|<div><text :if={true}>a</text>{"x"}<text :else>b</text></div>|,
         ~r/:else must follow a sibling with :if/},
        {~S|<div><text :for={a <- [1]} :if={a}>a</text><text :else>b</text></div>|,
         ~r/:else must follow a sibling with :if/},
        {~S|<div><text :if={true}>a</text><text :else>b</text><text :else>c</text></div>|,
         ~r/:else must follow a sibling with :if/},
        {~S|<text :else>b</text>|, ~r/:else must follow a sibling with :if/},
        {~S|<div><text :if={true}>a</text><text :else={false}>b</text></div>|,
         ~r/:else takes no value/},
        {~S|<div><text :if={true}>a</text><text :else :for={a <- [1]} :if={a}>b</text></div>|,
         ~r/:else takes either :if \(else-if\) or :for, not both/},
        {~S|<div><template class="flex"><text>a</text></template></div>|,
         ~r/<template> only groups its children .* move class onto an element inside it/},
        {~S|<div><template :for={a <- [1]} :key={a}><text>a</text></template></div>|,
         ~r/give each element inside <template> its own id/}
      ]

      for {source, message} <- errors do
        assert_raise CompileError, message, fn ->
          Hob.Template.compile(source, %{__ENV__ | module: nil})
        end
      end
    end

    test "errors in a heredoc template point at the line holding the mistake" do
      mistakes = [
        {~S|<text :for={items}>x</text>|, ~r/:for expects a generator/},
        {~S|<bogus />|, ~r/hob has no <bogus>/},
        {~S|<text :for={a <- [1]} :key={a} :key={a}>x</text>|, ~r/duplicate Hob attribute/}
      ]

      # The mistake sits on line 8 of the module source, the template's third line.
      for {mistake, message} <- mistakes do
        error = assert_raise CompileError, fn -> compile_heredoc_probe(mistake) end
        assert error.description =~ message
        assert error.line == 8
      end

      {_result, diagnostics} =
        Code.with_diagnostics(fn ->
          ExUnit.CaptureIO.capture_io(:stderr, fn ->
            assert_raise CompileError, fn ->
              compile_heredoc_probe(~S|<text :if={undefined_thing}>x</text>|)
            end
          end)
        end)

      assert [%{message: "undefined variable \"undefined_thing\"", position: 8}] = diagnostics
    end

    test ":else renders when the :if before it doesn't, and :else :if continues the chain" do
      for status <- [:saving, :saved, :idle] do
        directive = ~HOB"""
        <div>
          <text :if={status == :saving}>Saving</text>
          <text :else :if={status == :saved}>Saved</text>
          <text :else>Idle</text>
          <text>Always</text>
        </div>
        """

        label = %{saving: "Saving", saved: "Saved", idle: "Idle"}[status]
        assert directive == ~HOB"<div><text>{label}</text><text>Always</text></div>"
      end

      for files <- [[], ["a.txt", "b.txt"]] do
        assert %Hob.Element{children: children} =
                 ~HOB"""
                 <div>
                   <text :if={files == []}>No files</text>
                   <text :else :for={file <- files}>{file}</text>
                 </div>
                 """

        expected = if files == [], do: ["No files"], else: files
        assert Enum.map(children, fn %Hob.Element{children: [text]} -> text end) == expected
      end

      for show_date? <- [true, false] do
        assert %Hob.Element{children: [%Hob.Element{attrs: [label: label]}]} =
                 ~HOB"""
                 <.columns>
                   <:col :if={show_date?} label="Date" />
                   <:col :else label="Name" />
                 </.columns>
                 """

        assert label == if(show_date?, do: "Date", else: "Name")
      end
    end

    test "<template> repeats or shows a group of siblings without a wrapper element" do
      crumbs = [%{id: "home", name: "Home"}, %{id: "docs", name: "Docs"}]

      directive = ~HOB"""
      <div class="flex flex-wrap">
        <template :for={{crumb, index} <- Enum.with_index(crumbs)}>
          <text :if={index > 0}>/</text>
          <button id={"crumb-" <> crumb.id} title={crumb.name} />
        </template>
      </div>
      """

      assert directive == ~HOB"""
             <div class="flex flex-wrap">
               <button id="crumb-home" title="Home" />
               <text>/</text>
               <button id="crumb-docs" title="Docs" />
             </div>
             """

      for signed_in? <- [true, false] do
        assert %Hob.Element{children: children} =
                 ~HOB"""
                 <div>
                   <template :if={signed_in?}><text>Profile</text><text>Sign out</text></template>
                   <template :else><text>Sign in</text></template>
                 </div>
                 """

        assert length(children) == if(signed_in?, do: 2, else: 1)
      end

      # A root `<template>` or `:for` gives a list of elements.
      assert [%Hob.Element{type: :text}, %Hob.Element{type: :text}] =
               ~HOB"<template><text>a</text><text>b</text></template>"

      assert [%Hob.Element{attrs: [id: "home"]}, %Hob.Element{attrs: [id: "docs"]}] =
               ~HOB"<text :for={crumb <- crumbs} :key={crumb.id}>{crumb.name}</text>"
    end

    test ":key gives the same tree as a hand-written id in the attribute's place" do
      items = [%{id: 7, name: "Seven"}, %{id: 9, name: "Nine"}]

      keyed = ~HOB"""
      <div>
        <div :for={item <- items} phx-click="open" :key={item.id} title={item.name} />
      </div>
      """

      written =
        for item <- items,
            do: ~HOB'<div phx-click="open" id={to_string(item.id)} title={item.name} />'

      assert keyed == ~HOB"<div>{written}</div>"

      assert [%{attrs: [{:"phx-click", "open"}, {:id, "7"}, {:title, "Seven"}]} | _] =
               keyed.children
    end

    test "a nil or repeated :key raises, naming the template line" do
      render = fn items ->
        ~HOB"""
        <div>
          <text :for={item <- items} :key={item.id}>{item.name}</text>
        </div>
        """
      end

      line = __ENV__.line - 5

      assert_raise ArgumentError, ~r/:key evaluated to nil at .*template_test.exs:#{line}/, fn ->
        render.([%{id: 1, name: "One"}, %{id: nil, name: "New"}])
      end

      assert_raise ArgumentError,
                   ~r/duplicate :key "1" at .*template_test.exs:#{line}; keys must be unique/,
                   fn -> render.([%{id: 1, name: "One"}, %{id: "1", name: "Also one"}]) end
    end

    test "with strict_keys off, every item renders: repeats and nil keys under free derived ids, one warning per site" do
      Application.put_env(:hob, :strict_keys, false)
      on_exit(fn -> Application.delete_env(:hob, :strict_keys) end)

      render = fn items ->
        ~HOB"""
        <div>
          <text :for={item <- items} :key={item.id}>{item.name}</text>
        </div>
        """
      end

      line = __ENV__.line - 5

      items = [
        %{id: 1, name: "One"},
        %{id: "1", name: "Again"},
        %{id: "1~2", name: "Taken"},
        %{id: nil, name: "New"},
        %{id: "nil~1", name: "Named nil~1"},
        %{id: 1, name: "Third"},
        %{id: nil, name: "Newer"}
      ]

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          for _render <- 1..2 do
            assert Enum.map(render.(items).children, &{&1.attrs[:id], &1.children}) == [
                     {"1", ["One"]},
                     {"1~3", ["Again"]},
                     {"1~2", ["Taken"]},
                     {"nil~2", ["New"]},
                     {"nil~1", ["Named nil~1"]},
                     {"1~4", ["Third"]},
                     {"nil~3", ["Newer"]}
                   ]
          end
        end)

      assert log =~ ~r/:key at .*template_test.exs:#{line} repeats "1" and is nil for 2 item/
      assert length(String.split(log, "template_test.exs:#{line}")) == 2

      Application.put_env(:hob, :strict_keys, true)

      assert_raise ArgumentError, ~r/duplicate :key "1"/, fn ->
        render.([%{id: 1, name: "One"}, %{id: 1, name: "One"}])
      end
    end
  end

  test "static class styles with map and 3+-tuple values compile into the style" do
    # No built-in class yields such values yet, so a cached normalization stands in for one.
    class = "escape-probe-#{System.unique_integer([:positive])}"
    shadow = [{{:px, 0.0}, {:px, 1.0}, {:px, 2.0}, {:px, 0.0}, {:rgba, 0x1A}, false}]
    states = %{hover: [opacity: 0.5]}

    # Normalizing once makes the cache table exist.
    Hob.Tailwind.normalize("p-1")

    :ets.insert(
      Hob.Tailwind.Cache,
      {class, %{style: [box_shadow: shadow, states: states], unknown: []}}
    )

    {element, _binding} =
      Code.eval_string("""
      import Hob.Template, only: [sigil_HOB: 2]

      ~HOB\"\"\"
      <div>
        <div class="#{class}"></div>
        <div class="#{class}" style={[opacity: 1.0]}></div>
      </div>
      \"\"\"
      """)

    assert [%Hob.Element{attrs: bare}, %Hob.Element{attrs: merged}] = element.children
    assert bare[:style] == [box_shadow: shadow, states: states]
    assert merged[:style] == [box_shadow: shadow, states: states, opacity: 1.0]
  end

  test "state variant classes compile into the states style, statically and at runtime" do
    {element, _binding} =
      Code.eval_string("""
      import Hob.Template, only: [sigil_HOB: 2]
      dynamic = "hover:bg-slate-100"

      ~HOB\"\"\"
      <div class="group/row flex">
        <button class="invisible group-hover/row:visible active:bg-slate-200" phx-click="x">
          Remove
        </button>
        <div class={dynamic}></div>
      </div>
      \"\"\"
      """)

    assert element.attrs[:style] == [group: "row", display: :flex]

    assert [%Hob.Element{attrs: button}, %Hob.Element{} = dynamic] = element.children

    assert button[:style] == [
             visibility: :hidden,
             states: %{
               {:group_hover, "row"} => %{visibility: :visible},
               active: %{background: {:rgb, 0xE2E8F0}}
             }
           ]

    assert %{attrs: %{style: [states: %{hover: %{background: {:rgb, 0xF1F5F9}}}]}} =
             Hob.Element.to_payload(dynamic)
  end

  # As the sigil does, but the compiler warns while the test runs, and it is no warning of the suite.
  defp compiled(template) do
    {element, _binding} =
      template
      |> Hob.Template.compile(%{__ENV__ | module: nil})
      |> Code.eval_quoted([assigns: %{}], __ENV__)

    element
  end

  defp compile_heredoc_probe(mistake) do
    Code.compile_string(
      """
      defmodule Hob.TemplateTest.LineProbe#{System.unique_integer([:positive])} do
        import Hob.Template, only: [sigil_HOB: 2]

        def render do
          ~HOB\"\"\"
          <div>
            <text>a</text>
            #{mistake}
          </div>
          \"\"\"
        end
      end
      """,
      "line_probe.ex"
    )
  end
end
