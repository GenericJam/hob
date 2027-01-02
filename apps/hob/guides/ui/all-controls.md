# All controls

<!-- Made by `mix hob.controls` from what the compiler knows. Don't edit it. -->

Every control, each attribute it takes, and the values. The compiler refuses a name that isn't here. What
they are for is in [Forms and controls](forms-and-controls.html),
[Collections and data views](collections-and-data-views.html) and
[Overlays and menus](overlays-and-menus.html).

- **Needed** attributes are in bold. Every control takes `class` and `style` too. Where the last column
  is empty, nothing is set.
- An event is written as `on_change={tag}`, and arrives in `handle_info/2` as it stands beside it. `tag` is
  any term of yours. What `value` and `info` are is in the table of
  [Events of a window](events.html). In a `Hob.View` it is `phx-change="name"`.
- A list of **options** has `"Small"`, `{"Small", "s"}` or `%{label: "Small", value: "s"}`. A select
  and a radio group take `disabled: true` in the map as well.

## Hob.UI

`import Hob.UI` lets you write `<.button>`.

### `<.accordion>`

Builds a controlled GPUI Component accordion from `accordion_item/1` children. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `expanded` | a list of texts |  |
| `multiple` | `true` or `false` | `false` |
| `bordered` | `true` or `false` | `true` |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.accordion_item>`

Builds an item for `accordion/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`title`** | text | needed |
| `disabled` | `true` or `false` | `false` |

### `<.button>`

