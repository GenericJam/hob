# All controls

<!-- Made by `mix hob.controls` from what the compiler knows. Don't edit it. -->

Every control as a `Hob.Window` takes it: each attribute, the values, and how its events arrive. The
compiler refuses a name that isn't here. What the controls are for is in the guides that
[UI components](components.md) lists.

- What is **needed** is in bold. Every control takes `class` and `style` too. Where the last column is
  empty, there is nothing without it, or hob's own look.
- An **event** is written as `on_change={tag}`, and arrives in `handle_info/2` as it stands beside it. `tag`
  is any term of yours. [Events of a window](events.md) says what `value` and `info` are, where it isn't
  said here.
- An **id** is text or a whole number, which comes back in an event as its text, `"3"`. It is unique in
  the window, those of columns and rows included: two tables can't both have a column `"name"`.
- A **label** or a **title** that is needed can't be empty.
- A list of **options** has `"Small"`, `{"Small", "s"}` or `%{label: "Small", value: "s"}`. In a select and
  a radio group the map takes `disabled: true` as well. Tabs and a combobox ignore that. A label and a value
  are texts and never empty, so "All" is `{"All", "all"}`, and no two options have the same value.

## Hob.UI

`import Hob.UI` lets you write `<.button>`.

### `<.accordion>`

Builds a controlled GPUI Component accordion from `accordion_item/1` children. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `expanded` | a list of ids of its items, one at most without `multiple` |  |
| `multiple` | `true` or `false` | `false` |
| `bordered` | `true` or `false` | `true` |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}`; `value` is the ids that are open, a list | needed |

### `<.accordion_item>`

Builds an item for `accordion/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`title`** | text | needed |
| `disabled` | `true` or `false` | `false` |

### `<.button>`

