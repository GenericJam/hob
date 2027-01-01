defmodule Hob.Template.UnknownTag do
  @moduledoc "What to say about a lowercase tag that hob doesn't have: most are of HTML."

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
               "a" => "write <.button> of Hob.UI, or on_click={...} on a <div>",
               "label" => "write <text>; a control of Hob.UI takes its own label={...}",
               "input" => "write <.input> of Hob.UI, or <.checkbox>, <.radio_group>, <.slider>",
               "textarea" => "write <.input multiline> of Hob.UI",
               "select" => "write <.select> of Hob.UI",
               "option" => "<.select> of Hob.UI takes options={...}",
               "form" => "write <div>; each field has its own on_change, and on_submit for Enter",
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
               "svg" => "write <img raster={...}>, or <.paint> of Hob.UI"
             }
           )

  @doc "The message. `known` are the tags there are."
  @spec message(String.t(), [String.t()]) :: String.t()
  def message(name, known) do
    tags = Enum.map_join(Enum.sort(known), ", ", &"<#{&1}>")
    "hob has no <#{name}>#{hint(name, known)} Its tags are #{tags}"
  end

  defp hint(name, known) do
    nearest = Hob.Nearest.find(name, known)

    cond do
      instead = @instead[name] -> ": #{instead}."
      nearest -> "; did you mean <#{nearest}>?"
      true -> "."
    end
  end
end
