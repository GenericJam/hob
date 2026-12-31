defmodule Hob.Template.AssignsTest.Query do
  # As Ecto's macros: the pin says where a value comes in.
  defmacro pinned({:^, _meta, [value]}), do: value
end

defmodule Hob.Template.AssignsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.Template.MissingAssignError

  require Hob.Template.AssignsTest.Query, as: Query

  defmodule Card do
    use Hob.View

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div title={@title}>{@children}{Enum.map(@row, & &1.children)}</div>
      """
    end

    def badge(assigns) do
      ~HOB"""
      <text>{@label}</text>
      """
    end
  end

  def badge(assigns), do: Card.badge(assigns)

  describe "@name is assigns.name in" do
    test "a body, an attribute and <%= %>" do
      assigns = %{name: "Ada", open?: true}

      assert %Element{attrs: attrs, children: ["Ada ", "and ", "Ada"]} =
               ~HOB(<div title={@name} accessibility_disabled={@open?}>{@name} and <%= @name %></div>)

      assert attrs == [title: "Ada", accessibility_disabled: true]
    end

    test "a class and a style known only at run time" do
      assigns = %{class: "p-1", style: [opacity: 0.5]}

      assert ~HOB(<div class={@class} style={@style} />) ==
               ~HOB(<div class={assigns.class} style={assigns.style} />)

      assert ~HOB(<div class="p-1" style={@style} />).attrs[:style][:opacity] == 0.5
    end

    test ":if, :else, :for and :key" do
      assigns = %{on: true, off: false, items: [%{id: 1}, %{id: 2}], skip: 1, prefix: "row-"}

      assert %Element{children: ["yes", %Element{attrs: [id: "row-2"], children: ["2"]}]} =
               ~HOB"""
               <div>
                 <template :if={@off}>no</template>
                 <template :else :if={@on}>yes</template>
                 <text :for={item <- @items} :if={item.id != @skip} :key={"#{@prefix}#{item.id}"}>
                   {to_string(item.id)}
                 </text>
               </div>
               """
               |> trimmed()
    end

    test "a component's attributes and children, and a slot's" do
      assigns = %{name: "Ada", rows: ["a", "b"]}

      assert %Element{attrs: [title: "Ada"], children: [%Element{children: ["Ada"]}, "a", "b"]} =
               ~HOB"""
               <Hob.Template.AssignsTest.Card title={@name}>
                 <.badge label={@name} />
                 <:row :for={row <- @rows} :if={@name == "Ada"}>{row}</:row>
               </Hob.Template.AssignsTest.Card>
               """
    end

    test "functions, captures, comprehensions, guards, pipes and interpolated text" do
      assigns = %{limit: 2, items: [1, 2, 3], user: %{name: "ada"}, upcase: &String.upcase/1}

      element = ~HOB"""
      <div>
        {Enum.map(@items, fn item -> item * @limit end)}
        {Enum.map(@items, &(&1 + @limit))}
        {for item <- @items, item > @limit, do: item}
        {Enum.filter(@items, fn
          item when item < @limit -> true
          _item -> false
        end)}
        {@user.name |> @upcase.()}
        {"#{@user[:name]} has #{length(@items)}"}
        {%{@user | name: @limit}.name}
      </div>
      """

      assert element.children |> Enum.join() |> String.split(" ") ==
               ["246", "345", "3", "1", "ADA", "ada", "has", "3", "2"]
    end

    test "a ~HOB inside an expression, which reads the nearest assigns" do
      assigns = %{name: "outer", rows: [%{name: "a"}, %{name: "b"}]}

      assert %Element{children: [%Element{children: ["outer"]}, %Element{children: inner}]} =
               ~HOB"""
               <div>
                 {if @name, do: ~HOB(<text>{@name}</text>)}
                 <text>{Enum.map(@rows, fn assigns -> ~HOB(<text>{@name}</text>) end)}</text>
               </div>
               """

      assert [%Element{children: ["a"]}, %Element{children: ["b"]}] = inner
    end

    test "a key and a value of a map" do
      # A `case` in a map's key crashes the compiler of OTP 29.1.
      assigns = %{k: :a, v: 1, k2: :b, v2: 2}

      assert %Element{attrs: [title: "%{a: 1}"], children: [%{a: 1}, %{a: 1, b: 2}]} =
               ~HOB"""
               <div title={inspect(%{@k => @v})}>
                 {%{@k => @v}}
                 {%{@k => @v, @k2 => @v2}}
               </div>
               """
    end

    test "a pin that a macro reads, which gets it as a pin" do
      assigns = %{id: 7}
      assert ~HOB|<text>{Query.pinned(^@id)}</text>|.children == [7]
    end

    test "text that isn't an expression stays text" do
      assert %Element{attrs: [title: "@name"], children: ["ada@name"]} =
               ~HOB(<div title="@name">ada@name</div>)
    end
  end

  test "a comment draws nothing" do
    assigns = %{a: "a", on: false}

    assert ~HOB(<text><%!-- @x --%>ok</text>).children == ["ok"]
    assert ~HOB(<text><%!-- @x --%><%= @a %></text>).children == ["a"]
    assert ~HOB(<text><%!-- @x --%></text>).children == []
    assert ~HOB(<div>one <%!-- @x --%>text</div>).children == ["one text"]

    assert %Element{type: :div, children: [%Element{children: ["else"]}]} =
             ~HOB"""
             <%!-- before the root --%>
             <div title="t">
               <text :if={@on}>if</text>
               <%!-- between the two --%>
               <text :else>else</text>
             </div>
             """
  end

  property "an expression means the same with @ as with assigns." do
    check all(code <- expression(), a <- integer(), b <- integer()) do
      binding = [assigns: %{a: a, b: b}]
      at = "import Hob.Template; ~HOB|<text>{#{code}}</text>|"
      dot = String.replace(at, "@", "assigns.")

      assert {%Element{} = element, _binding} = Code.eval_string(at, binding)
      assert {^element, _binding} = Code.eval_string(dot, binding)
    end
  end

  test "a module attribute of the same name is never read" do
    {[{module, _binary}], _diagnostics} =
      compile("""
      @name "attribute"
      def attribute, do: @name
      def render(assigns), do: ~HOB(<text>{@name}</text>)
      """)

    assert %Element{children: ["assign"]} = module.render(%{name: "assign"})
    assert_raise MissingAssignError, fn -> module.render(%{}) end
  end

  test "right templates compile without a warning" do
    assert {_modules, []} =
             compile("""
             def used(assigns), do: ~HOB(<div :if={@shown} title={@name}>{@name}</div>)
             def unused(assigns), do: ~HOB(<text>nothing read</text>)
             def nested(assigns), do: ~HOB(<div>{for _n <- [1], do: ~HOB|<text>a</text>|}</div>)

             def known do
               assigns = %{name: "Ada"}
               ~HOB(<text>{@name}</text>)
             end

             def without, do: ~HOB(<text>static</text>)
             def ignored(_assigns), do: ~HOB(<text>static</text>)
             """)
  end

  describe "an assign that isn't there" do
    test "is named, with the nearest one and those there are, and without a value" do
      assigns = %{:title => "secret", :body => "secret", "secret" => 1}
      error = assert_raise MissingAssignError, fn -> ~HOB(<text>{@titel}</text>) end

      assert error.name == :titel
      assert error.keys == [:body, :title]
      message = Exception.message(error)
      assert message =~ "@titel"
      assert message =~ "Did you mean @title?"
      assert message =~ "There are :body, :title."
      refute inspect(error) =~ "secret"
    end

    test "gets no suggestion when nothing is near" do
      assigns = %{body: ""}
      error = assert_raise MissingAssignError, fn -> ~HOB(<text>{@count}</text>) end
      refute Exception.message(error) =~ "Did you mean"

      assigns = %{}
      error = assert_raise MissingAssignError, fn -> ~HOB(<text>{@count}</text>) end
      assert Exception.message(error) =~ "There are none."
    end

    test "raises in quoted code too" do
      assigns = %{}

      assert_raise MissingAssignError, fn ->
        ~HOB|<text>{inspect(quote(do: unquote(@gone)))}</text>|
      end
    end

    test "as an atom, but as a string, says so" do
      assigns = %{"name" => "secret", :"nam e" => 1}
      error = assert_raise MissingAssignError, fn -> ~HOB(<text>{@name}</text>) end

      message = Exception.message(error)
      assert message =~ ~s(There is a string key "name"; @name reads the atom :name.)
      refute message =~ "Did you mean"
      refute inspect(error) =~ "secret"
    end

    test "of a struct leaves out :__struct__" do
      assigns = %URI{}
      error = assert_raise MissingAssignError, fn -> ~HOB(<text>{@struct}</text>) end
      refute :__struct__ in error.keys
      refute Exception.message(error) =~ "__struct__"
    end

    test "because the assigns are no map says what they are, without a value" do
      for {assigns, kind} <- [
            {[name: "secret"], "a keyword list"},
            {["secret"], "a list"},
            {nil, "nil"},
            {"secret", "text"},
            {{:secret}, "a tuple"}
          ] do
        error = assert_raise MissingAssignError, fn -> ~HOB(<text>{@name}</text>) end
        assert Exception.message(error) =~ "must be a map, as %{name: ...}. They are #{kind}."
        refute inspect(error) =~ "secret"
      end
    end

    test "is reported at its line of the template" do
      {[{module, _binary}], _diagnostics} =
        compile("""
        def render(assigns) do
          ~HOB\"\"\"
          <div>
            <text>a</text>
            <text>{Enum.map([1], fn _one -> @gone end)}</text>
          </div>
          \"\"\"
        end
        """)

      stacktrace =
        try do
          module.render(%{})
        rescue
          MissingAssignError -> __STACKTRACE__
        end

      assert {^module, _function, _arity, location} =
               Enum.find(stacktrace, &(elem(&1, 0) == module))

      assert location[:file] == ~c"assigns_probe.ex"
      assert location[:line] == 7
    end
  end

  describe "a compile error" do
    test "says what to write where there is no variable assigns, at the line" do
      error =
        assert_raise CompileError, fn ->
          compile("""
          @colour "red"
          def render(_assigns) do
            ~HOB\"\"\"
            <div>
              <text>{@colour}</text>
            </div>
            \"\"\"
          end
          """)
        end

      assert %{file: "assigns_probe.ex", line: 7} = error
      assert error.description =~ "@colour"
      assert error.description =~ "no variable assigns"
      assert error.description =~ "def render(assigns)"
      assert error.description =~ "assigns = %{colour: ...}"
      assert error.description =~ "module attribute"
    end

    test "for @name in a pattern says to bind it first" do
      for code <- [
            "for @x <- [1], do: 1",
            "case 1 do @x -> 1 end",
            "(fn {@x, _} -> 1 end).({1, 2})"
          ] do
        error =
          assert_raise CompileError, fn ->
            compile("def render(assigns), do: ~HOB|<text>{#{code}}</text>|")
          end

        assert %{file: "assigns_probe.ex", line: 3} = error
        assert error.description =~ "@x can't stand in a pattern"
        assert error.description =~ "x = assigns.x, and write ^x"
      end
    end

    test "for the EEx that isn't taken" do
      for source <- ["<% @name %>", "<%= if @name do %>a<% end %>"] do
        error =
          assert_raise CompileError, fn ->
            compile("""
            def render(assigns) do
              ~HOB|<text>#{source}</text>|
            end
            """)
          end

        assert %{file: "assigns_probe.ex", line: 4} = error
        assert error.description =~ "takes <%= expression %> only"
      end
    end

    test "for an expression that doesn't parse names the file and the line" do
      mistakes = [
        ~S|<text>{@name 1 2}</text>|,
        ~S|<div title={@name 1 2} />|,
        ~S|<text :if={@name 1 2} />|,
        ~S|<text :for={a <- @names 1 2} />|,
        ~S|<text :for={a <- @names} :key={a 1 2} />|,
        ~S|<text><%= @name 1 2 %></text>|
      ]

      for mistake <- mistakes do
        error =
          assert_raise SyntaxError, fn ->
            compile("""
            def render(assigns) do
              ~HOB\"\"\"
              <div>
                #{mistake}
              </div>
              \"\"\"
            end
            """)
          end

        assert %{file: "assigns_probe.ex", line: 6} = error
      end
    end
  end

  # An expression over @a and @b, as source text.
  defp expression do
    one_of([member_of(["@a", "@b"]), map(integer(), &"(#{&1})")])
    |> tree(fn inner ->
      one_of([
        map({inner, inner}, fn {a, b} -> "(#{a} + #{b})" end),
        map({inner, inner, inner}, fn {a, b, c} -> "if(#{a} > #{b}, do: #{c}, else: @a)" end),
        map({inner, inner}, fn {a, b} -> "(fn n -> n - #{a} end).(#{b})" end),
        map({inner, inner}, fn {a, b} -> "Enum.sum(for n <- [#{a}, #{b}], do: n + @b)" end),
        map(inner, fn a -> ~s[String.length("\#{#{a}}")] end),
        map({inner, inner}, fn {a, b} -> "%{k: #{a}, l: {#{b}, @a}}.k" end)
      ])
    end)
  end

  defp compile(body) do
    Code.with_diagnostics(fn ->
      Code.compile_string(
        """
        defmodule Hob.Template.AssignsTest.Probe#{System.unique_integer([:positive])} do
          import Hob.Template, only: [sigil_HOB: 2]
        #{body}
        end
        """,
        "assigns_probe.ex"
      )
    end)
  end

  defp trimmed(%Element{children: children} = element),
    do: %{
      element
      | children: Enum.map(children, &if(is_binary(&1), do: String.trim(&1), else: &1))
    }
end
