defmodule Hob.Menu.Problem do
  @moduledoc """
  What can be wrong with a description of menus.

  A problem is made once and told in two ways. `Hob.Menu.validate/2` gives its message, which quotes
  what the author wrote. `Hob.Menu.normalize/2` gives its place and kind only, because its problems
  are logged while the app runs, and a label can be the name of somebody's file.
  """

  @kinds [
    not_a_list: "The menus, or the items of a menu, must be a proper list.",
    not_a_menu:
      "A menu must be {title, items}, {title, items, options}, :edit, :window or :help; it is left out.",
    not_an_item:
      "An entry must be made with item/3, submenu/3 or separator/0; this one is left out.",
    menu_repeated: "The menu :edit, :window or :help is given more than once; the first counts.",
    menu_beside_standard:
      "A menu has the title of a standard one that is there too; add to that one instead, as in {:edit, items}.",
    no_label: "A label is empty; the entry is left out.",
    label_not_text: "A label is not a string; the entry is left out.",
    label_not_utf8: "A label is not valid UTF-8; what isn't is shown as �.",
    label_unprintable: "A label has a line break or another control character, shown as a space.",
    bad_tag: "A tag names nothing or can't be sent; the item is left out.",
    bad_options: "The options must be a keyword list; what can be used of them is.",
    unknown_option: "There is an option that isn't known; it is ignored.",
    repeated_option: "An option is given more than once; the first counts.",
    bad_checked: "The option checked: must be true or false.",
    bad_disabled: "The option disabled: must be true or false.",
    bad_in_dialog: "The option in_dialog: must be true or false.",
    bad_repeat: "The option repeat: must be true or false.",
    bad_icon: "The option icon: must be the name of an icon that Hob.Icon has; there is no icon.",
    bad_letter:
      "The option letter: must be one letter or digit that a keyboard types by itself; hob finds one.",
    bad_os_action: "The option os_action: is none that hob knows; it is ignored.",
    bad_key:
      "The option key: must be a string, or one for each system; the item has no shortcut.",
    bad_shortcut: "A shortcut is not written as it must be; the item has none.",
    shortcut_of_system: "The system itself acts on this shortcut; the item has none.",
    shortcut_one_key:
      "A shortcut has primary and ctrl, which are one key on this system; the item has none.",
    shortcut_types: "A shortcut types a character on a Mac; the item has none.",
    shortcut_altgr:
      "A shortcut is Ctrl+Alt with a character, which types a sign on many keyboards; the item keeps it.",
    shortcut_edits_text: "A shortcut edits text in every text field; the item has none.",
    shortcut_taken: "Two items have the same shortcut; the first in the bar keeps it.",
    letter_taken: "Two entries of a menu ask for the same letter; the first has it.",
    letter_is_shortcut: "The letter asked for a menu is, with Alt, the shortcut of an item.",
    bad_system: "The option :system must be :macos, :windows or :linux; this system is used.",
    bad_app_name: "The option :app_name can't be shown as it is.",
    bad_settings: "The option :settings must be true or false."
  ]

  @type place :: {Hob.Menu.path(), where :: String.t()}
  @type t :: {Hob.Menu.path(), kind :: atom(), message :: String.t()}

  @doc "Every kind, with the sentence that explains it."
  @spec kinds() :: [{atom(), String.t()}]
  def kinds, do: @kinds

  @doc "The problems at a place, from the kinds and what to say of them after the name of the place."
  @spec at([{atom(), String.t()}], place()) :: [t()]
  def at(found, {path, where}),
    do: Enum.map(found, fn {kind, text} -> {path, kind, "#{where} #{text}"} end)
end
