defmodule Hob.Template.UnknownTag do
  @moduledoc "What to say about a lowercase tag that hob doesn't have: most are of HTML."

  alias Hob.Template.Events

  @headings Map.new(1..6, &{"h#{&1}", ~s(write <text class="text-2xl font-bold">)})
  @containers Map.new(
                ~w(article aside fieldset figure footer header li main nav ol section ul body),
                &{&1, "write <div>"}
              )

  @instead Map.merge(
             Map.merge(@headings, @containers),
             %{
               "p" => "write <text>",
               "b" => ~s(write <text class="font-bold">),
               "strong" => ~s(write <text class="font-bold">),
               "em" => "write <text>, or <.rich_text> of Hob.UI for italic words",
               "i" => "write <text>, or <.rich_text> of Hob.UI for italic words",
               "u" => "write <text>, or <.rich_text> of Hob.UI for underlined words",
               "small" => ~s(write <text class="text-sm">),
               "code" => "write <text>, or <.code_viewer> of Hob.UI for a source file",
               "pre" => "write <text>, or <.code_viewer> of Hob.UI for a source file",
               "br" => "give each line a <text> of its own",
               "hr" => "write <.separator> of Hob.UI",
               "a" => {"write <.button> of Hob.UI, or a <div> with ", [:on_click]},
               "label" => "write <text>; a control of Hob.UI takes its own label={...}",
               "input" => "write <.input> of Hob.UI, or <.checkbox>, <.radio_group>, <.slider>",
               "textarea" => ~s(write <.input multiline submit_policy="newline"> of Hob.UI),
               "select" => "write <.select> of Hob.UI",
               "option" => "<.select> of Hob.UI takes options={...}",
               "form" => {"write <div>; each field has its own ", [:on_change]},
               "table" => "write <.data_table> of Hob.UI",
               "thead" => "write <.data_table> of Hob.UI",
               "tbody" => "write <.data_table> of Hob.UI",
               "tr" => "write <.data_table> of Hob.UI",
               "th" => "write <.data_table> of Hob.UI",
               "td" => "write <.data_table> of Hob.UI",
               "dialog" => "write <.dialog> of Hob.UI.Overlay",
               "progress" => "write <.progress> of Hob.UI",
               "details" => "write <.accordion> of Hob.UI",
               "canvas" => "write <.paint> of Hob.UI",
               "icon" => ~s(write <.icon name="..."> of Hob.UI),
               "svg" =>
                 ~s(write <.icon file="..."> of Hob.UI for a drawing in one colour, or <.paint>)
             }
           )

  # Tags of HTML that nothing stands for. A tag of hob with a name like theirs isn't what was meant.
  @nothing ~w(
    abbr address area audio base bdi bdo blockquote caption cite col colgroup data datalist dd del dfn
    dl dt embed head hgroup html iframe ins kbd legend link map mark math menu meta meter noscript object
    optgroup output param picture q rp rt ruby s samp script search slot source style sub summary sup tfoot
    time title track var video wbr
  )

  @doc "The message. `known` are the tags there are, and `drawn_by` says how events are written there."
  @spec message(String.t(), [String.t()], Events.drawn_by()) :: String.t()
  def message(name, known, drawn_by) do
    tags = Enum.map_join(Enum.sort(known), ", ", &"<#{&1}>")
    "hob has no <#{name}>#{hint(name, known, drawn_by)} Its tags are #{tags}"
  end

  defp hint(name, known, drawn_by) do
    case @instead do
      %{^name => {text, events}} ->
        ": #{text}#{Enum.map_join(events, " and ", &Events.written(&1, drawn_by))}."

      %{^name => text} ->
        ": #{text}."

      _another ->
        nearest = if name not in @nothing, do: Hob.Nearest.find(name, known)
        if nearest, do: "; did you mean <#{nearest}>?", else: "."
    end
  end
end