Builds a native button. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `accessibility_label` | text for screen readers, in place of the label |  |
| `icon` | the name of an icon of [Lucide's](icons.html) |  |
| `clipboard_text` | text |  |
| `file_prompt` | text |  |
| `file_max_bytes` | a whole number above 0 | `10485760` |
| `variant` | `"default"`, `"primary"`, `"secondary"`, `"danger"`, `"warning"`, `"success"`, `"info"`, `"ghost"`, `"link"`, `"text"` |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"`, `"icon"` |  |
| `disabled` | `true` or `false` | `false` |
| `selected` | `true` or `false` | `false` |
| `loading` | `true` or `false` | `false` |
| `outline` | `true` or `false` | `false` |
| `compact` | `true` or `false` | `false` |
| `on_click` | a tag; arrives as `{:click, tag, info}` |  |
| `on_paste` | a tag; arrives as `{:paste, tag, info}` |  |
| `on_copy` | a tag; arrives as `{:copy, tag, info}` |  |
| `on_file` | a tag; arrives as `{:file, tag, value}` |  |

### `<.checkbox>`

Builds a labeled controlled checkbox using boolean `checked` and required `on_change`. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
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
| **`id`** | text | needed |
| **`text`** | text | needed |
| `number` | a whole number, 0 or more |  |
| `kind` | `"context"`, `"addition"`, `"deletion"`, `"hunk"`, `"debug"`, `"info"`, `"warning"`, `"error"` | `"context"` |
| `disabled` | `true` or `false` | `false` |

### `<.code_viewer>`

Builds a source-backed monospaced code or unified-diff viewer. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `mode` | `"plain"`, `"diff"` | `"plain"` |
| `selected` | text |  |
| `selected_index` | a whole number, 0 or more |  |
| `reveal` | text |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `total_count` | a whole number, 0 or more | `0` |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `12` |
| `item_height` | a number above 0 | `24.0` |
| `max_columns` | a whole number, 0 or more | `0` |
| `tab_width` | a whole number above 0 | `4` |
| `show_line_numbers` | `true` or `false` | `true` |
| `disabled` | `true` or `false` | `false` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_range` | a tag; arrives as `{:range, tag, info}` |  |
| `on_copy` | a tag; arrives as `{:copy, tag, info}` |  |

### `<.combobox>`

Builds a persistent searchable GPUI Component combobox. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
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

Builds an accessible source-backed data grid with fixed column definitions. Something has to stand between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `selected` | text |  |
| `selected_index` | a whole number, 0 or more |  |
| `selected_column` | text |  |
| `reveal` | text |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `sort_column` | text |  |
| `sort_direction` | `"none"`, `"ascending"`, `"descending"` | `"none"` |
| `total_count` | a whole number, 0 or more | `0` |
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
| `on_sort` | a tag; arrives as `{:sort, tag, value}` |  |
| `on_range` | a tag; arrives as `{:range, tag, info}` |  |

### `<.drop_target>`

Builds a neutral operating-system external-path drop target. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `on_drag_enter` | a tag; arrives as `{:drag_enter, tag, info}` |  |
| `on_drag_over` | a tag; arrives as `{:drag_over, tag, info}` |  |
| `on_drag_leave` | a tag; arrives as `{:drag_leave, tag, info}` |  |
| `on_drop` | a tag; arrives as `{:drop, tag, info}` |  |

### `<.edge_fade>`

Builds a neutral bounded edge-fade overlay around arbitrary child content. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `edges` | a list of `"top"`, `"right"`, `"bottom"`, `"left"` | `[]` |
| `size` | a number from 1 to 256 | `24.0` |
| `opacity` | a number from 0 to 1 | `1.0` |

### `<.field>`

Builds a renderer-independent field containing one control, its visible label, and optional help or error feedback. Something has to stand between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`label`** | text | needed |
| `help` | text |  |
| `error` | text |  |
| `required` | `true` or `false` | `false` |

### `<.frost>`

Builds a declarative frosted surface with an explicit fallback contract. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `fallback` | `"solid"`, `"translucent"` | `"solid"` |
| `opacity` | a number from 0 to 1 | `0.82` |
| `reduced_transparency` | `true` or `false` | `false` |

### `<.icon>`

An icon by its name, or from the app's own file: see `Hob.Icon`. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |
| **`name`** | the name of an icon of [Lucide's](icons.html) | needed, or `file` |
| **`file`** | the path of an SVG file of the app | needed, or `name` |
| `label` | text |  |

### `<.input>`

Builds a persistent labeled controlled string input using `value` and required `on_change`. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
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
| `min_lines` | a whole number above 0 | `1` |
| `max_lines` | a whole number above 0 | `4` |
| `submit_policy` | `"submit"`, `"newline"` | `"submit"` |
| `newlines` | `true` or `false` | `true` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_submit` | a tag; arrives as `{:submit, tag, value}` |  |
| `on_focus` | a tag; arrives as `{:focus, tag, info}` |  |
| `on_blur` | a tag; arrives as `{:blur, tag, info}` |  |

### `<.paint>`

Builds a bounded serializable custom-paint display list. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `commands` | a list of rectangles and lines, 256 at most | `[]` |

### `<.pan_zoom>`

Builds a persistent controlled pan/zoom viewport around one content element: a scanned page, an image, a diagram. Something has to stand between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| **`content_width`** | a number above 0 | needed |
| **`content_height`** | a number above 0 | needed |
| `pan_x` | a number | `0.0` |
| `pan_y` | a number | `0.0` |
| `scale` | a number above 0 | `1.0` |
| `min_scale` | a number above 0 | `0.25` |
| `max_scale` | a number above 0 | `10.0` |
| `fit` | `"contain"`, `"scale_down"`, `"width"`, `"none"` | `"contain"` |
| `fit_padding` | a number | `0.0` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.progress>`

Builds an accessible controlled progress indicator. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `value` | a number | `0.0` |
| `max` | a number above 0 | `100.0` |
| `indeterminate` | `true` or `false` | `false` |

### `<.radio_group>`

Builds a controlled GPUI Component radio group. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| **`value`** | text | needed |
| **`options`** | a list of options | needed |
| `orientation` | `"horizontal"`, `"vertical"` |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.rich_text>`

Builds immutable, selectable, natively shaped rich text. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| **`text`** | text | needed |
| **`runs`** | a list of `Hob.Text.RichRun` | needed |
| `selectable` | `true` or `false` | `true` |
| `on_link` | a tag; arrives as `{:link, tag, value}` |  |

### `<.select>`

Builds a persistent native GPUI Component select. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `value` | text |  |
| **`options`** | a list of options | needed |
| `placeholder` | text |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| `cleanable` | `true` or `false` | `false` |
| `menu_width` | a number | `0.0` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.separator>`

Builds a horizontal or vertical themed separator. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `orientation` | `"horizontal"`, `"vertical"` | `"horizontal"` |
| `dashed` | `true` or `false` | `false` |
| `label` | text |  |

### `<.sidebar>`

Builds a themed GPUI Component sidebar. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `side` | `"left"`, `"right"` | `"left"` |
| `collapsed` | `true` or `false` | `false` |
| `collapsible` | `"none"`, `"icon"`, `"offcanvas"` | `"none"` |

### `<.sidebar_group>`

Builds a labelled sidebar item group. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |

### `<.sidebar_header>`

Builds the header region of a sidebar. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |

### `<.sidebar_item>`

Builds a left-aligned sidebar navigation item. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `accessibility_label` | text for screen readers, in place of the label |  |
| `icon` | the name of an icon of [Lucide's](icons.html) |  |
| `active` | `true` or `false` | `false` |
| `disabled` | `true` or `false` | `false` |
| `on_click` | a tag; arrives as `{:click, tag, info}` |  |

### `<.sidebar_menu>`

Builds a sidebar menu containing sidebar items. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |

### `<.slider>`

Builds a persistent controlled GPUI Component slider. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `value` | a number | `0.0` |
| `min` | a number | `0.0` |
| `max` | a number | `100.0` |
| `step` | a number | `1.0` |
| `orientation` | `"horizontal"`, `"vertical"` | `"horizontal"` |
| `scale` | `"linear"`, `"logarithmic"` | `"linear"` |
| `disabled` | `true` or `false` | `false` |
| `reverse` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_release` | a tag; arrives as `{:release, tag, value}` |  |

### `<.split>`

Builds a persistent controlled two-pane native resizable split. Something has to stand between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `orientation` | `"horizontal"`, `"vertical"` | `"horizontal"` |
| **`sizes`** | a list of two numbers | needed |
| `min_sizes` | a list of two numbers | `[100.0, 100.0]` |
| `max_sizes` | a list of two numbers | `[100000.0, 100000.0]` |
| `resize_request` | a whole number, 0 or more | `0` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.status_bar>`

Builds a themed bottom status bar. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |

### `<.status_item>`

Places children in a named status-bar region. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `side` | `"left"`, `"center"`, `"right"` | `"center"` |

### `<.switch>`

Builds a controlled boolean switch. Text between its tags is its `label`.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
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
| **`id`** | text | needed |
| **`label`** | text | needed |
| `width` | a number above 0 | `160.0` |
| `align` | `"left"`, `"center"`, `"right"` | `"left"` |
| `sortable` | `true` or `false` | `false` |

### `<.table_row>`

Builds one stable, uniform-height row for `data_table/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `disabled` | `true` or `false` | `false` |

### `<.tabs>`

Builds a controlled GPUI Component tab bar. Nothing stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`value`** | text | needed |
| **`options`** | a list of options | needed |
| `variant` | `"tab"`, `"outline"`, `"pill"`, `"segmented"`, `"underline"` |  |
| `size` | `"xs"`, `"sm"`, `"md"`, `"lg"` |  |
| `disabled` | `true` or `false` | `false` |
| `menu` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |

### `<.tree>`

Builds an accessible source-backed tree. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `selected` | text |  |
| `selected_index` | a whole number, 0 or more |  |
| `reveal` | text |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `total_count` | a whole number, 0 or more | `0` |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `8` |
| `item_height` | a number above 0 | `40.0` |
| `disabled` | `true` or `false` | `false` |
| **`on_change`** | a tag; arrives as `{:change, tag, value}` | needed |
| `on_activate` | a tag; arrives as `{:activate, tag, value}` |  |
| **`on_toggle`** | a tag; arrives as `{:toggle, tag, value}` | needed |
| `on_range` | a tag; arrives as `{:range, tag, info}` |  |

### `<.tree_item>`

Builds one accessible row for `tree/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `parent_id` | text |  |
| `level` | a whole number above 0 | `1` |
| `branch` | `true` or `false` | `false` |
| `expanded` | `true` or `false` | `false` |
| `position` | a whole number above 0 |  |
| `set_size` | a whole number above 0 |  |
| `disabled` | `true` or `false` | `false` |

### `<.virtual_collection>`

Builds a variable-height virtual collection from stable `virtual_item/1` children. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `alignment` | `"top"`, `"bottom"` | `"top"` |
| `overdraw` | a number | `256.0` |
| `reveal` | text |  |
| `reveal_request` | a whole number, 0 or more | `0` |
| `reveal_strategy` | `"nearest"`, `"top"` | `"nearest"` |
| `follow` | `"none"`, `"tail"` | `"none"` |
| `follow_request` | a whole number, 0 or more | `0` |
| `on_range` | a tag; arrives as `{:range, tag, info}` |  |

### `<.virtual_item>`

Builds one stable, variable-height item for `virtual_collection/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `revision` | a whole number, 0 or more | `0` |

### `<.virtual_list>`

Builds a controlled, virtualized list of uniform-height `virtual_list_item/1` children. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `selected` | text |  |
| `selected_index` | a whole number, 0 or more |  |
| `reveal` | text |  |
| `reveal_index` | a whole number, 0 or more |  |
| `reveal_strategy` | `"nearest"`, `"top"`, `"center"`, `"bottom"` | `"nearest"` |
| `total_count` | a whole number, 0 or more | `0` |
| `offset` | a whole number, 0 or more | `0` |
| `overscan` | a whole number, 0 or more | `8` |
| `item_height` | a number above 0 | `40.0` |
| `disabled` | `true` or `false` | `false` |
| `scrollbar` | `"none"`, `"always"` | `"none"` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_activate` | a tag; arrives as `{:activate, tag, value}` |  |
| `on_range` | a tag; arrives as `{:range, tag, info}` |  |

### `<.virtual_list_item>`

Builds a stable row for `virtual_list/1`. Shows what stands between its tags.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `disabled` | `true` or `false` | `false` |

## Hob.UI.Overlay

`alias Hob.UI.Overlay` lets you write `<Overlay.dialog>`. They have slots, which stand between their tags.

### `<Overlay.dialog>`

Builds a controlled modal dialog with an optional `:trigger` and one `:content` slot.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `open` | `true` or `false` | `false` |
| **`title`** | text | needed |
| `width` | a number | `448.0` |
| `overlay` | `true` or `false` | `true` |
| `closable` | `true` or `false` | `true` |
| `keyboard` | `true` or `false` | `true` |
| `close_button` | `true` or `false` | `true` |
| `position` | `"top"`, `"center"` | `"top"` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_confirm` | a tag; arrives as `{:confirm, tag, info}` |  |

Slot `<:trigger>`, once at most:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |

Slot `<:content>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |

### `<Overlay.dropdown_menu>`

Builds a controlled dropdown menu with one `:trigger` and one or more `:item` slots.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `open` | `true` or `false` | `false` |
| `anchor` | `"top_left"`, `"top_center"`, `"top_right"`, `"bottom_left"`, `"bottom_center"`, `"bottom_right"`, `"left_center"`, `"right_center"` | `"top_left"` |
| `disabled` | `true` or `false` | `false` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |
| `on_select` | a tag; arrives as `{:select, tag, value}` |  |

Slot `<:trigger>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |

Slot `<:item>`, needed, as many as you like:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |
| **`value`** | text | needed |
| `icon` | the name of an icon of [Lucide's](icons.html) |  |
| `disabled` | `true` or `false` | `false` |
| `checked` | `true` or `false` | `false` |

### `<Overlay.popover>`

Builds a controlled popover with one `:trigger` and one `:content` slot.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| **`label`** | text | needed |
| `open` | `true` or `false` | `false` |
| `anchor` | `"top_left"`, `"top_center"`, `"top_right"`, `"bottom_left"`, `"bottom_center"`, `"bottom_right"`, `"left_center"`, `"right_center"` | `"top_left"` |
| `appearance` | `true` or `false` | `true` |
| `closable` | `true` or `false` | `true` |
| `on_change` | a tag; arrives as `{:change, tag, value}` |  |

Slot `<:trigger>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |

Slot `<:content>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |

### `<Overlay.tooltip>`

Builds a native tooltip with one `:trigger` and one textual `:content` slot.

| Attribute | Takes | Without it |
| --- | --- | --- |
| **`id`** | text | needed |
| `delay` | a number | `500.0` |
| `hoverable` | `true` or `false` | `false` |

Slot `<:trigger>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |

Slot `<:content>`, needed, once:

| Attribute | Takes | Without it |
| --- | --- | --- |
| `id` | text |  |
