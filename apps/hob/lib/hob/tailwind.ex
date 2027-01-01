defmodule Hob.Tailwind do
  @moduledoc """
  Small Tailwind-compatible class normalizer for Hob element styles.

  This intentionally starts with a constrained subset that maps cleanly to GPUI.
  Unknown classes are preserved under `:class` by callers and handled according
  to the `:unknown_classes` application setting: `:warn`, `:error`, or `:keep`.
  Without it, one that stands in a template is a warning of the compiler, and one
  that is known only when it is drawn is logged in development.

  Colours are Tailwind's (`bg-slate-900`), any (`bg-[#0f172a]`), or those of `Hob.Theme`, which change
  with the app's light or dark theme (`bg-background`, `text-muted-foreground`).

  State variants build the `states` style (`Hob.StateStyle`): `hover:`, `active:`,
  `focus:`, `focus-visible:`, `focus-within:`, `group-hover:` and `group-active:`, with
  `group` marking the group (`group/name` and `group-hover/name:` for a named one). A
  variant takes one paint class (`bg-*`, `text-<colour>`, `border-<colour>`, `opacity-*`,
  `visible`, `invisible`); anything else in a variant is an unsupported class.

  `dark:` is for an app that is drawn dark (`Hob.Windows`, "Light and dark"). It takes every class but
  `group`, also with a state: `dark:bg-slate-900`, `dark:hidden`, `dark:hover:bg-slate-800`. Of a light
  and a dark class for the same thing the dark one counts there, wherever it stands. A state is drawn over
  both: in the dark `hover:bg-x` wins over `dark:bg-y`, and `dark:hover:bg-z` over it.
  """

  alias Hob.StateStyle
  alias Hob.Tailwind.UnknownClass

  require Logger

  @cache_table __MODULE__.Cache
  @cache_limit 4_096
  @spacing_unit 4.0
  # The native code holds lengths as 32-bit floats: one above the largest of those (about
  # 3.4e38) would be infinite there.
  @max_length (2 - 2 ** -23) * 2 ** 127
  @max_spacing @max_length / @spacing_unit

  @text_sizes %{
    "xs" => 12.0,
    "sm" => 14.0,
    "base" => 16.0,
    "lg" => 18.0,
    "xl" => 20.0,
    "2xl" => 24.0,
    "3xl" => 30.0,
    "4xl" => 36.0,
    "5xl" => 48.0,
    "6xl" => 60.0,
    "7xl" => 72.0,
    "8xl" => 96.0,
    "9xl" => 128.0
  }

  @radii %{
    "none" => 0.0,
    "xs" => 2.0,
    "sm" => 4.0,
    "" => 4.0,
    "md" => 6.0,
    "lg" => 8.0,
    "xl" => 12.0,
    "2xl" => 16.0,
    "3xl" => 24.0,
    "4xl" => 32.0
  }

  @corners %{
    "t" => :border_radius_top,
    "r" => :border_radius_right,
    "b" => :border_radius_bottom,
    "l" => :border_radius_left,
    "tl" => :border_radius_top_left,
    "tr" => :border_radius_top_right,
    "br" => :border_radius_bottom_right,
    "bl" => :border_radius_bottom_left
  }

  # Widths with a name, for `w-`, `max-w-` and the others.
  @widths %{
    "3xs" => 256.0,
    "2xs" => 288.0,
    "xs" => 320.0,
    "sm" => 384.0,
    "md" => 448.0,
    "lg" => 512.0,
    "xl" => 576.0,
    "2xl" => 672.0,
    "3xl" => 768.0,
    "4xl" => 896.0,
    "5xl" => 1024.0,
    "6xl" => 1152.0,
    "7xl" => 1280.0
  }

  @line_heights %{
    "none" => 16.0,
    "tight" => 20.0,
    "snug" => 22.0,
    "normal" => 24.0,
    "relaxed" => 26.0,
    "loose" => 32.0
  }

  # What a class for the whole sets in a dark app, where the light one may have set a part of it:
  # `dark:p-2` over `px-4`.
  @parts %{
    padding: ~w(padding_x padding_y padding_top padding_right padding_bottom padding_left)a,
    padding_x: ~w(padding_left padding_right)a,
    padding_y: ~w(padding_top padding_bottom)a,
    margin: ~w(margin_x margin_y margin_top margin_right margin_bottom margin_left)a,
    margin_x: ~w(margin_left margin_right)a,
    margin_y: ~w(margin_top margin_bottom)a,
    inset: ~w(inset_x inset_y top right bottom left)a,
    inset_x: ~w(left right)a,
    inset_y: ~w(top bottom)a,
    gap: ~w(gap_x gap_y)a,
    flex: ~w(flex_grow flex_shrink flex_basis)a,
    overflow: ~w(overflow_x overflow_y)a,
    grid_column_span: [:grid_column_span_full],
    grid_column_span_full: [:grid_column_span],
    grid_row_span: [:grid_row_span_full],
    grid_row_span_full: [:grid_row_span],
    border_width:
      ~w(border_x_width border_y_width border_top_width border_right_width border_bottom_width border_left_width)a,
    border_x_width: ~w(border_left_width border_right_width)a,
    border_y_width: ~w(border_top_width border_bottom_width)a,
    border_radius:
      ~w(border_radius_top border_radius_right border_radius_bottom border_radius_left
         border_radius_top_left border_radius_top_right border_radius_bottom_right border_radius_bottom_left)a,
    border_radius_top: ~w(border_radius_top_left border_radius_top_right)a,
    border_radius_right: ~w(border_radius_top_right border_radius_bottom_right)a,
    border_radius_bottom: ~w(border_radius_bottom_right border_radius_bottom_left)a,
    border_radius_left: ~w(border_radius_top_left border_radius_bottom_left)a
  }

  @state_variants %{
    "hover" => :hover,
    "active" => :active,
    "focus" => :focus,
    "focus-visible" => :focus_visible,
    "focus-within" => :focus_within,
    "group-hover" => :group_hover,
    "group-active" => :group_active
  }

  # The classes that stand for one value. All others are a name with a value behind it.
  @fixed %{
    "group" => {:group, true},
    "visible" => {:visibility, :visible},
    "invisible" => {:visibility, :hidden},
    "relative" => {:position, :relative},
    "absolute" => {:position, :absolute},
    "flex-1" => {:flex, :one},
    "flex-auto" => {:flex, :auto},
    "flex-initial" => {:flex, :initial},
    "flex-none" => {:flex, :none},
    "flex" => {:display, :flex},
    "block" => {:display, :block},
    "grid" => {:display, :grid},
    "hidden" => {:display, :none},
    "col-span-full" => {:grid_column_span_full, true},
    "row-span-full" => {:grid_row_span_full, true},
    "flex-col" => {:flex_direction, :column},
    "flex-col-reverse" => {:flex_direction, :column_reverse},
    "flex-row" => {:flex_direction, :row},
    "flex-row-reverse" => {:flex_direction, :row_reverse},
    "flex-wrap" => {:flex_wrap, :wrap},
    "flex-wrap-reverse" => {:flex_wrap, :wrap_reverse},
    "flex-nowrap" => {:flex_wrap, :nowrap},
    "basis-auto" => {:flex_basis, :auto},
    "grow" => {:flex_grow, 1.0},
    "grow-0" => {:flex_grow, 0.0},
    "shrink" => {:flex_shrink, 1.0},
    "shrink-0" => {:flex_shrink, 0.0},
    "flex-grow" => {:flex_grow, 1.0},
    "flex-grow-0" => {:flex_grow, 0.0},
    "flex-shrink" => {:flex_shrink, 1.0},
    "flex-shrink-0" => {:flex_shrink, 0.0},
    "items-center" => {:align_items, :center},
    "items-start" => {:align_items, :start},
    "items-end" => {:align_items, :end},
    "items-baseline" => {:align_items, :baseline},
    "items-stretch" => {:align_items, :stretch},
    "self-start" => {:align_self, :start},
    "self-end" => {:align_self, :end},
    "self-center" => {:align_self, :center},
    "self-baseline" => {:align_self, :baseline},
    "self-stretch" => {:align_self, :stretch},
    "content-start" => {:align_content, :start},
    "content-end" => {:align_content, :end},
    "content-center" => {:align_content, :center},
    "content-between" => {:align_content, :between},
    "content-around" => {:align_content, :around},
    "content-evenly" => {:align_content, :evenly},
    "content-stretch" => {:align_content, :stretch},
    "aspect-square" => {:aspect_ratio, 1.0},
    "aspect-video" => {:aspect_ratio, 16 / 9},
    "justify-center" => {:justify_content, :center},
    "justify-start" => {:justify_content, :start},
    "justify-end" => {:justify_content, :end},
    "justify-between" => {:justify_content, :between},
    "justify-around" => {:justify_content, :around},
    "justify-evenly" => {:justify_content, :evenly},
    "overflow-hidden" => {:overflow, :hidden},
    "overflow-x-hidden" => {:overflow_x, :hidden},
    "overflow-y-hidden" => {:overflow_y, :hidden},
    "overflow-x-auto" => {:overflow_x, :scroll},
    "overflow-x-scroll" => {:overflow_x, :scroll},
    "overflow-y-auto" => {:overflow_y, :scroll},
    "overflow-y-scroll" => {:overflow_y, :scroll},
    "overflow-auto" => {:overflow, :scroll},
    "overflow-scroll" => {:overflow, :scroll},
    "whitespace-normal" => {:white_space, :normal},
    "whitespace-nowrap" => {:white_space, :nowrap},
    "text-wrap" => {:white_space, :normal},
    "text-nowrap" => {:white_space, :nowrap},
    "text-ellipsis" => {:text_overflow, :ellipsis},
    "text-left" => {:text_align, :left},
    "text-center" => {:text_align, :center},
    "text-right" => {:text_align, :right},
    "truncate" => {:truncate, true},
    "cursor-grab" => {:cursor, :grab},
    "cursor-grabbing" => {:cursor, :grabbing},
    "cursor-crosshair" => {:cursor, :crosshair},
    "cursor-copy" => {:cursor, :copy},
    "cursor-alias" => {:cursor, :alias},
    "cursor-context-menu" => {:cursor, :context_menu},
    "cursor-no-drop" => {:cursor, :no_drop},
    "cursor-vertical-text" => {:cursor, :vertical_text},
    "cursor-col-resize" => {:cursor, :col_resize},
    "cursor-row-resize" => {:cursor, :row_resize},
    "cursor-n-resize" => {:cursor, :n_resize},
    "cursor-e-resize" => {:cursor, :e_resize},
    "cursor-s-resize" => {:cursor, :s_resize},
    "cursor-w-resize" => {:cursor, :w_resize},
    "cursor-ew-resize" => {:cursor, :ew_resize},
    "cursor-ns-resize" => {:cursor, :ns_resize},
    "cursor-nesw-resize" => {:cursor, :nesw_resize},
    "cursor-nwse-resize" => {:cursor, :nwse_resize},
    "cursor-default" => {:cursor, :default},
    "cursor-pointer" => {:cursor, :pointer},
    "cursor-text" => {:cursor, :text},
    "cursor-move" => {:cursor, :move},
    "cursor-not-allowed" => {:cursor, :not_allowed},
    "font-thin" => {:font_weight, :thin},
    "font-extralight" => {:font_weight, :extra_light},
    "font-light" => {:font_weight, :light},
    "font-normal" => {:font_weight, :normal},
    "font-medium" => {:font_weight, :medium},
    "font-semibold" => {:font_weight, :semibold},
    "font-bold" => {:font_weight, :bold},
    "font-extrabold" => {:font_weight, :extra_bold},
    "font-black" => {:font_weight, :black},
    "italic" => {:font_style, :italic},
    "not-italic" => {:font_style, :normal},
    "underline" => {:text_decoration, :underline},
    "line-through" => {:text_decoration, :line_through},
    "no-underline" => {:text_decoration, :none},
    "tabular-nums" => {:font_variant_numeric, :tabular_nums},
    "normal-nums" => {:font_variant_numeric, :normal},
    "shadow-none" => {:shadow, :none},
    "shadow" => {:shadow, :sm},
    "shadow-2xs" => {:shadow, :"2xs"},
    "shadow-xs" => {:shadow, :xs},
    "shadow-sm" => {:shadow, :sm},
    "shadow-md" => {:shadow, :md},
    "shadow-lg" => {:shadow, :lg},
    "shadow-xl" => {:shadow, :xl},
    "shadow-2xl" => {:shadow, :"2xl"},
    "border" => {:border_width, {:px, 1.0}},
    "border-none" => {:border_width, {:px, 0.0}},
    "border-dashed" => {:border_style, :dashed},
    "border-x" => {:border_x_width, {:px, 1.0}},
    "border-y" => {:border_y_width, {:px, 1.0}},
    "border-t" => {:border_top_width, {:px, 1.0}},
    "border-r" => {:border_right_width, {:px, 1.0}},
    "border-b" => {:border_bottom_width, {:px, 1.0}},
    "border-l" => {:border_left_width, {:px, 1.0}},
    "m-auto" => {:margin, :auto},
    "mx-auto" => {:margin_x, :auto},
    "my-auto" => {:margin_y, :auto},
    "mt-auto" => {:margin_top, :auto},
    "mr-auto" => {:margin_right, :auto},
    "mb-auto" => {:margin_bottom, :auto},
    "ml-auto" => {:margin_left, :auto},
    "inset-auto" => {:inset, :auto},
    "inset-x-auto" => {:inset_x, :auto},
    "inset-y-auto" => {:inset_y, :auto},
    "top-auto" => {:top, :auto},
    "right-auto" => {:right, :auto},
    "bottom-auto" => {:bottom, :auto},
    "left-auto" => {:left, :auto}
  }

  @typedoc """
  The style, and the classes hob doesn't know. With `dark:` among the classes the last key of the style
  is `:dark`, with the whole style an app that is drawn dark has instead.
  """
  @type result :: %{style: keyword(), unknown: [String.t()]}

  @typedoc "What a `class` attribute takes, as in HEEx: `nil` and `false` count for nothing."
  @type classes :: String.t() | nil | false | [classes()]

  @doc "The style that `classes` stand for, and those of them hob doesn't know."
  @spec normalize(classes()) :: result()
  def normalize(classes) when is_binary(classes) do
    case cached(classes) do
      {:ok, result} -> result
      :error -> cache(classes, normalize_binary(classes))
    end
  end

  def normalize(classes), do: classes |> join!("a class") |> normalize()

  @doc """
  Makes one text of the value of a `class` attribute. Raises for anything else than `t:classes/0`,
  with `owner` in the message.
  """
  @spec join!(classes(), String.t()) :: String.t()
  def join!(classes, _owner) when is_binary(classes), do: classes

  def join!(classes, owner), do: classes |> texts(owner) |> Enum.join(" ")

  defp texts(text, _owner) when is_binary(text), do: [text]
  defp texts(nothing, _owner) when nothing in [nil, false], do: []

  defp texts(classes, owner) when is_list(classes) do
    if List.improper?(classes),
      do: refuse!(classes, owner),
      else: Enum.flat_map(classes, &texts(&1, owner))
  end

  defp texts(other, owner), do: refuse!(other, owner)

  @spec refuse!(term(), String.t()) :: no_return()
  defp refuse!(other, owner) do
    raise ArgumentError,
          "#{owner} must be text, or a list of text in which nil and false are left out, as in " <>
            ~s|class={["p-4", @on && "bg-red-500"]}; it has #{Hob.ValueKind.name(other)}|
  end

  @doc "The classes that stand for one value, as `flex-col`."
  @spec fixed() :: [String.t()]
  def fixed, do: Map.keys(@fixed)

  @doc """
  What to do with a class hob doesn't know: `config :hob, :unknown_classes`. Without it `:warn` in
  development, and `:keep` elsewhere. `written?` is for a class that stands in a template, of which the
  compiler warns everywhere.
  """
  @spec policy(boolean()) :: :keep | :warn | :error
  def policy(written? \\ false) do
    case Application.get_env(:hob, :unknown_classes) do
      nil ->
        if written?, do: :warn, else: default_unknown_class_policy()

      policy when policy in [:keep, :warn, :error] ->
        policy

      policy ->
        raise ArgumentError,
              "expected :hob, :unknown_classes to be :keep, :warn, or :error; got: #{inspect(policy)}"
    end
  end

  @doc "Applies the configured warning or error policy to unsupported classes."
  @spec handle_unknown!([String.t()]) :: :ok
  def handle_unknown!([]), do: :ok

  def handle_unknown!(classes) when is_list(classes) do
    case policy() do
      :keep -> :ok
      :warn -> Logger.warning(unknown_message(classes))
      :error -> raise ArgumentError, unknown_message(classes)
    end
  end

  defp unknown_message(classes), do: Enum.map_join(classes, "\n", &UnknownClass.message/1)

  defp default_unknown_class_policy do
    if Code.ensure_loaded?(Mix) and Mix.env() == :dev, do: :warn, else: :keep
  end

  defp cached(classes) do
    table = ensure_cache()

    case :ets.lookup(table, classes) do
      [{^classes, result}] -> {:ok, result}
      [] -> :error
    end
  end

  defp cache(classes, result) do
    table = ensure_cache()
    if :ets.info(table, :size) < @cache_limit, do: :ets.insert(table, {classes, result})
    result
  end

  defp ensure_cache do
    case :ets.whereis(@cache_table) do
      :undefined -> new_cache()
      table -> table
    end
  end

  # A table goes when the process that created it exits, and the first caller is often a
  # short-lived one (a test, a runtime that stops): another process could look it up
  # just as it went (`:ets.lookup` badarg mid-render). The table gets a process of its own
  # that lives as long as the VM; hibernated, nothing of this module stays on its stack,
  # so reloading the module doesn't kill it.
  defp new_cache do
    caller = self()
    ref = make_ref()

    spawn(fn ->
      created =
        try do
          :ets.new(@cache_table, [:named_table, :set, :public, read_concurrency: true])
        rescue
          # Another caller's owner made it first.
          ArgumentError -> nil
        end

      send(caller, {ref, :ready})
      if created, do: Process.hibernate(Process, :sleep, [:infinity])
    end)

    receive do
      {^ref, :ready} -> :ets.whereis(@cache_table)
    end
  end

  defp normalize_binary(classes) do
    tokens = String.split(classes, ~r/\s+/, trim: true)
    {dark, plain} = Enum.split_with(tokens, &dark?/1)
    light = Enum.reduce(plain, %{style: [], unknown: []}, &normalize_token/2)
    %{unknown: unknown} = over = Enum.reduce(dark, light, &dark_token/2)
    style = finished(light.style)
    style = if dark == [], do: style, else: style ++ [dark: finished(over.style)]
    %{style: style, unknown: Enum.reverse(unknown)}
  end

  defp finished(style), do: style |> spaced() |> Enum.reverse()

  # `dark:` stands before or after a state.
  defp dark?(class), do: class |> String.split(":") |> Enum.drop(-1) |> Enum.member?("dark")

  defp dark_token(token, acc) do
    {variants, [class]} = token |> String.split(":") |> Enum.split(-1)
    variants = List.delete(variants, "dark")
    alone = normalize_token(Enum.join(variants ++ [class], ":"), %{style: [], unknown: []})

    case alone do
      %{style: [_ | _] = style, unknown: []} ->
        cond do
          # A group is there in both modes or in none.
          Keyword.has_key?(style, :group) -> unknown(acc, token)
          variants == [] -> over_light(acc, style)
          true -> dark_state(acc, style[:states], token)
        end

      # `dark:w-auto` only takes something away.
      %{style: [], unknown: []} when variants == [] ->
        normalize_token(class, acc)

      _unknown ->
        unknown(acc, token)
    end
  end

  defp over_light(acc, style) do
    hidden = Enum.flat_map(style, fn {key, _value} -> Map.get(@parts, key, []) end)
    acc = update_in(acc.style, &Keyword.drop(&1, hidden))
    Enum.reduce(style, acc, fn {key, value}, acc -> put_style(acc, key, value) end)
  end

  defp dark_state(acc, states, token) do
    [{state, refinement}] = Map.to_list(states)

    case put_state(Keyword.get(acc.style, :states, %{}), state, refinement) do
      {:ok, states} -> put_style(acc, :states, states)
      :error -> unknown(acc, token)
    end
  end

  # `space-y-4` is a gap, and so needs a column. Where a template gives the element no display, it is one.
  defp spaced(style) do
    case {Keyword.pop(style, :space), style[:display]} do
      {{nil, style}, _display} ->
        style

      {{_space, style}, display} when display != nil ->
        style

      {{direction, style}, nil} ->
        Keyword.merge([flex_direction: direction, display: :flex], style)
    end
  end

  defp normalize_token(class, acc) do
    case String.split(class, ":", parts: 2) do
      [variant, inner] -> state_class(acc, class, variant, inner)
      [_plain] -> normalize_class(class, acc)
    end
  end

  defp state_class(acc, class, variant, inner) do
    with {:ok, state} <- state_variant(variant),
         {:ok, refinement} <- state_refinement(inner),
         {:ok, states} <- put_state(Keyword.get(acc.style, :states, %{}), state, refinement) do
      put_style(acc, :states, states)
    else
      :error -> unknown(acc, class)
    end
  end

  defp state_variant("group-hover/" <> name), do: named_group(:group_hover, name)
  defp state_variant("group-active/" <> name), do: named_group(:group_active, name)
  defp state_variant(variant), do: Map.fetch(@state_variants, variant)

  defp named_group(state, name),
    do: if(StateStyle.group_name?(name), do: {:ok, {state, name}}, else: :error)

  # A variant's class, normalized alone: it must set paint properties only.
  defp state_refinement(class) do
    case normalize_class(class, %{style: [], unknown: []}) do
      %{style: [_ | _] = style, unknown: []} ->
        if Keyword.keys(style) -- StateStyle.properties() == [],
          do: {:ok, Map.new(style)},
          else: :error

      _other ->
        :error
    end
  end

  # gpui follows one group per group state, so a second group for it is refused.
  defp put_state(states, state, refinement) do
    kind = group_kind(state)

    if kind && Enum.any?(Map.keys(states), &(&1 != state and group_kind(&1) == kind)) do
      :error
    else
      {:ok, Map.update(states, state, refinement, &Map.merge(&1, refinement))}
    end
  end

  defp group_kind({kind, _name}), do: kind
  defp group_kind(kind) when kind in [:group_hover, :group_active], do: kind
  defp group_kind(_state), do: nil

  defp normalize_class(class, acc) do
    case @fixed do
      %{^class => {key, value}} -> put_style(acc, key, value)
      _valued_or_unknown -> valued_class(class, acc)
    end
  end

  defp valued_class("group/" <> name = class, acc) do
    if StateStyle.group_name?(name), do: put_style(acc, :group, name), else: unknown(acc, class)
  end

  defp valued_class("basis-" <> value, acc), do: length_value(acc, :flex_basis, value)

  defp valued_class("border-x-" <> width, acc),
    do: border(acc, :border_x_width, "border-x-", width)

  defp valued_class("border-y-" <> width, acc),
    do: border(acc, :border_y_width, "border-y-", width)

  defp valued_class("border-t-" <> width, acc),
    do: border(acc, :border_top_width, "border-t-", width)

  defp valued_class("border-r-" <> width, acc),
    do: border(acc, :border_right_width, "border-r-", width)

  defp valued_class("border-b-" <> width, acc),
    do: border(acc, :border_bottom_width, "border-b-", width)

  defp valued_class("border-l-" <> width, acc),
    do: border(acc, :border_left_width, "border-l-", width)

  defp valued_class("border-" <> value, acc) do
    case parse_border(value) do
      {:ok, px} -> put_style(acc, :border_width, {:px, px})
      :error -> color(acc, :border_color, value, "border-")
    end
  end

  defp valued_class("rounded" <> suffix = class, acc) do
    {key, size} = corners(suffix)

    case rounded_radius(size) do
      {:ok, value} -> put_style(acc, key, value)
      :error -> unknown(acc, class)
    end
  end

  defp valued_class("-inset-x-" <> value, acc),
    do: negative_length(acc, :inset_x, value, "-" <> class_name(:inset_x, value))

  defp valued_class("-inset-y-" <> value, acc),
    do: negative_length(acc, :inset_y, value, "-" <> class_name(:inset_y, value))

  defp valued_class("-inset-" <> value, acc),
    do: negative_length(acc, :inset, value, "-" <> class_name(:inset, value))

  defp valued_class("-m-" <> value, acc),
    do: negative_length(acc, :margin, value, "-" <> class_name(:margin, value))

  defp valued_class("-mx-" <> value, acc),
    do: negative_length(acc, :margin_x, value, "-" <> class_name(:margin_x, value))

  defp valued_class("-my-" <> value, acc),
    do: negative_length(acc, :margin_y, value, "-" <> class_name(:margin_y, value))

  defp valued_class("-mt-" <> value, acc),
    do: negative_length(acc, :margin_top, value, "-" <> class_name(:margin_top, value))

  defp valued_class("-mr-" <> value, acc),
    do: negative_length(acc, :margin_right, value, "-" <> class_name(:margin_right, value))

  defp valued_class("-mb-" <> value, acc),
    do: negative_length(acc, :margin_bottom, value, "-" <> class_name(:margin_bottom, value))

  defp valued_class("-ml-" <> value, acc),
    do: negative_length(acc, :margin_left, value, "-" <> class_name(:margin_left, value))

  defp valued_class("-top-" <> value, acc),
    do: negative_length(acc, :top, value, "-" <> class_name(:top, value))

  defp valued_class("-right-" <> value, acc),
    do: negative_length(acc, :right, value, "-" <> class_name(:right, value))

  defp valued_class("-bottom-" <> value, acc),
    do: negative_length(acc, :bottom, value, "-" <> class_name(:bottom, value))

  defp valued_class("-left-" <> value, acc),
    do: negative_length(acc, :left, value, "-" <> class_name(:left, value))

  defp valued_class("inset-x-" <> value, acc), do: position_length(acc, :inset_x, value)
  defp valued_class("inset-y-" <> value, acc), do: position_length(acc, :inset_y, value)
  defp valued_class("inset-" <> value, acc), do: position_length(acc, :inset, value)
  defp valued_class("top-" <> value, acc), do: position_length(acc, :top, value)
  defp valued_class("right-" <> value, acc), do: position_length(acc, :right, value)
  defp valued_class("bottom-" <> value, acc), do: position_length(acc, :bottom, value)
  defp valued_class("left-" <> value, acc), do: position_length(acc, :left, value)
  defp valued_class("gap-x-" <> value, acc), do: spacing(acc, :gap_x, value)
  defp valued_class("gap-y-" <> value, acc), do: spacing(acc, :gap_y, value)
  defp valued_class("gap-" <> value, acc), do: spacing(acc, :gap, value)

  defp valued_class("grid-cols-" <> value, acc),
    do: count(acc, :grid_columns, "grid-cols-", value)

  defp valued_class("grid-rows-" <> value, acc), do: count(acc, :grid_rows, "grid-rows-", value)

  defp valued_class("col-span-" <> value, acc),
    do: count(acc, :grid_column_span, "col-span-", value)

  defp valued_class("row-span-" <> value, acc), do: count(acc, :grid_row_span, "row-span-", value)

  defp valued_class("line-clamp-" <> value, acc),
    do: count(acc, :line_clamp, "line-clamp-", value)

  defp valued_class("aspect-" <> value = class, acc) do
    sides = value |> String.trim_leading("[") |> String.trim_trailing("]") |> String.split("/")

    with [width, height] <- sides,
         {width, ""} when width > 0 <- Float.parse(width),
         {height, ""} when height > 0 <- Float.parse(height),
         ratio when ratio > 0.0001 and ratio < 10_000 <- width / height do
      put_style(acc, :aspect_ratio, ratio)
    else
      _no_ratio -> unknown(acc, class)
    end
  end

  defp valued_class("space-x-" <> value, acc), do: space(acc, :gap_x, :row, "space-x-", value)
  defp valued_class("space-y-" <> value, acc), do: space(acc, :gap_y, :column, "space-y-", value)
  defp valued_class("p-" <> value, acc), do: spacing(acc, :padding, value)
  defp valued_class("px-" <> value, acc), do: spacing(acc, :padding_x, value)
  defp valued_class("py-" <> value, acc), do: spacing(acc, :padding_y, value)
  defp valued_class("pt-" <> value, acc), do: spacing(acc, :padding_top, value)
  defp valued_class("pr-" <> value, acc), do: spacing(acc, :padding_right, value)
  defp valued_class("pb-" <> value, acc), do: spacing(acc, :padding_bottom, value)
  defp valued_class("pl-" <> value, acc), do: spacing(acc, :padding_left, value)
  defp valued_class("m-" <> value, acc), do: position_length(acc, :margin, value)
  defp valued_class("mx-" <> value, acc), do: position_length(acc, :margin_x, value)
  defp valued_class("my-" <> value, acc), do: position_length(acc, :margin_y, value)
  defp valued_class("mt-" <> value, acc), do: position_length(acc, :margin_top, value)
  defp valued_class("mr-" <> value, acc), do: position_length(acc, :margin_right, value)
  defp valued_class("mb-" <> value, acc), do: position_length(acc, :margin_bottom, value)
  defp valued_class("ml-" <> value, acc), do: position_length(acc, :margin_left, value)
  defp valued_class("w-" <> value, acc), do: length_value(acc, :width, value)
  defp valued_class("h-" <> value, acc), do: length_value(acc, :height, value)
  defp valued_class("min-w-" <> value, acc), do: length_value(acc, :min_width, value)
  defp valued_class("max-w-" <> value, acc), do: length_value(acc, :max_width, value)
  defp valued_class("min-h-" <> value, acc), do: length_value(acc, :min_height, value)
  defp valued_class("max-h-" <> value, acc), do: length_value(acc, :max_height, value)

  defp valued_class("size-auto", acc), do: acc |> without(:width) |> without(:height)

  defp valued_class("size-" <> value, acc) do
    case parse_length(value) do
      {:ok, length} -> acc |> put_style(:width, length) |> put_style(:height, length)
      :error -> unknown(acc, "size-#{value}")
    end
  end

  defp valued_class("bg-" <> color, acc), do: color(acc, :background, color, "bg-")
  defp valued_class("text-" <> size_or_color, acc), do: text(size_or_color, acc)
  defp valued_class("leading-" <> value, acc), do: line_height(value, acc)
  defp valued_class("opacity-" <> value, acc), do: opacity(value, acc)
  defp valued_class(class, acc), do: unknown(acc, class)

  defp text(value, acc) do
    cond do
      Map.has_key?(@text_sizes, value) ->
        put_style(acc, :font_size, {:px, Map.fetch!(@text_sizes, value)})

      match?({:ok, _value}, parse_arbitrary_px(value)) ->
        {:ok, px} = parse_arbitrary_px(value)
        put_style(acc, :font_size, {:px, px})

      true ->
        color(acc, :color, value, "text-")
    end
  end

  defp border(acc, side, prefix, width) do
    case parse_border(width) do
      {:ok, px} -> put_style(acc, side, {:px, px})
      :error -> unknown(acc, prefix <> width)
    end
  end

  # A width is a number of pixels, and not of steps as elsewhere.
  defp parse_border(width) do
    case Integer.parse(width) do
      {px, ""} when px in 0..1000 -> {:ok, px / 1}
      _no_number -> parse_size(width)
    end
  end

  # A number is steps of 4 pixels here too.
  defp line_height(value, acc) do
    case {Map.fetch(@line_heights, value), parse_spacing(value)} do
      {{:ok, px}, _number} -> put_style(acc, :line_height, {:px, px})
      {:error, {:ok, px}} -> put_style(acc, :line_height, {:px, px})
      {:error, :error} -> unknown(acc, "leading-#{value}")
    end
  end

  defp opacity("[" <> _rest = value, acc) do
    case parse_arbitrary_number(value) do
      {:ok, opacity} when opacity >= 0.0 and opacity <= 1.0 ->
        put_style(acc, :opacity, opacity)

      _other ->
        unknown(acc, "opacity-#{value}")
    end
  end

  defp opacity(value, acc) do
    case Integer.parse(value) do
      {opacity, ""} when opacity in 0..100 -> put_style(acc, :opacity, opacity / 100)
      _other -> unknown(acc, "opacity-#{value}")
    end
  end

  defp color(acc, key, value, prefix) do
    with {:ok, color_name, alpha} <- split_color_alpha(value),
         {:ok, color} <- fetch_color(color_name),
         {:ok, color} <- apply_color_alpha(color, alpha) do
      put_style(acc, key, color)
    else
      :error -> unknown(acc, prefix <> value)
    end
  end

  defp split_color_alpha(value) do
    case String.split(value, "/", parts: 2) do
      [color] -> {:ok, color, nil}
      [color, alpha] -> parse_color_alpha(color, alpha)
    end
  end

  defp parse_color_alpha(color, alpha) do
    case Integer.parse(alpha) do
      {percentage, ""} when percentage in 0..100 -> {:ok, color, percentage}
      _other -> :error
    end
  end

  defp fetch_color(value) do
    with :error <- Hob.Tailwind.Palette.fetch(value),
         :error <- theme_color(value),
         do: parse_arbitrary_color(value)
  end

  # The name stays one until it is drawn: its colour depends on the theme.
  defp theme_color(value) do
    with {:ok, color} <- Hob.Theme.fetch(value), do: {:ok, {:theme, color, 100}}
  end

  defp parse_arbitrary_color("[#" <> rest) do
    case String.split(rest, "]", parts: 2) do
      [hex, ""] when byte_size(hex) in [3, 4, 6, 8] -> parse_hex_color(hex)
      _other -> :error
    end
  end

  defp parse_arbitrary_color(_value), do: :error

  defp parse_hex_color(hex) do
    expanded =
      case String.graphemes(hex) do
        [r, g, b] -> r <> r <> g <> g <> b <> b
        [r, g, b, a] -> r <> r <> g <> g <> b <> b <> a <> a
        _long_form -> hex
      end

    case Base.decode16(expanded, case: :mixed) do
      {:ok, <<rgb::24>>} -> {:ok, {:rgb, rgb}}
      {:ok, <<rgba::32>>} -> {:ok, {:rgba, rgba}}
      _other -> :error
    end
  end

  defp apply_color_alpha(color, nil), do: {:ok, color}
  defp apply_color_alpha({:theme, color, 100}, percentage), do: {:ok, {:theme, color, percentage}}

  defp apply_color_alpha({:rgb, rgb}, percentage),
    do: {:ok, {:rgba, Bitwise.bsl(rgb, 8) + alpha_channel(percentage)}}

  defp apply_color_alpha({:rgba, rgba}, percentage) do
    alpha = Bitwise.band(rgba, 0xFF)
    adjusted = round(alpha * percentage / 100)
    {:ok, {:rgba, Bitwise.band(rgba, 0xFFFFFF00) + adjusted}}
  end

  defp alpha_channel(percentage), do: round(255 * percentage / 100)

  defp spacing(acc, key, value) do
    case parse_spacing(value) do
      {:ok, px} -> put_style(acc, key, {:px, px})
      :error -> unknown(acc, class_name(key, value))
    end
  end

  defp space(acc, key, direction, prefix, value) do
    case parse_spacing(value) do
      {:ok, px} -> acc |> put_style(key, {:px, px}) |> put_style(:space, direction)
      :error -> unknown(acc, prefix <> value)
    end
  end

  # More columns than anybody sees would only take time to lay out.
  defp count(acc, key, prefix, value) do
    case Integer.parse(value) do
      {number, ""} when number in 1..1000 -> put_style(acc, key, number)
      _other -> unknown(acc, prefix <> value)
    end
  end

  defp position_length(acc, key, "-" <> value),
    do: negative_length(acc, key, value, class_name(key, "-" <> value))

  defp position_length(acc, key, value) do
    case parse_position_length(value) do
      {:ok, length} -> put_style(acc, key, length)
      :error -> unknown(acc, class_name(key, value))
    end
  end

  # `class` is the whole class as written, for reporting.
  defp negative_length(acc, key, value, class) do
    case parse_position_length(value) do
      {:ok, {:px, px}} -> put_style(acc, key, {:px, -px})
      {:ok, {:fraction, fraction}} -> put_style(acc, key, {:fraction, -fraction})
      _other -> unknown(acc, class)
    end
  end

  defp parse_position_length("full"), do: {:ok, :full}

  defp parse_position_length("[" <> _rest = value), do: parse_arbitrary_length(value)

  defp parse_position_length(value), do: parse_length(value)

  # As large as what is in it, which is what an element is without the class.
  defp length_value(acc, key, "auto") when key in [:width, :height, :min_width, :min_height],
    do: without(acc, key)

  defp length_value(acc, key, "none") when key in [:max_width, :max_height], do: without(acc, key)

  defp length_value(acc, key, name)
       when is_map_key(@widths, name) and key not in [:height, :min_height, :max_height],
       do: put_style(acc, key, {:px, @widths[name]})

  defp length_value(acc, key, value) do
    case parse_length(value) do
      {:ok, length} -> put_style(acc, key, length)
      :error -> unknown(acc, class_name(key, value))
    end
  end

  defp class_name(key, value) do
    prefix =
      %{
        inset: "inset",
        inset_x: "inset-x",
        inset_y: "inset-y",
        top: "top",
        right: "right",
        bottom: "bottom",
        left: "left",
        gap: "gap",
        gap_x: "gap-x",
        gap_y: "gap-y",
        padding: "p",
        padding_x: "px",
        padding_y: "py",
        padding_top: "pt",
        padding_right: "pr",
        padding_bottom: "pb",
        padding_left: "pl",
        margin: "m",
        margin_x: "mx",
        margin_y: "my",
        margin_top: "mt",
        margin_right: "mr",
        margin_bottom: "mb",
        margin_left: "ml",
        flex_basis: "basis",
        width: "w",
        height: "h",
        min_width: "min-w",
        max_width: "max-w",
        min_height: "min-h",
        max_height: "max-h"
      }
      |> Map.fetch!(key)

    "#{prefix}-#{value}"
  end

  defp parse_length("full"), do: {:ok, :full}

  defp parse_length("[" <> _rest = value), do: parse_arbitrary_length(value)

  defp parse_length(value) do
    case parse_fraction(value) do
      {:ok, fraction} -> {:ok, {:fraction, fraction}}
      :error -> parse_spacing_length(value)
    end
  end

  defp parse_arbitrary_length(value) do
    case parse_arbitrary(value) do
      {:ok, {:px, number}} -> {:ok, {:px, number}}
      {:ok, {:percent, percentage}} -> {:ok, {:fraction, percentage / 100}}
      :error -> :error
    end
  end

  defp parse_spacing_length(value) do
    case parse_spacing(value) do
      {:ok, px} -> {:ok, {:px, px}}
      :error -> :error
    end
  end

  defp parse_spacing("px"), do: {:ok, 1.0}

  defp parse_spacing(value) do
    case Float.parse(value) do
      {number, ""} when number >= 0.0 and number <= @max_spacing -> {:ok, number * @spacing_unit}
      _other -> parse_arbitrary_px(value)
    end
  end

  defp parse_fraction(value) do
    case String.split(value, "/", parts: 2) do
      [numerator, denominator] ->
        with {numerator, ""} <- Float.parse(numerator),
             {denominator, ""} when denominator > 0.0 <- Float.parse(denominator),
             true <- numerator >= 0.0 and numerator <= denominator do
          {:ok, numerator / denominator}
        else
          _other -> :error
        end

      _other ->
        :error
    end
  end

  defp parse_arbitrary_px(value) do
    case parse_arbitrary(value) do
      {:ok, {:px, px}} -> {:ok, px}
      _other -> :error
    end
  end

  # Of what can't be less than nothing: a border, a corner.
  defp parse_size(value) do
    with {:ok, px} when px < 0 <- parse_arbitrary_px(value), do: :error
  end

  defp parse_arbitrary_number("[" <> rest) do
    with value when value != rest <- String.trim_trailing(rest, "]"),
         {number, ""} <- Float.parse(value) do
      {:ok, number}
    else
      _other -> :error
    end
  end

  defp parse_arbitrary_number(_value), do: :error

  defp parse_arbitrary("[" <> rest) do
    case String.trim_trailing(rest, "]") do
      ^rest ->
        :error

      value ->
        cond do
          String.ends_with?(value, "px") -> parse_unit(value, "px", :px)
          String.ends_with?(value, "rem") -> parse_rem(value)
          String.ends_with?(value, "%") -> parse_unit(value, "%", :percent)
          true -> :error
        end
    end
  end

  defp parse_arbitrary(_value), do: :error

  # 16 pixels, as in a browser with its usual text size. A larger text scales them as all others.
  defp parse_rem(value) do
    with {:ok, {:px, number}} <- parse_unit(value, "rem", :px),
         pixels when abs(pixels) <= @max_length <- number * 16 do
      {:ok, {:px, pixels}}
    else
      _too_large -> :error
    end
  end

  defp parse_unit(value, suffix, unit) do
    value = String.trim_trailing(value, suffix)

    case Float.parse(value) do
      {number, ""} when abs(number) <= @max_length -> {:ok, {unit, number}}
      _other -> :error
    end
  end

  # `-tl-lg`, `-tl`, `-lg` or nothing: which corners, and how round.
  defp corners(suffix) do
    case String.split(suffix, "-", parts: 3) do
      ["", corner, size] when is_map_key(@corners, corner) and size != "" ->
        {@corners[corner], size}

      ["", corner] when is_map_key(@corners, corner) ->
        {@corners[corner], ""}

      ["", size] when size != "" ->
        {:border_radius, size}

      [""] ->
        {:border_radius, ""}

      _no_class ->
        {:border_radius, "-"}
    end
  end

  defp rounded_radius("[" <> _rest = value) do
    case parse_size(value) do
      {:ok, px} -> {:ok, {:px, px}}
      :error -> :error
    end
  end

  defp rounded_radius("full"), do: {:ok, :full}

  defp rounded_radius(size) do
    with {:ok, px} <- Map.fetch(@radii, size), do: {:ok, {:px, px}}
  end

  defp put_style(acc, key, value),
    do: update_in(acc.style, &[{key, value} | Keyword.delete(&1, key)])

  defp without(acc, key), do: update_in(acc.style, &Keyword.delete(&1, key))

  defp unknown(acc, class), do: update_in(acc.unknown, &[class | &1])
end