Builds a native button. Text between its tags is its `label`. `size="icon"` shows the icon alone, and the label as a tooltip.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `accessibility_label` | text for screen readers, in place of the label |  |
| `icon` | the name of an icon of [Lucide's](icons.md) | needed with `size="icon"` |
| `clipboard_text` | text of 1 MiB at most; `on_copy` copies it |  |
| `file_prompt` | text |  |
| `file_max_bytes` | a whole number from 1 to 26214400 | `10485760` |
| `variant` | `"default"`, `"primary"`, `"secondary"`, `"danger"`, `"warning"`, `"success"`, `"info"`, `"ghost"`, `"link"`, `"text"` | `"default"` |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"`, `"icon"` | `"md"` |
| `disabled` | `true` or `false` | `false` |
| `selected` | `true` or `false` | `false` |
| `loading` | `true` or `false` | `false` |
| `outline` | `true` or `false` | `false` |
| `compact` | `true` or `false` | `false` |
| `on_click` | a tag; arrives as `{:click, tag, info}` |  |
| `on_paste` | a tag; arrives as `{:paste, tag, info}` |  |
| `on_copy` | a tag; arrives as `{:copy, tag, info}` | needed with `clipboard_text`, and only with it |
| `on_file` | a tag; arrives as `{:file, tag, value}` |  |

### `<.checkbox>`

Builds a labeled controlled checkbox using boolean `checked` and required `on_change`. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `accessibility_label` | text for screen readers, in place of the label |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `checked` | `true` or `false` | `false` |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.code_line>`

Builds one native line for `code_viewer/1`. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`text`** | text | needed |
| `number` | a whole number, 0 or more |  |
| `kind` | `"context"`, `"addition"`, `"deletion"`, `"hunk"`, `"debug"`, `"info"`, `"warning"`, `"error"` | `"context"` |
| `disabled` | `true` or `false` | `false` |

### `<.code_viewer>`

Builds a source-backed monospaced code or unified-diff viewer. Only `<.code_line>`s stand between its tags. Without `on_range`, `selected` and `reveal` are ids of rows that are there: take them away with the row, as when a filter hides it. With `on_range` they may be of any row, and each goes with its index, `selected_index` and `reveal_index`, counted from 0 among all rows. `total_count` is the number of all rows, so never less than `offset` and the rows that are there.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `mode` | `"plain"`, `"diff"` | `"plain"` |
| `selected` | the id of a line |  |
| `selected_index` | a whole number, 0 or more |  |
| `reveal` | the id of a line |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `total_count` | a whole number, 0 or more | the number of rows between its tags |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `12` |
| `item_height` | a number above 0 | `24.0` |
| `max_columns` | a whole number from 0 to 20000 | `0` |
| `tab_width` | a whole number from 1 to 16 | `4` |
| `show_line_numbers` | `true` or `false` | `true` |
| `disabled` | `true` or `false` | `false` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_range` | a tag; arrives as `{:range, tag, info}` | needed if `total_count` isn't the number of rows, or `offset` isn't 0 |
| `on_copy` | a tag; arrives as `{:copy, tag, info}` |  |

### `<.combobox>`

Builds a persistent searchable GPUI Component combobox. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `value` | text |  |
| **`options`** | a list of options | needed |
| `placeholder` | text |  |
| `search_placeholder` | text |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| `cleanable` | `true` or `false` | `false` |
| `loading` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_search` | a tag; arrives as `{:search, tag, value}` |  |

### `<.data_table>`

Builds an accessible source-backed data grid with fixed column definitions. First its `<.table_column>`s, 1 to 64 of them, then its `<.table_row>`s, with an element for each column. Without `on_range`, `selected` and `reveal` are ids of rows that are there: take them away with the row, as when a filter hides it. With `on_range` they may be of any row, and each goes with its index, `selected_index` and `reveal_index`, counted from 0 among all rows. `total_count` is the number of all rows, so never less than `offset` and the rows that are there.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `selected` | the id of a row |  |
| `selected_index` | a whole number, 0 or more |  |
| `selected_column` | the id of a column |  |
| `reveal` | the id of a row |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `sort_column` | the id of a `sortable` column | needed with `sort_direction` |
| `sort_direction` | `"none"`, `"ascending"`, `"descending"` | `"none"`; another is needed with `sort_column` |
| `total_count` | a whole number, 0 or more | the number of rows between its tags |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `8` |
| `item_height` | a number above 0 | `44.0` |
| `header_height` | a number above 0 | `40.0` |
| `disabled` | `true` or `false` | `false` |
| `cell_padding` | a number, 0 or more | `12.0` |
| `sort_arrow` | `"text"`, `"icon"` | `"text"` |
| `scrollbar` | `"none"`, `"always"` | `"none"` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_activate` | a tag; arrives as `{:activate, tag, value}` |  |
| `on_cell_change` | a tag; arrives as `{:cell_change, tag, value}` |  |
| `on_sort` | a tag; arrives as `{:sort, tag, value}` | needed with a `sortable` column |
| `on_range` | a tag; arrives as `{:range, tag, info}` | needed if `total_count` isn't the number of rows, or `offset` isn't 0 |

### `<.drop_target>`

Builds a neutral operating-system external-path drop target. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `on_drag_enter` | a tag; arrives as `{:drag_enter, tag, info}` |  |
| `on_drag_over` | a tag; arrives as `{:drag_over, tag, info}` |  |
| `on_drag_leave` | a tag; arrives as `{:drag_leave, tag, info}` |  |
| **`on_drop`** | a tag; arrives as `{:drop, tag, info}` | needed |

### `<.edge_fade>`

Builds a neutral bounded edge-fade overlay around arbitrary child content. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `edges` | a list of `"top"`, `"right"`, `"bottom"`, `"left"` | `[]` |
| `size` | a number from 1 to 256 | `24.0` |
| `opacity` | a number from 0 to 1 | `1.0` |

### `<.field>`

Builds a renderer-independent field containing one control, its visible label, and optional help or error feedback. Exactly one element stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`label`** | text | needed |
| `help` | text that isn't empty, or `nil` |  |
| `error` | text that isn't empty, or `nil` |  |
| `required` | `true` or `false` | `false` |

### `<.frost>`

Builds a declarative frosted surface with an explicit fallback contract. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `fallback` | `"solid"`, `"translucent"` | `"solid"` |
| `opacity` | a number from 0 to 1 | `0.82` |
| `reduced_transparency` | `true` or `false` | `false` |

### `<.icon>`

An icon by its name, or from the app's own file: see `Hob.Icon`. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |
| **`name`** | the name of an icon of [Lucide's](icons.md) | needed, or `file` |
| **`file`** | the path of an SVG file of the app | needed, or `name` |
| `label` | text |  |

### `<.input>`

Builds a persistent labeled controlled string input using `value` and required `on_change`. Nothing stands between its tags. `multiline` goes with neither `masked` nor, if `newlines={false}`, `submit_policy="newline"`. With both `multiline` and `submit_policy="newline"` it takes no `on_submit`, as Enter makes a new line.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `value` | text |  |
| `focus_request` | a whole number, 0 or more | `0` |
| `placeholder` | text |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| `cleanable` | `true` or `false` | `false` |
| `masked` | `true` or `false` | `false` |
| `loading` | `true` or `false` | `false` |
| `multiline` | `true` or `false` | `false` |
| `min_lines` | a whole number from 1 to `max_lines` | `1` |
| `max_lines` | a whole number from `min_lines` to 64 | `4` |
| `submit_policy` | `"submit"`, `"newline"` | `"submit"` |
| `newlines` | `true` or `false` | `true` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_submit` | a tag; arrives as `{:submit, tag, value}` | needed with `multiline`, unless `newlines={false}` or `submit_policy="newline"` |
| `on_focus` | a tag; arrives as `{:focus, tag, info}` |  |
| `on_blur` | a tag; arrives as `{:blur, tag, info}` |  |

### `<.paint>`

Builds a bounded serializable custom-paint display list. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `commands` | a list of rectangles and lines, 256 at most, as in [Presentation primitives](presentation-primitives.md) | `[]` |

### `<.pan_zoom>`

Builds a persistent controlled pan/zoom viewport around one content element: a scanned page, an image, a diagram. Exactly one element stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| **`content_width`** | a number above 0 | needed |
| **`content_height`** | a number above 0 | needed |
| `pan_x` | a number | `0.0` |
| `pan_y` | a number | `0.0` |
| `scale` | a number from `min_scale` to `max_scale` | `1.0` |
| `min_scale` | a number above 0 | `0.25` |
| `max_scale` | a number above 0 | `10.0` |
| `fit` | `"contain"`, `"scale_down"`, `"width"`, `"none"` | `"contain"` |
| `fit_padding` | a number, 0 or more | `0.0` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}`; `value` is `[pan_x, pan_y, scale, zoom]` | needed |

### `<.progress>`

Builds an accessible controlled progress indicator. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `value` | a number from 0 to `max` | `0.0` |
| `max` | a number above 0 | `100.0` |
| `indeterminate` | `true` or `false` | `false` |

### `<.radio_group>`

Builds a controlled GPUI Component radio group. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| **`value`** | the value of one of its options | needed |
| **`options`** | a list of options | needed |
| `orientation` | `"horizontal"`, `"vertical"` | `"vertical"` |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.rich_text>`

Builds immutable, selectable, natively shaped rich text. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| **`text`** | text | needed |
| **`runs`** | a list of `Hob.Text.RichRun` | needed |
| `selectable` | `true` or `false` | `true` |
| `on_link` | a tag; arrives as `{:link, tag, value}` | needed if a run has a `link` |

### `<.select>`

Builds a persistent native GPUI Component select. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `value` | the value of one of its options, or `nil` |  |
| **`options`** | a list of options | needed |
| `placeholder` | text |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| `cleanable` | `true` or `false` | `false` |
| `menu_width` | a number | the width of the select |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.separator>`

Builds a horizontal or vertical themed separator. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `orientation` | `"horizontal"`, `"vertical"` | `"horizontal"` |
| `dashed` | `true` or `false` | `false` |
| `label` | text |  |

### `<.sidebar>`

Builds a themed GPUI Component sidebar. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `side` | `"left"`, `"right"` | `"left"` |
| `collapsed` | `true` or `false` | `false` |
| `collapsible` | `"none"`, `"icon"`, `"offcanvas"` | `"none"` |

### `<.sidebar_group>`

Builds a labelled sidebar item group. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |

### `<.sidebar_header>`

Builds the header region of a sidebar. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |

### `<.sidebar_item>`

Builds a left-aligned sidebar navigation item. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `accessibility_label` | text for screen readers, in place of the label |  |
| `icon` | the name of an icon of [Lucide's](icons.md) |  |
| `active` | `true` or `false` | `false` |
| `disabled` | `true` or `false` | `false` |
| `on_click` | a tag; arrives as `{:click, tag, info}` |  |

### `<.sidebar_menu>`

Builds a sidebar menu containing sidebar items. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |

### `<.slider>`

Builds a persistent controlled GPUI Component slider. Nothing stands between its tags. `scale="logarithmic"` needs a `min` above 0. Give a `value` if 0 isn't between `min` and `max`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `value` | a number from `min` to `max` | `0.0` |
| `min` | a number | `0.0` |
| `max` | a number above `min` | `100.0` |
| `step` | a number above 0 | `1.0` |
| `orientation` | `"horizontal"`, `"vertical"` | `"horizontal"` |
| `scale` | `"linear"`, `"logarithmic"` | `"linear"` |
| `disabled` | `true` or `false` | `false` |
| `reverse` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_release` | a tag; arrives as `{:release, tag, value}` |  |

### `<.split>`

Builds a persistent controlled two-pane native resizable split. Exactly two elements stand between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `orientation` | `"horizontal"`, `"vertical"` | `"horizontal"` |
| **`sizes`** | a list of two numbers from 0 to 100000, each within `min_sizes` and `max_sizes` | needed |
| `min_sizes` | a list of two numbers from 0 to 100000 | `[100.0, 100.0]` |
| `max_sizes` | a list of two numbers from 0 to 100000 | `[100000.0, 100000.0]` |
| `resize_request` | a whole number, 0 or more | `0` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}`; `value` is the two sizes, `[first, second]` | needed |

### `<.status_bar>`

Builds a themed bottom status bar. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |

### `<.status_item>`

Places children in a named status-bar region. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `side` | `"left"`, `"center"`, `"right"` | `"center"` |

### `<.switch>`

Builds a controlled boolean switch. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `checked` | `true` or `false` | `false` |
| **`label`** | text | needed |
| `accessibility_label` | text for screen readers, in place of the label |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| `loading` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.table_column>`

Builds one fixed column definition for `data_table/1`. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `width` | a number from 24 to 2000 | `160.0` |
| `align` | `"left"`, `"center"`, `"right"` | `"left"` |
| `sortable` | `true` or `false` | `false` |

### `<.table_row>`

Builds one stable, uniform-height row for `data_table/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `disabled` | `true` or `false` | `false` |

### `<.tabs>`

Builds a controlled GPUI Component tab bar. Nothing stands between its tags. An option takes an icon too: `%{label: "List", value: "list", icon: "list"}`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`value`** | the value of one of its options | needed |
| **`options`** | a list of options | needed |
| `variant` | `"tab"`, `"outline"`, `"pill"`, `"segmented"`, `"underline"` | `"tab"` |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` | `"md"` |
| `disabled` | `true` or `false` | `false` |
| `menu` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.tree>`

Builds an accessible source-backed tree. Only `<.tree_item>`s stand between its tags. Without `on_range`, `selected` and `reveal` are ids of rows that are there: take them away with the row, as when a filter hides it. With `on_range` they may be of any row, and each goes with its index, `selected_index` and `reveal_index`, counted from 0 among all rows. `total_count` is the number of all rows, so never less than `offset` and the rows that are there.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `selected` | the id of a row |  |
| `selected_index` | a whole number, 0 or more |  |
| `reveal` | the id of a row |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `total_count` | a whole number, 0 or more | the number of rows between its tags |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `8` |
| `item_height` | a number above 0 | `40.0` |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_activate` | a tag; arrives as `{:activate, tag, value}` |  |
| **`on_toggle`** | a tag; arrives as `{:toggle, tag, value}` | needed |
| `on_range` | a tag; arrives as `{:range, tag, info}` | needed if `total_count` isn't the number of rows, or `offset` isn't 0 |

### `<.tree_item>`

Builds one accessible row for `tree/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `parent_id` | the id of the row it is in | needed with a `level` above 1 |
| `level` | a whole number above 0 | `1` |
| `branch` | `true` or `false` | `false` |
| `expanded` | `true` or `false`, and `true` only with `branch` | `false` |
| `position` | a whole number from 1 to `set_size` | needed with `set_size` |
| `set_size` | a whole number above 0 | needed with `position` |
| `disabled` | `true` or `false` | `false` |

### `<.virtual_collection>`

Builds a variable-height virtual collection from stable `virtual_item/1` children. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `alignment` | `"top"`, `"bottom"` | `"top"` |
| `overdraw` | a number from 0 to 4096 | `256.0` |
| `reveal` | the id of an item |  |
| `reveal_request` | a whole number, 0 or more | `0` |
| `reveal_strategy` | `"nearest"`, `"top"` | `"nearest"` |
| `follow` | `"none"`, `"tail"` | `"none"` |
| `follow_request` | a whole number, 0 or more | `0` |
| `on_range` | a tag; arrives as `{:range, tag, info}` |  |

### `<.virtual_item>`

Builds one stable, variable-height item for `virtual_collection/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `revision` | a whole number, 0 or more | `0` |

### `<.virtual_list>`

Builds a controlled, virtualized list of uniform-height `virtual_list_item/1` children. Without `on_range`, `selected` and `reveal` are ids of rows that are there: take them away with the row, as when a filter hides it. With `on_range` they may be of any row, and each goes with its index, `selected_index` and `reveal_index`, counted from 0 among all rows. `total_count` is the number of all rows, so never less than `offset` and the rows that are there.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `selected` | the id of a row |  |
| `selected_index` | a whole number, 0 or more |  |
| `reveal` | the id of a row |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `total_count` | a whole number, 0 or more | the number of rows between its tags |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `8` |
| `item_height` | a number above 0 | `40.0` |
| `disabled` | `true` or `false` | `false` |
| `scrollbar` | `"none"`, `"always"` | `"none"` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_activate` | a tag; arrives as `{:activate, tag, value}` |  |
| `on_range` | a tag; arrives as `{:range, tag, info}` | needed if `total_count` isn't the number of rows, or `offset` isn't 0 |

### `<.virtual_list_item>`

Builds a stable row for `virtual_list/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `disabled` | `true` or `false` | `false` |

## Hob.UI.Overlay

`alias Hob.UI.Overlay` lets you write `<Overlay.dialog>`. They have slots, which stand between their tags.

### `<Overlay.dialog>`

Builds a controlled modal dialog with an optional `:trigger` and one `:content` slot.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `open` | `true` or `false` | `false` |
| **`title`** | text | needed |
| `width` | a number above 0, 4096 at most | `448.0` |
| `overlay` | `true` or `false` | `true` |
| `closable` | `true` or `false` | `true` |
| `keyboard` | `true` or `false` | `true` |
| `close_button` | `true` or `false` | `true` |
| `position` | `"top"`, `"center"` | `"top"` |
| `on_change` | a tag; arrives as `{:change, tag, value}` | needed with a `<:trigger>` |
| `on_confirm` | a tag; arrives as `{:confirm, tag, info}` |  |

Slot `<:trigger>`, once at most:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |

Slot `<:content>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |

### `<Overlay.dropdown_menu>`

Builds a controlled dropdown menu with one `:trigger` and one or more `:item` slots. The text between the tags of an `<:item>` is its label, and needed. No two items have the same `value`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `open` | `true` or `false` | `false` |
| `anchor` | `"top_left"`, `"top_center"`, `"top_right"`, `"bottom_left"`, `"bottom_center"`, `"bottom_right"`, `"left_center"`, `"right_center"` | `"top_left"` |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_select` | a tag; arrives as `{:select, tag, value}` | needed, unless each item is disabled |

Slot `<:trigger>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |

Slot `<:item>`, needed, as many as you like:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |
| **`value`** | text | needed |
| `icon` | the name of an icon of [Lucide's](icons.md) |  |
| `disabled` | `true` or `false` | `false` |
| `checked` | `true` or `false` | `false` |

### `<Overlay.popover>`

Builds a controlled popover with one `:trigger` and one `:content` slot.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| **`label`** | text | needed |
| `open` | `true` or `false` | `false` |
| `anchor` | `"top_left"`, `"top_center"`, `"top_right"`, `"bottom_left"`, `"bottom_center"`, `"bottom_right"`, `"left_center"`, `"right_center"` | `"top_left"` |
| `appearance` | `true` or `false` | `true` |
| `closable` | `true` or `false` | `true` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

Slot `<:trigger>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |

Slot `<:content>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |

### `<Overlay.tooltip>`

Builds a native tooltip with one `:trigger` and one textual `:content` slot. Its `<:content>` is text only.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | an id | needed |
| `delay` | milliseconds, from 0 to 60000 | `500.0` |
| `hoverable` | `true` or `false` | `false` |

Slot `<:trigger>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |

Slot `<:content>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | an id |  |
