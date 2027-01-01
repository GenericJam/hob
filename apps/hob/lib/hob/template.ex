defmodule Hob.Template do
  @moduledoc """
  HEEx-style template support for Hob.

  This module intentionally reuses Phoenix LiveView's tag parser for the
  HEEx-compatible tokenizer/tree builder, then compiles the parsed tree into
  `%Hob.Element{}` values instead of `%Phoenix.LiveView.Rendered{}`.

  In every expression `@name` is `assigns.name`, as in HEEx, and never a module attribute.
  The template needs a variable `assigns`, which is the argument of `render/1` and of a
  function component. A name that isn't in it raises `Hob.Template.MissingAssignError`,
  which lists the names that are. To use a constant of the module, call a function that
  returns it.

  Lowercase tags are renderer primitives. Native components use `Hob.UI` or
  `Hob.UI.Overlay`; their internal `ui_*` element tags are intentionally not a
  public template surface.

  The attributes, events and slots of both are checked here. A name that a tag or a control doesn't
  have, or a control without one it needs, is a compile error. A package with controls of its own
  gets the same with `Hob.Template.Control`.

  Elements, components and slot entries take the HEEx directives `:if={expr}` (the
  node is rendered only when `expr` is truthy), `:else` (the node is rendered when the
  `:if` sibling right before it is not; `:else :if={expr}` continues the chain),
  `:for={pattern <- enumerable}` (the node is repeated per item; an `:if` on the same
  node filters the items) and, with `:for`, `:key={expr}` (each repeated node's `id`,
  in the attribute's place; a `nil` or repeated key raises `ArgumentError` under Mix's
  dev and test environments, and otherwise logs a warning and renders every item, see
  the templates guide and `config :hob, :strict_keys`).

  `<template>` groups siblings without adding an element: it takes only `:if`,
  `:else` and `:for`, and its children take its place in the parent, so
  `<template :for={crumb <- crumbs}>` repeats a separator and a button per crumb
  inside one flex row.

  A template may have several elements beside each other at its root, and text. It returns them as a
  list then, as one whose root carries `:for` or is a `<template>` does. Of a function component they
  come into the element around it, as if written there. What `render/1` returns is put into one
  `<div class="flex flex-col">`: one below the other, and in a `Hob.Window` it fills the window.

  Each template records, in the module it is compiled in, the `phx-*` events it binds
  by name (`phx-click="save"`, on an element, a component or a slot entry, in a branch
  that may never render included) with their file and line: `bindings/1` lists them,
  and coverage reports (`Hob.Inspector.Coverage`) say where each event never handled
  is bound. A name built in braces (`phx-click={"open-" <> id}`) is known only once
  rendered.
  """

  alias Hob.Element
  alias Hob.Element.Places
  alias Hob.Schema.UnknownAttribute
  alias Hob.Template.Classes
  alias Hob.Template.Control
  alias Hob.Template.Events
  alias Hob.Template.OwnId
  alias Hob.Template.Text
  alias Hob.Template.UnknownTag
  alias Phoenix.LiveView.TagEngine.Parser

  require Logger

  @primitive_tag_lookup Hob.Schema.components()
                        |> Enum.reject(&String.starts_with?(Atom.to_string(&1.tag), "ui_"))
                        |> Map.new(&{Atom.to_string(&1.tag), &1.tag})

  # Those that lay out what is in them, and can scroll it.
  @containers ~w(div button span scroll list item)

  @empty "a ~HOB with nothing in it shows nothing. Where that is meant, write an empty <div />"

  # The caller's variable `assigns`.
  @assigns Macro.var(:assigns, nil)

  @doc "Compiles a HEEx-style Hob template into an element tree."
  defmacro sigil_HOB({:<<>>, meta, [source]}, _modifiers) when is_binary(source) do
    compile(source, __CALLER__, meta)
  end

  @spec compile(String.t(), Macro.Env.t(), keyword()) :: Macro.t()
  def compile(source, caller, meta \\ []) do
    %Parser{nodes: nodes} =
      Parser.parse!(source,
        caller: caller,
        file: caller.file || "nofile",
        line: source_line(meta, caller),
        indentation: Keyword.get(meta, :indentation, 0),
        tag_handler: Hob.Template.Engine,
        strip_eex_comments: true
      )

    nodes = prepare(nodes, :trim, :nothing)

    ast =
      case nodes do
        [node] -> compile_root(node, caller)
        [] -> directive_error!(%{line: source_line(meta, caller)}, caller, @empty)
        # A list also where an `:if` among them gives nothing: what is around them doesn't come and go.
        nodes -> flat_children(nodes, :nothing, caller)
      end

    record_bindings(nodes, caller)

    if assigns?(caller), do: use_assigns(ast), else: ast
  end

  # So that a template that reads no assign causes no warning of an unused variable.
  defp use_assigns(ast) do
    quote do
      _ = unquote(@assigns)
      unquote(ast)
    end
  end

  # Every expression of a template is parsed here.
  defp expression!(source, meta, caller) do
    source
    |> Code.string_to_quoted!(
      file: caller.file || "nofile",
      line: meta.line,
      column: meta.column
    )
    |> Macro.prewalk(&read_assign/1)
  end

  # `@name`, but not `@name value`, as in HEEx.
  defp read_assign({:@, meta, [{name, _meta, context}]}) when is_atom(name) and is_atom(context),
    do: quote(line: meta[:line], do: Hob.Template.__assign__(unquote(name)))

  defp read_assign(ast), do: ast

  @doc false
  # `@name`. A macro, because only where it is expanded is it known whether there is a
  # variable `assigns` and whether this is a guard, where no function can be called.
  defmacro __assign__(name) do
    unless assigns?(__CALLER__), do: no_assigns!(name, __CALLER__)

    case __CALLER__.context do
      nil ->
        quote line: __CALLER__.line,
              do: Hob.Template.__fetch__(unquote(@assigns), unquote(name))

      :guard ->
        quote(do: unquote(@assigns).unquote(name))

      :match ->
        in_a_pattern!(name, __CALLER__)
    end
  end

  @doc false
  @spec __fetch__(term(), atom()) :: term()
  def __fetch__(assigns, name) do
    case assigns do
      %{^name => value} -> value
      _missing -> raise Hob.Template.MissingAssignError, name: name, assigns: assigns
    end
  end

  @spec in_a_pattern!(atom(), Macro.Env.t()) :: no_return()
  defp in_a_pattern!(name, caller) do
    directive_error!(
      [],
      caller,
      "@#{name} can't stand in a pattern. Bind it to a variable before the template, " <>
        "#{name} = assigns.#{name}, and write ^#{name} in the pattern"
    )
  end

  defp assigns?(caller), do: Macro.Env.has_var?(caller, {:assigns, nil})

  @spec no_assigns!(atom(), Macro.Env.t()) :: no_return()
  defp no_assigns!(name, caller) do
    directive_error!(
      [],
      caller,
      "@#{name} in ~HOB is assigns.#{name}, and there is no variable assigns here. Name the " <>
        "function's argument assigns, as in def render(assigns), or set it before the template: " <>
        "assigns = %{#{name}: ...}. ~HOB can't read a module attribute with @; call a function " <>
        "that returns it"
    )
  end

  @bindings_attribute :__hob_template_bindings__

  @typedoc """
  An event a template binds by name: the attribute (`"phx-click"`), the event, the tag
  or component it is on, and where (`file` relative to the directory it was compiled
  from).
  """
  @type binding :: %{
          attr: String.t(),
          event: String.t(),
          tag: String.t(),
          file: String.t(),
          line: pos_integer()
        }

  @doc """
  The events `module`'s templates bind by name (see the module doc), sorted by file and
  line, and those of the components they call (`<Remote.function>`, `<.function>`): each
  called function's templates, and the components those call. `[]` for a module that
  isn't loaded or has no templates.
  """
  @spec bindings(module()) :: [binding()]
  def bindings(module) when is_atom(module) do
    {bindings, _seen} = reach({:module, module}, {[], MapSet.new()})
    bindings |> Enum.uniq() |> Enum.sort_by(&{&1.file, &1.line, &1.attr, &1.event})
  end

  # The bindings of the templates of `{:module, module}` (anywhere in it) or of one
  # component function `{module, function}`, and of the components they call. A function
  # component takes one argument, its assigns.
  defp reach(key, {bindings, seen} = acc) do
    module = key_module(key)

    if MapSet.member?(seen, key) or MapSet.member?(seen, {:module, module}) do
      acc
    else
      entries =
        for {kind, from, value} <- template_entries(module),
            in_scope?(key, from),
            do: {kind, value}

      acc = {for({:binding, binding} <- entries, do: binding) ++ bindings, MapSet.put(seen, key)}
      for {:component, target} <- entries, reduce: acc, do: (acc -> reach(target, acc))
    end
  end

  defp key_module({:module, module}), do: module
  defp key_module({module, _function}), do: module

  defp in_scope?({:module, _module}, _from), do: true
  defp in_scope?({_module, function}, from), do: from == {function, 1}

  defp template_entries(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :__info__, 1),
      do: for({@bindings_attribute, [entry]} <- module.__info__(:attributes), do: entry),
      else: []
  end

  # Persisted in the module the template is compiled in, for `bindings/1` to read from
  # its compiled code: `{:binding, function, binding}` per literal `phx-*` attribute and
  # `{:component, function, {module, function}}` per component called, `function` the
  # `{name, arity}` the template is in (`nil` outside one).
  defp record_bindings(nodes, %Macro.Env{module: module} = caller) do
    if module != nil and Module.open?(module) do
      unless Module.has_attribute?(module, @bindings_attribute),
        do:
          Module.register_attribute(module, @bindings_attribute, accumulate: true, persist: true)

      file = Path.relative_to_cwd(caller.file || "nofile")

      for entry <- node_entries(nodes, file, caller),
          do: Module.put_attribute(module, @bindings_attribute, entry)
    end

    :ok
  end

  defp node_entries(nodes, file, caller),
    do: Enum.flat_map(nodes, &node_entry(&1, file, caller))

  defp node_entry({:block, type, name, attrs, children, meta, _close_meta}, file, caller),
    do: tag_entries(type, name, attrs, meta, file, caller) ++ node_entries(children, file, caller)

  defp node_entry({:self_close, type, name, attrs, meta}, file, caller),
    do: tag_entries(type, name, attrs, meta, file, caller)

  defp node_entry(_text_or_expression, _file, _caller), do: []

  defp tag_entries(type, name, attrs, meta, file, caller) do
    from = caller.function
    fallback = meta_line(meta, caller.line)

    bindings =
      for {"phx-" <> _ = attr, {:string, event, value_meta}, attr_meta} <- attrs, event != "" do
        line = meta_line(attr_meta, meta_line(value_meta, fallback))
        {:binding, from, %{attr: attr, event: event, tag: name, file: file, line: line}}
      end

    case type do
      :remote_component ->
        [{:component, from, remote_component_target(name, caller)} | bindings]

      :local_component ->
        function = compile_time_atom(name)
        module = local_component_module(function, fallback, caller)
        [{:component, from, {module, function}} | bindings]

      _tag_or_slot ->
        bindings
    end
  end

  @local_components :__hob_local_components__

  # `<.name>` is a call to `name/1` as anyone writes it in Elixir, so the module's own functions,
  # private ones too, and the imported ones are found. Here only the module that has it is asked
  # for. A function of the module itself may stand below the template, so whether there is one is
  # known when the module ends.
  defp local_component_module(function, line, caller) do
    case Macro.Env.lookup_import(caller, {function, 1}) do
      [{_kind, module} | _others] ->
        module

      [] ->
        unless Module.has_attribute?(caller.module, @local_components) do
          Module.register_attribute(caller.module, @local_components, accumulate: true)
          Module.put_attribute(caller.module, :before_compile, {__MODULE__, :__components__})
        end

        Module.put_attribute(caller.module, @local_components, {function, line, caller.file})
        caller.module
    end
  end

  @doc false
  # The end of a module with templates: every `<.name>` in them must have its function. Elixir
  # would say so too, but not where to get it.
  @spec __components__(Macro.Env.t()) :: nil
  def __components__(env) do
    env.module
    |> Module.get_attribute(@local_components)
    |> Enum.reverse()
    |> Enum.find(fn {function, _line, _file} ->
      not Module.defines?(env.module, {function, 1})
    end)
    |> case do
      nil -> nil
      {function, line, file} -> no_component!(function, line, file, env)
    end
  end

  @spec no_component!(atom(), pos_integer(), String.t(), Macro.Env.t()) :: no_return()
  defp no_component!(function, line, file, env) do
    raise CompileError,
      file: file,
      line: line,
      description:
        "no component <.#{function}>: neither #{inspect(env.module)} nor what it imports has " <>
          "a function #{function}/1. #{component_hint(function, env)}"
  end

  defp component_hint(function, env) do
    aliased = for {_alias, module} <- env.aliases, do: module

    has_it? = &(Code.ensure_loaded?(&1) and function_exported?(&1, function, 1))
    nearest = Hob.Nearest.find(function, component_names(env))

    cond do
      module = Enum.find([Hob.UI, Hob.UI.Overlay], has_it?) ->
        has_one(module)

      nearest ->
        "Did you mean <.#{nearest}>?"

      module = Enum.find(aliased, has_it?) ->
        has_one(module)

      instead = UnknownTag.instead(Atom.to_string(function), Events.drawn_by(env)) ->
        "In hob, #{instead}"

      true ->
        "Write def #{function}(assigns), or import the module that has it"
    end
  end

  defp has_one(module), do: "#{inspect(module)} has one: write import #{inspect(module)}"

  defp component_names(env) do
    imported =
      for {module, functions} <- env.functions,
          module != Kernel,
          {name, 1} <- functions,
          do: name

    for({name, 1} <- Module.definitions_in(env.module), do: name) ++ imported
  end

  # A heredoc's content starts on the line after the one holding the sigil.
  defp source_line(meta, caller) do
    line = Keyword.get(meta, :line, caller.line)
    if Keyword.has_key?(meta, :indentation), do: line + 1, else: line
  end

  @directives ~w(:if :else :for :key)

  # The variable a keyed `:for` binds each item's key to; the item's `id` reads it.
  @key_var Macro.var(:key, __MODULE__)

  # Compiles sibling nodes in order. An `:if` node and the `:else` nodes right after it
  # become one conditional; everything else compiles on its own.
  defp compile_children(nodes, caller) do
    nodes
    |> Enum.map(&compile_child(&1, caller))
    |> chain_else(caller)
  end

  # A `<template>` at the root gives a list, and has no parent that would put its spaces right.
  defp compile_root(node, caller) do
    [ast] = compile_children([node], caller)

    if spaces?([node]),
      do: quote(do: Hob.Template.Text.resolve(List.flatten(unquote(ast)), :nothing)),
      else: ast
  end

  # Children in one list, for the parent to hold. `beside` is what white space beside an element is.
  defp flat_children(nodes, beside, caller) do
    children = quote(do: List.flatten(unquote(compile_children(nodes, caller))))

    if spaces?(nodes),
      do: quote(do: Hob.Template.Text.resolve(unquote(children), unquote(beside))),
      else: children
  end

  # Words run on in these two. A component may well be a row, and a label is all text.
  defp beside_elements(:tag, name) when name in ["text", "span"], do: :space
  defp beside_elements(_type, _name), do: :nothing

  defp spaces?(nodes) do
    Enum.any?(nodes, fn
      :space -> true
      {:block, :tag, "template", _attrs, children, _open, _close} -> spaces?(children)
      _node -> false
    end)
  end

  # Every node of the template with its white space as `Hob.Template.Text` has it. A `<template>`
  # is no element, so spaces at its ends are between its content and what is around it.
  defp prepare(nodes, ends, beside) do
    nodes
    |> drop_comments(false)
    |> join_texts()
    |> Enum.flat_map(&prepare_node(&1, beside))
    |> drop_spaces(ends, beside)
  end

  # What stands in a comment is text to the parser, or EEx.
  defp drop_comments([{:text, text, meta} | rest], comment?) do
    {text, comment?} = Text.without_comments(text, comment?)
    [{:text, Text.decode(text), meta} | drop_comments(rest, comment?)]
  end

  defp drop_comments([_eex | rest], true), do: drop_comments(rest, true)
  defp drop_comments([node | rest], false), do: [node | drop_comments(rest, false)]
  defp drop_comments([], _comment?), do: []

  defp prepare_node({:text, text, meta}, _beside) do
    for part <- Text.split(text),
        do: if(part == Text.space(), do: :space, else: {:text, part, meta})
  end

  defp prepare_node({:block, type, name, attrs, children, open, close}, beside) do
    children =
      if name == "template",
        do: prepare(children, :keep, beside),
        else: prepare(children, :trim, beside_elements(type, name))

    [{:block, type, name, decode(attrs), children, open, close}]
  end

  defp prepare_node({:self_close, type, name, attrs, meta}, _beside),
    do: [{:self_close, type, name, decode(attrs), meta}]

  defp prepare_node(node, _beside), do: [node]

  defp decode(attrs) do
    Enum.map(attrs, fn
      {name, {:string, value, value_meta}, meta} ->
        {name, {:string, Text.decode(value), value_meta}, meta}

      attr ->
        attr
    end)
  end

  # Leaves out the spaces of which it is known now that they are none.
  defp drop_spaces([:space | rest], :trim, beside), do: drop_spaces(rest, :trim, beside)
  defp drop_spaces(nodes, ends, beside), do: drop_spaces(nodes, nil, ends, beside)

  defp drop_spaces([:space, :space | rest], left, ends, beside),
    do: drop_spaces([:space | rest], left, ends, beside)

  defp drop_spaces([:space], _left, :trim, _beside), do: []

  defp drop_spaces([:space, right | rest], left, ends, beside) do
    elements = Enum.count([left, right], &element?/1)

    if elements == 2 or (elements == 1 and beside == :nothing) or else?(right),
      do: drop_spaces([right | rest], left, ends, beside),
      else: [:space | drop_spaces([right | rest], :space, ends, beside)]
  end

  defp drop_spaces([node | rest], _left, ends, beside),
    do: [node | drop_spaces(rest, node, ends, beside)]

  defp drop_spaces([], _left, _ends, _beside), do: []

  defp element?({:block, _type, name, _attrs, _children, _open, _close}), do: name != "template"
  defp element?({:self_close, _type, _name, _attrs, _meta}), do: true
  defp element?(_node), do: false

  # An `:else` belongs to the `:if` right before it.
  defp else?({:block, _type, _name, attrs, _children, _open, _close}),
    do: List.keymember?(attrs, ":else", 0)

  defp else?({:self_close, _type, _name, attrs, _meta}), do: List.keymember?(attrs, ":else", 0)
  defp else?(_node), do: false

  defp compile_child({:block, type, name, attrs, children, open_meta, close_meta}, caller)
       when type in [:tag, :remote_component, :local_component] do
    {directives, attrs} = split_directives(name, attrs, caller)
    node = {:block, type, name, attrs, children, open_meta, close_meta}
    {directives, compile_element(node, caller)}
  end

  defp compile_child({:self_close, type, name, attrs, meta}, caller)
       when type in [:tag, :remote_component, :local_component] do
    {directives, attrs} = split_directives(name, attrs, caller)
    {directives, compile_element({:self_close, type, name, attrs, meta}, caller)}
  end

  defp compile_child({:text, text, _meta}, _caller), do: {%{}, text}
  defp compile_child(:space, _caller), do: {%{}, Text.space()}

  defp compile_child({:body_expr, expr, meta}, caller),
    do: {%{}, expression!(expr, meta, caller)}

  defp compile_child({:eex, expr, %{opt: ~c"="} = meta}, caller),
    do: {%{}, expression!(expr, meta, caller)}

  defp compile_child({:eex, _expr, meta}, caller), do: eex_error!(meta, caller)
  defp compile_child({:eex_block, _expr, _blocks, meta}, caller), do: eex_error!(meta, caller)

  @spec eex_error!(map(), Macro.Env.t()) :: no_return()
  defp eex_error!(meta, caller) do
    directive_error!(
      meta,
      caller,
      "of EEx, ~HOB takes <%= expression %> only; use :if and :for on an element, or {...}"
    )
  end

  # Folds `{directives, ast}` siblings: an `:if` without `:for` opens a chain, each
  # `:else :if` adds a branch to it and a plain `:else` closes it.
  defp chain_else(children, caller) do
    children
    |> Enum.reduce([], fn
      {%{else: _meta, if: condition} = directives, ast}, [{:chain, branches, :open} | rest]
      when not is_map_key(directives, :for) ->
        [{:chain, [{condition, ast} | branches], :open} | rest]

      {%{else: meta, if: _condition, for: _generator}, _ast}, _acc ->
        directive_error!(
          meta,
          caller,
          ":else takes either :if (else-if) or :for, not both; nest the filtered :for"
        )

      {%{else: _meta} = directives, ast}, [{:chain, branches, :open} | rest] ->
        [{:chain, branches, apply_directives(ast, directives)} | rest]

      {%{else: meta}, _ast}, _acc ->
        directive_error!(
          meta,
          caller,
          ":else must follow a sibling with :if (one without :for, where :if filters the items)"
        )

      {%{if: condition} = directives, ast}, acc when not is_map_key(directives, :for) ->
        [{:chain, [{condition, ast}], :open} | acc]

      {directives, ast}, acc ->
        [{:node, apply_directives(ast, directives)} | acc]
    end)
    |> Enum.reverse()
    |> Enum.map(&finish_chain/1)
  end

  defp finish_chain({:node, ast}), do: ast
  defp finish_chain({:chain, branches, :open}), do: finish_chain({:chain, branches, []})

  # `branches` are last first, so the first `:if` ends up outermost.
  defp finish_chain({:chain, branches, otherwise}) do
    Enum.reduce(branches, otherwise, fn {condition, ast}, otherwise ->
      quote(do: if(unquote(condition), do: unquote(ast), else: unquote(otherwise)))
    end)
  end

  # `<template>` adds no element: its children take its place in the parent.
  defp compile_element({:block, :tag, "template", attrs, children, meta, _close_meta}, caller) do
    fragment_attrs!(attrs, meta, caller)
    quote(do: List.flatten(unquote(compile_children(children, caller))))
  end

  defp compile_element({:self_close, :tag, "template", attrs, meta}, caller) do
    fragment_attrs!(attrs, meta, caller)
    []
  end

  defp compile_element({:block, :tag, name, attrs, children, open_meta, _close_meta}, caller) do
    place = place(name, attrs, open_meta, caller)
    attrs = compile_tag_attrs(name, open_meta, attrs, caller)

    quote do
      %Element{
        type: unquote(tag_atom(name, caller, open_meta)),
        place: unquote(place),
        attrs: unquote(attrs),
        children: unquote(flat_children(children, beside_elements(:tag, name), caller))
      }
    end
  end

  defp compile_element({:self_close, :tag, name, attrs, meta}, caller) do
    place = place(name, attrs, meta, caller)
    attrs = compile_tag_attrs(name, meta, attrs, caller)

    quote do
      %Element{
        type: unquote(tag_atom(name, caller, meta)),
        place: unquote(place),
        attrs: unquote(attrs),
        children: []
      }
    end
  end

  defp compile_element({:block, component_type, name, attrs, children, meta, _close}, caller) do
    {slots, children} = Enum.split_with(children, &slot_node?/1)
    children = drop_spaces(children, :trim, :nothing)
    {attrs, slots} = check_control!({component_type, name, meta}, attrs, slots, children, caller)
    children = flat_children(children, :nothing, caller)
    slots = compile_slots(slots, caller)
    component_call({component_type, name, meta}, attrs, children, slots, caller)
  end

  defp compile_element({:self_close, component_type, name, attrs, meta}, caller) do
    {attrs, []} = check_control!({component_type, name, meta}, attrs, [], [], caller)
    component_call({component_type, name, meta}, attrs, [], [], caller)
  end

  @places :__hob_places__

  # What an element that scrolls, or may, is known by without an ID (`Hob.Element.Places`): the function
  # it stands in, and its number there.
  defp place(tag, attrs, meta, caller) do
    if tag == "scroll" or Classes.scrolls?(attrs),
      do: Places.new(caller, next_place(caller, :scrolls), meta.line)
  end

  # Those of `kind` are counted by themselves, so that one of another kind changes none of them.
  defp next_place(%Macro.Env{module: module, function: function} = caller, kind) do
    if module != nil and Module.open?(module) do
      places = Module.get_attribute(module, @places, %{})
      number = Map.get(places, {kind, function}, 0) + 1
      Module.put_attribute(module, @places, Map.put(places, {kind, function}, number))
      number
    else
      caller.line
    end
  end

  # Takes `:if`, `:else`, `:for` and `:key` out of a node's attributes. `:key` becomes
  # the node's `id`, in its place, read from the key the comprehension binds per item.
  defp split_directives(tag, attrs, caller) do
    validate_unique_attrs!(attrs, caller)

    directives =
      for {name, value, meta} <- attrs, name in @directives, into: %{} do
        {name, {value, meta}}
      end

    for {name, {value, meta}} <- directives,
        name != ":else",
        not match?({:expr, _expr, _meta}, value) do
      directive_error!(
        meta,
        caller,
        "#{name} expects an expression in braces, as in #{name}={...}"
      )
    end

    with %{":else" => {value, meta}} when value != nil <- directives do
      directive_error!(
        meta,
        caller,
        ":else takes no value; put the condition on the :if before it, or use :else :if={...}"
      )
    end

    with %{":key" => {_value, meta}} when tag == "template" <- directives do
      directive_error!(
        meta,
        caller,
        ":key names one element; give each element inside <template> its own id"
      )
    end

    attrs =
      Enum.flat_map(attrs, fn
        {":key", _value, meta} -> [key_as_id(directives, attrs, meta, caller)]
        {name, _value, _meta} when name in @directives -> []
        attr -> [attr]
      end)

    {compile_directives(directives, caller), attrs}
  end

  defp key_as_id(directives, _attrs, meta, caller) when not is_map_key(directives, ":for"),
    do:
      directive_error!(
        meta,
        caller,
        ":key names the items of a :for; add :for={item <- items}"
      )

  defp key_as_id(_directives, attrs, meta, caller) do
    if List.keymember?(attrs, "id", 0),
      do: directive_error!(meta, caller, ":key sets the element's id; give either :key or id")

    {"id", {:quoted, @key_var}, meta}
  end

  defp compile_directives(directives, caller) do
    Enum.reduce(directives, %{}, fn
      {":if", {{:expr, expr, meta}, _attr_meta}}, acc ->
        Map.put(acc, :if, expression!(expr, meta, caller))

      {":for", {{:expr, expr, meta}, attr_meta}}, acc ->
        Map.put(acc, :for, generator!(expr, meta, attr_meta, caller))

      {":else", {nil, attr_meta}}, acc ->
        Map.put(acc, :else, attr_meta)

      {":key", {{:expr, expr, meta}, attr_meta}}, acc ->
        key = expression!(expr, meta, caller)

        location =
          "#{Path.relative_to_cwd(caller.file || "nofile")}:#{meta_line(attr_meta, caller.line)}"

        Map.put(acc, :key, {key, location})
    end)
  end

  # `:for` takes exactly one generator: `pattern <- enumerable`.
  defp generator!(expr, meta, attr_meta, caller) do
    case expression!("[#{expr}]", %{meta | column: max(meta.column - 1, 1)}, caller) do
      [{:<-, _meta, [_pattern, _enumerable]} = generator] ->
        generator

      [{:<-, _meta, [_pattern, _enumerable]} | rest] ->
        description =
          if Enum.any?(rest, &match?({:<-, _meta, [_pattern, _enumerable]}, &1)),
            do: ":for takes one generator (item <- items); nest elements to repeat over several",
            else:
              ":for takes one generator and no filters; filter with :if beside it, " <>
                "as in :for={item <- items} :if={item.visible?}"

        directive_error!(attr_meta, caller, description)

      _not_generator ->
        directive_error!(
          attr_meta,
          caller,
          ":for expects a generator, as in :for={item <- items}; got: #{expr}"
        )
    end
  end

  defp fragment_attrs!([], _meta, _caller), do: :ok

  defp fragment_attrs!([{name, _value, _attr_meta} | _rest], meta, caller) do
    directive_error!(
      meta,
      caller,
      "<template> only groups its children and takes :if, :else and :for; " <>
        "move #{name} onto an element inside it"
    )
  end

  @doc false
  # A keyed `:for`'s `{key, render}` pairs, as nodes: each `render` gets its item's id,
  # the key as a string. A nil or repeated key raises when keys are strict (the default
  # under Mix's dev and test environments, see `strict_keys?/0`). Otherwise it logs a
  # warning once per template site and every item still renders under a unique id: the
  # first item with a key keeps it, later repeats get the first free `key~2`, `key~3`,
  # ..., and items whose key is nil the first free `nil~1`, `nil~2`, ... (never another
  # item's key or derived id), so components and focusable elements, which need an id,
  # render too.
  @spec __keyed__([{term(), (String.t() -> term())}], String.t()) :: [term()]
  def __keyed__(pairs, location) do
    ids = Enum.map(pairs, fn {key, _render} -> if key != nil, do: to_string(key) end)
    ids = if valid_keys?(ids), do: ids, else: repair_keys(ids, location)
    Enum.zip_with(pairs, ids, fn {_key, render}, id -> render.(id) end)
  end

  defp valid_keys?(ids) do
    Enum.reduce_while(ids, MapSet.new(), fn id, seen ->
      if id == nil or MapSet.member?(seen, id),
        do: {:halt, false},
        else: {:cont, MapSet.put(seen, id)}
    end) != false
  end

  defp repair_keys(ids, location) do
    strict? = strict_keys?()
    taken = ids |> Enum.reject(&is_nil/1) |> MapSet.new()

    {ids, {_seen, _taken, repeated, nils}} =
      Enum.map_reduce(ids, {MapSet.new(), taken, [], 0}, fn
        nil, _acc when strict? ->
          raise ArgumentError,
                ":key evaluated to nil at #{location}; give every item a key, as in :key={item.id}"

        nil, {seen, taken, repeated, nils} ->
          fallback = derived_key("nil", 1, taken)
          {fallback, {seen, MapSet.put(taken, fallback), repeated, nils + 1}}

        id, {seen, taken, repeated, nils} ->
          cond do
            not MapSet.member?(seen, id) ->
              {id, {MapSet.put(seen, id), taken, repeated, nils}}

            strict? ->
              raise ArgumentError,
                    "duplicate :key #{inspect(id)} at #{location}; keys must be unique among the items"

            true ->
              derived = derived_key(id, 2, taken)
              {derived, {seen, MapSet.put(taken, derived), [id | repeated], nils}}
          end
      end)

    warn_keys_once(location, repeated |> Enum.reverse() |> Enum.uniq(), nils)
    ids
  end

  defp derived_key(id, n, taken) do
    derived = "#{id}~#{n}"
    if MapSet.member?(taken, derived), do: derived_key(id, n + 1, taken), else: derived
  end

  defp warn_keys_once(location, repeated, nils) do
    warned = {__MODULE__, :key_warning, location}

    unless :persistent_term.get(warned, false) do
      :persistent_term.put(warned, true)

      problems =
        Enum.reject(
          [
            repeated != [] && "repeats #{Enum.map_join(repeated, ", ", &inspect/1)}",
            nils > 0 && "is nil for #{nils} item(s)"
          ],
          &(&1 == false)
        )

      Logger.warning([
        ":key at ",
        location,
        " ",
        Enum.intersperse(problems, " and "),
        "; repeats were rendered under ids key~2, key~3, ... and nil keys under ids nil~1, ",
        "nil~2, ... ",
        "Keys must be unique and non-nil: this raises where :hob, :strict_keys is true ",
        "(by default under Mix's dev and test environments). Warned once per template."
      ])
    end
  end

  # Whether a nil or repeated `:key` raises: `config :hob, :strict_keys`, by default
  # true when running under Mix in dev or test (as `:unknown_classes` reads Mix's
  # environment), false in a release or `MIX_ENV=prod`.
  defp strict_keys? do
    Application.get_env(
      :hob,
      :strict_keys,
      Code.ensure_loaded?(Mix) and Mix.env() in [:dev, :test]
    )
  end

  defp directive_error!(meta, caller, description) do
    raise CompileError,
      file: caller.file,
      line: meta_line(meta, caller.line),
      description: description
  end

  # `:for` repeats the node and an `:if` beside it filters the items; an `:if` alone
  # (handled by `chain_else/2`) renders the node or nothing. Either way the parent
  # flattens the result into its children, so both read like a hand-written `for`/`if`
  # spliced in with `{...}`.
  defp apply_directives(ast, %{for: generator} = directives) do
    # The `:if` expression is one filter whatever it is: `nil` filters every item out,
    # and a literal list (truthy) is wrapped so `for` doesn't read it as its options.
    filters =
      case Map.fetch(directives, :if) do
        {:ok, condition} when is_list(condition) -> [quote(do: !!unquote(condition))]
        {:ok, condition} -> [condition]
        :error -> []
      end

    case directives do
      %{key: {key, location}} ->
        quote do
          Hob.Template.__keyed__(
            for unquote(generator), unquote_splicing(filters) do
              {unquote(key), fn unquote(@key_var) -> unquote(ast) end}
            end,
            unquote(location)
          )
        end

      _unkeyed ->
        quote(do: for(unquote(generator), unquote_splicing(filters), do: unquote(ast)))
    end
  end

  defp apply_directives(ast, _none), do: ast

  # A control without an id keeps where it is written.
  defp component_call({_type, _name, meta} = called, attrs, children, slots, caller) do
    call = plain_component_call(called, attrs, children, slots, caller)

    case List.keyfind(attrs, "id", 0) do
      {"id", {:own, number, _event}, _meta} ->
        place = Places.new(caller, number, meta_line(meta, caller.line))
        quote(do: Hob.Template.OwnId.written_at(unquote(call), unquote(place)))

      _given ->
        call
    end
  end

  defp plain_component_call({type, name, meta}, attrs, children, slots, caller) do
    line = meta_line(meta, caller.line)
    refuse_children!(attrs, name(type, name), caller)
    if type == :remote_component, do: refuse_unknown_control!(name, meta, caller)

    assigns =
      quote do
        Hob.Template.Component.assigns(
          unquote(compile_attrs(attrs, caller)),
          unquote(children),
          unquote(slots)
        )
      end

    case type do
      :remote_component ->
        {module, function} = remote_component_target(name, caller)
        quote(line: line, do: unquote(module).unquote(function)(unquote(assigns)))

      :local_component ->
        {compile_time_atom(name), [line: line], [assigns]}
    end
  end

  # Of a module that says which controls it has, as `Hob.UI`, another is a mistake. Elixir only warns of it,
  # and the window finds out. `<UI.Button>` is taken for a module of its own.
  defp refuse_unknown_control!(name, meta, caller) do
    {module, function} = remote_component_target(name, caller)
    {outer, control} = named_like_a_module(name, module, function)

    with %{} = controls <- module != caller.module && controls_of(outer),
         false <- component?(module, function) do
      names = Enum.map(Map.keys(controls), &Atom.to_string/1)

      hint =
        cond do
          control in names ->
            "write <.#{control}>, or <#{inspect(outer)}.#{control}>"

          instead = UnknownTag.instead(control, Events.drawn_by(caller)) ->
            instead

          nearest = Hob.Nearest.find(control, names) ->
            "did you mean <#{inspect(outer)}.#{nearest}>?"

          true ->
            "it has #{names |> Enum.sort() |> Enum.join(", ")}"
        end

      directive_error!(meta, caller, "#{inspect(outer)} has no <#{name}>: #{hint}")
    end
  end

  defp component?(module, function) do
    Code.ensure_loaded?(module) and
      (function_exported?(module, function, 1) or macro_exported?(module, function, 1))
  end

  defp named_like_a_module(name, module, :render) do
    last = name |> String.split(".") |> List.last()

    if function_name?(last),
      do: {module, "render"},
      else: {module |> Module.split() |> Enum.drop(-1) |> Module.concat(), Macro.underscore(last)}
  end

  defp named_like_a_module(_name, module, function), do: {module, Atom.to_string(function)}

  # What stands between the tags is the assign `children`, so the attribute would be lost.
  defp refuse_children!(attrs, name, caller) do
    with {name_of_it, _value, meta} <- List.keyfind(attrs, "children", 0),
         do:
           directive_error!(
             meta,
             caller,
             UnknownAttribute.message(name_of_it, "<#{name}>", [], [])
           )
  end

  # A module that says which controls it has (`Hob.Template.Control`) has them checked here, as the
  # lowercase tags are: no window has to find out. Gives the attributes
  # and the slots, with the icons looked up.
  defp check_control!({type, name, meta}, attrs, slots, children, caller) do
    with {prefix, function, %{} = controls} <- controls(type, name, caller),
         %Control{} = control <- controls[function] do
      attrs = own_id(attrs, control, meta, caller)
      twice!(type, function, meta, caller)
      called = "<#{name(type, name)}>"
      others = for {other, its} <- controls, do: {"<#{prefix}#{other}>", its}
      drawn_by = Events.drawn_by(caller)

      control
      |> Control.problem(called, written(attrs, slots, children, drawn_by), others)
      |> control_error!(attrs, slots, meta, caller)

      # On a component of the app, `class` may be anything.
      Classes.check(attrs, caller)

      if function != :field,
        do: Classes.refuse_scrolling(attrs, {called, inside(control)}, caller)

      icon_says_nothing!(control, called, attrs, children, caller)

      slots =
        for slot <- slots do
          {slot_name, attrs, children} = slot_parts(slot)
          called = "<:#{slot_name}> of #{called}"
          control = control.slots[String.to_existing_atom(slot_name)]

          control
          |> Control.problem(called, written(attrs, [], children, drawn_by))
          |> control_error!(attrs, [], slot_meta(slot), caller)

          Classes.check(attrs, caller)
          Classes.refuse_scrolling(attrs, {"<:#{slot_name}>", :inside}, caller)
          put_elem(slot, 3, look_up_icons(attrs, control, called, caller))
        end

      {look_up_icons(attrs, control, called, caller), slots}
    else
      _no_control -> {attrs, slots}
    end
  end

  # An id from where it stands, if it has none and something to tell of. Only for a window: a view has
  # `phx-click`, and always wanted one.
  defp own_id(attrs, control, meta, caller) do
    event =
      (:id in control.required and not List.keymember?(attrs, "id", 0)) && event(attrs, control)

    if event && Events.drawn_by(caller) != :view,
      do: [{"id", {:own, next_place(caller, :controls), event}, meta} | attrs],
      else: attrs
  end

  # The first the control has of those that are written.
  defp event(attrs, control) do
    Enum.find_value(control.attributes, fn name ->
      on = Hob.Event.Tag.attribute(name) || name
      if Hob.Event.Tag.event?(on) and List.keymember?(attrs, Atom.to_string(on), 0), do: on
    end)
  end

  @doc false
  # A macro, because only where it is expanded is it known which variables there are.
  defmacro __own_id__(place, event) do
    event = if OwnId.once?(__CALLER__), do: nil, else: event
    Macro.escape(%OwnId{place: place, event: event})
  end

  # `<.button><.icon name="trash" /></.button>`, which HEEx would take. The button has no name then.
  defp icon_says_nothing!(control, called, attrs, [_ | _] = children, caller) do
    if control.label_between_tags and not List.keymember?(attrs, "label", 0) and
         Enum.all?(children, &icon?/1) do
      directive_error!(
        children |> hd() |> elem(4),
        caller,
        "a #{called} with an icon alone needs a label, which screen readers say and the tooltip " <>
          ~s(shows: <.button icon="trash" label="Delete" size="icon" />)
      )
    end
  end

  defp icon_says_nothing!(_control, _called, _attrs, [], _caller), do: :ok

  defp icon?({:self_close, type, name, _attrs, _meta})
       when type in [:local_component, :remote_component],
       do: name == "icon" or String.ends_with?(name, ".icon")

  defp icon?(_node), do: false

  defp look_up_icons(attrs, control, called, caller) do
    one_icon!(attrs, control, called, caller)
    Enum.map(attrs, &look_up_icon(&1, control, caller))
  end

  # Elixir refuses such a call too, but only after what is said here of the other function's attributes.
  defp twice!(:local_component, function, meta, caller) do
    if caller.module && Module.open?(caller.module) &&
         Module.defines?(caller.module, {function, 1}) do
      [{_kind, module} | _others] = Macro.Env.lookup_import(caller, {function, 1})

      directive_error!(
        meta,
        caller,
        "both this module and its import of #{inspect(module)} have #{function}/1. For your own write " <>
          "import #{inspect(module)}, except: [#{function}: 1]"
      )
    end
  end

  defp twice!(:remote_component, _function, _meta, _caller), do: :ok

  defp one_icon!(attrs, control, called, caller) do
    names = names(control.icons ++ control.icon_files)

    with [{one, _, _}, {other, _, meta} | _] <- Enum.filter(attrs, &(elem(&1, 0) in names)) do
      directive_error!(meta, caller, "a #{called} has both #{one} and #{other}; give it one")
    end
  end

  # An icon whose name stands in the template is a part of the compiled module.
  defp look_up_icon({name, value, _meta} = attr, control, caller) do
    cond do
      name in names(control.icons) -> named_icon(attr, literal(value), control, caller)
      name in names(control.icon_files) -> icon_file(attr, literal(value), caller)
      true -> attr
    end
  end

  defp names(attributes), do: attributes |> List.flatten() |> Enum.map(&Atom.to_string/1)

  defp named_icon(attr, :error, _control, _caller), do: attr

  defp named_icon(attr, {:ok, text}, _control, caller) when is_binary(text),
    do: icon!(attr, Hob.Icon.fetch(text), caller)

  defp named_icon({name, _value, meta} = attr, {:ok, other}, control, caller) do
    if other == nil and name not in names(control.required),
      do: attr,
      else:
        directive_error!(
          meta,
          caller,
          "the name of an icon is a text; it is #{Hob.ValueKind.name(other)}"
        )
  end

  defp icon_file(attr, {:ok, nil}, _caller), do: attr

  defp icon_file(attr, {:ok, path}, caller) when is_binary(path),
    do: icon!(attr, Hob.Icon.read_in(path, caller), caller)

  defp icon_file({name, _value, meta}, _not_a_path, caller) do
    directive_error!(
      meta,
      caller,
      "#{name} takes a path that stands in the template, as in " <>
        "#{name}=\"priv/icons/logo.svg\": the file is read while the app is compiled"
    )
  end

  defp icon!({name, _value, meta}, {:ok, icon}, _caller),
    do: {name, {:quoted, Macro.escape(icon)}, meta}

  defp icon!({_name, _value, meta}, {:error, message}, caller),
    do: directive_error!(meta, caller, message)

  defp literal({:string, text, _meta}), do: {:ok, text}
  # `<.icon name />`
  defp literal(nil), do: {:ok, true}

  defp literal({:expr, code, _meta}) do
    case Code.string_to_quoted(code) do
      {:ok, value} when is_binary(value) or is_atom(value) or is_number(value) -> {:ok, value}
      _an_expression -> :error
    end
  end

  defp literal(_no_text), do: :error

  # Where something that should scroll can stand in a control.
  defp inside(control) do
    cond do
      :reveal in control.attributes ->
        :scrolls

      control.slots != [] or (control.inside != :none and not control.label_between_tags) ->
        :inside

      true ->
        nil
    end
  end

  defp control_error!(nil, _attrs, _slots, _meta, _caller), do: :ok

  defp control_error!({where, message}, attrs, slots, meta, caller) do
    at =
      case where do
        {:attribute, name} ->
          attrs |> List.keyfind(name, 0) |> elem(2)

        {:slot, name} ->
          slots |> Enum.filter(&(slot_name(&1) == name)) |> List.last() |> slot_meta()

        nil ->
          meta
      end

    directive_error!(at, caller, message)
  end

  # What the template says in any case, whatever the assigns are, is told apart from what it may say.
  defp written(attrs, slots, children, drawn_by) do
    # `compile_attrs/2` has the words for directives and for `{...}`.
    attrs = for {name, _, _} = attr <- attrs, is_binary(name), not directive?(name), do: attr
    always = for slot <- slots, always?(slot), do: slot_name(slot)

    %{
      drawn_by: drawn_by,
      attributes: for({name, _value, _meta} <- attrs, do: name),
      fixed: for({name, value, _meta} <- attrs, fixed?(value), do: name),
      slots: Enum.map(slots, &slot_name/1),
      twice: always -- Enum.uniq(always),
      inside?: children != [],
      text?: Enum.any?(children, &match?({:text, _text, _meta}, &1)),
      element?: Enum.any?(children, &(lowercase?(&1) and always?(&1)))
    }
  end

  defp directive?(":" <> _name), do: true
  defp directive?(_name), do: false

  # A literal, and neither nil nor the empty text, which count as not written.
  defp fixed?(nil), do: true
  defp fixed?({:string, text, _meta}), do: text != ""

  defp fixed?({:expr, code, _meta}) do
    case Code.string_to_quoted(code, emit_warnings: false) do
      {:ok, value} -> value not in [nil, ""] and Macro.quoted_literal?(value)
      {:error, _told_when_it_is_compiled} -> false
    end
  end

  defp fixed?(_key), do: false

  defp lowercase?({:block, :tag, name, _attrs, _children, _meta, _close_meta}),
    do: name != "template"

  defp lowercase?({:self_close, :tag, name, _attrs, _meta}), do: name != "template"
  defp lowercase?(_node), do: false

  defp always?({:block, _type, _name, attrs, _children, _meta, _close_meta}), do: always?(attrs)
  defp always?({:self_close, _type, _name, attrs, _meta}), do: always?(attrs)

  defp always?(attrs),
    do: not Enum.any?(attrs, fn {name, _value, _meta} -> name in @directives end)

  defp slot_name(slot), do: slot |> slot_parts() |> elem(0)

  defp name(:local_component, name), do: "." <> name
  defp name(:remote_component, name), do: name

  # What stands before the function's name, the function, and the controls of its module, if it has any.
  defp controls(:local_component, name, caller) do
    function = compile_time_atom(name)

    with [{_kind, module} | _others] <- Macro.Env.lookup_import(caller, {function, 1}),
         do: {".", function, controls_of(module)}
  end

  defp controls(:remote_component, name, caller) do
    {module, function} = remote_component_target(name, caller)
    controls = if module != caller.module, do: controls_of(module)

    # The template has to be compiled again when they change.
    if controls, do: remote_component_target(name, %{caller | function: nil})
    {String.replace_suffix(name, Atom.to_string(function), ""), function, controls}
  end

  defp controls_of(module) do
    with {:module, _module} <- Code.ensure_compiled(module),
         true <- function_exported?(module, :__controls__, 0),
         do: module.__controls__(),
         else: (_no_controls -> nil)
  end

  # A slot entry with `:if`, `:else` or `:for` contributes zero or more entries, so the
  # list is flattened at runtime only then.
  defp compile_slots(slots, caller) do
    entries =
      Enum.map(slots, fn slot ->
        {name, attrs, children} = slot_parts(slot)

        with {_name, _value, meta} <- List.keyfind(attrs, ":key", 0) do
          directive_error!(meta, caller, ":key is not supported on slot entries")
        end

        {directives, attrs} = split_directives(name, attrs, caller)

        entry =
          quote do
            {unquote(compile_time_atom(name)),
             %Hob.Template.Component.Slot{
               attrs: unquote(compile_attrs(attrs, caller)),
               children: unquote(flat_children(children, :nothing, caller))
             }}
          end

        {directives, entry}
      end)

    if Enum.any?(entries, fn {directives, _entry} -> directives != %{} end),
      do: quote(do: List.flatten(unquote(chain_else(entries, caller)))),
      else: Enum.map(entries, &elem(&1, 1))
  end

  defp slot_parts({:block, :slot, name, attrs, children, _open_meta, _close_meta}),
    do: {name, attrs, children}

  defp slot_parts({:self_close, :slot, name, attrs, _meta}), do: {name, attrs, []}

  defp remote_component_target(name, caller) do
    parts = String.split(name, ".")
    last = List.last(parts)

    if function_name?(last) and match?([_, _ | _], parts) do
      module = parts |> Enum.drop(-1) |> expand_component_module(caller)
      {module, compile_time_atom(last)}
    else
      {expand_component_module(parts, caller), :render}
    end
  end

  defp expand_component_module(parts, caller) do
    parts
    |> Enum.map(&compile_time_atom/1)
    |> then(&{:__aliases__, [], &1})
    |> Macro.expand(caller)
  end

  defp slot_meta({:block, :slot, _name, _attrs, _children, meta, _close_meta}), do: meta
  defp slot_meta({:self_close, :slot, _name, _attrs, meta}), do: meta

  defp slot_node?({:self_close, :slot, _name, _attrs, _meta}), do: true
  defp slot_node?({:block, :slot, _name, _attrs, _children, _open_meta, _close_meta}), do: true
  defp slot_node?(_node), do: false

  defp function_name?(<<first, _rest::binary>>), do: first in ?a..?z or first == ?_
  defp function_name?(""), do: false

  defp tag_atom(name, caller, meta) do
    case Map.fetch(@primitive_tag_lookup, name) do
      {:ok, tag} ->
        tag

      :error ->
        description =
          if String.starts_with?(name, "ui_") do
            "native component tag <#{name}> is internal; use #{component_builder(name)}"
          else
            UnknownTag.message(
              name,
              ["template" | Map.keys(@primitive_tag_lookup)],
              Events.drawn_by(caller)
            )
          end

        raise CompileError,
          file: caller.file,
          line: meta_line(meta, caller.line),
          description: description
    end
  end

  defp component_builder("ui_" <> name) when name in ~w(popover tooltip dialog dropdown_menu),
    do: "<Hob.UI.Overlay.#{name}>"

  defp component_builder("ui_" <> name)
       when name in ~w(popover_trigger popover_content tooltip_trigger dialog_trigger dialog_content dropdown_menu_trigger dropdown_menu_item),
       do: "the corresponding Hob.UI.Overlay builder"

  defp component_builder("ui_" <> name), do: "<Hob.UI.#{name}>"

  defp attr_atom("class"), do: :class
  defp attr_atom("label"), do: :label
  defp attr_atom("phx-change"), do: :"phx-change"
  defp attr_atom("phx-click"), do: :"phx-click"
  defp attr_atom("raster"), do: :raster
  defp attr_atom("title"), do: :title
  defp attr_atom("value"), do: :value
  defp attr_atom(name), do: compile_time_atom(name)

  defp compile_time_atom(name) when is_binary(name) do
    if Regex.match?(~r/^[A-Za-z_][A-Za-z0-9_?!-]*$/, name) do
      :erlang.binary_to_atom(name, :utf8)
    else
      raise ArgumentError, "invalid Hob identifier #{inspect(name)}"
    end
  end

  # The names are known here, so a wrong one never gets as far as a window.
  defp compile_tag_attrs(tag, meta, attrs, caller) do
    type = tag_atom(tag, caller, meta)
    compiled = attrs |> compile_attrs(caller) |> normalize_class_attr()
    Classes.check(attrs, caller)
    unless tag in @containers, do: Classes.refuse_scrolling(attrs, {"<#{tag}>", nil}, caller)
    drawn_by = Events.drawn_by(caller)

    for {name, _value, attr_meta} <- attrs,
        message = Hob.Schema.unknown_attribute(type, name, drawn_by),
        do: directive_error!(attr_meta, caller, message)

    compiled
  end

  defp compile_attrs(attrs, caller) do
    validate_unique_attrs!(attrs, caller)

    for {:root, _value, meta} <- attrs do
      directive_error!(
        meta,
        caller,
        "~HOB doesn't take {...} among the attributes; write each one, as in id={@id}"
      )
    end

    for {":let", _value, meta} <- attrs do
      directive_error!(
        meta,
        caller,
        "hob has no :let. What stands in a slot sees the variables around it. A component that has to " <>
          "give something back takes a function: row={fn item -> ~HOB\"...\" end}"
      )
    end

    for {":" <> _ = name, _value, meta} <- attrs do
      directive_error!(
        meta,
        caller,
        "unknown Hob template directive #{name}; supported: :if, :else, :for and :key"
      )
    end

    attrs
    |> Enum.map(fn {name, value, _meta} ->
      {attr_atom(to_string(name)), compile_attr_value(value, caller)}
    end)
  end

  defp validate_unique_attrs!(attrs, caller) do
    attrs
    |> Enum.group_by(fn {name, _value, _meta} -> to_string(name) end)
    |> Enum.each(fn
      {_name, [_attr]} ->
        :ok

      {name, [_first, {_name, _value, meta} | _rest]} ->
        raise CompileError,
          file: caller.file,
          line: meta_line(meta, caller.line),
          description: "duplicate Hob attribute #{inspect(name)}"
    end)
  end

  defp meta_line(%{line: line}, _fallback) when is_integer(line), do: line
  defp meta_line(meta, fallback) when is_list(meta), do: Keyword.get(meta, :line, fallback)
  defp meta_line(_meta, fallback), do: fallback

  # On an element, where it has the same outcome as when it is drawn. What a component is given is its own.
  defp normalize_class_attr(attrs) do
    case Keyword.fetch(attrs, :class) do
      {:ok, class} when is_binary(class) ->
        %{style: style, unknown: unknown} = Hob.Tailwind.normalize(class)

        attrs
        |> Keyword.delete(:class)
        |> put_style_attr(style)
        |> put_unknown_class_attr(unknown)

      _other ->
        attrs
    end
  end

  defp put_style_attr(attrs, []), do: attrs

  # Maps and tuples of more than two elements are not literal quoted expressions, so the
  # normalized style is escaped before it joins the attributes' AST. What `style=` says wins.
  defp put_style_attr(attrs, class_style) do
    class_style = Macro.escape(class_style)

    case Keyword.fetch(attrs, :style) do
      :error ->
        Keyword.put(attrs, :style, class_style)

      {:ok, style} ->
        style =
          if Keyword.keyword?(style),
            do: Hob.Element.over_class(class_style, style),
            else: quote(do: Hob.Element.merge_styles(unquote(class_style), unquote(style)))

        Keyword.put(attrs, :style, style)
    end
  end

  defp put_unknown_class_attr(attrs, []), do: attrs

  defp put_unknown_class_attr(attrs, unknown),
    do: Keyword.put(attrs, :class, Enum.join(unknown, " "))

  # `<UI.input multiline />`
  defp compile_attr_value(nil, _caller), do: true
  defp compile_attr_value({:string, value, _meta}, _caller), do: value
  defp compile_attr_value({:quoted, ast}, _caller), do: ast

  defp compile_attr_value({:own, number, event}, caller) do
    place = OwnId.place(caller, number)
    quote(do: Hob.Template.__own_id__(unquote(place), unquote(event)))
  end

  defp compile_attr_value({:expr, expr, meta}, caller), do: expression!(expr, meta, caller)

  # A comment leaves two texts where it stood. In a `<div>` they would be drawn apart.
  defp join_texts([{:text, left, meta}, {:text, right, _meta} | rest]),
    do: join_texts([{:text, left <> right, meta} | rest])

  defp join_texts([node | rest]), do: [node | join_texts(rest)]
  defp join_texts([]), do: []
end
