defmodule Hob.Template.AssignsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.Template.MissingAssignError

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

      assert %Element{attrs: [title: "Ada", open: true], children: ["Ada", " and ", "Ada"]} =
               ~HOB(<div title={@name} open={@open?}>{@name} and <%= @name %></div>)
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

      assert ~HOB"""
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
             """.children == [2, 4, 6, 3, 4, 5, 3, 1, "ADA", "ada has 3", 2]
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

    test "text that isn't an expression stays text" do
      assert %Element{attrs: [title: "@name"], children: ["ada@name"]} =
               ~HOB(<text title="@name">ada@name</text>)
    end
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
             def used(assigns), do: ~HOB(<text :if={@shown} title={@name}>{@name}</text>)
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

      assert [{^module, _function, _arity, location} | _callers] = stacktrace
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
        ~S|<text title={@name 1 2} />|,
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
