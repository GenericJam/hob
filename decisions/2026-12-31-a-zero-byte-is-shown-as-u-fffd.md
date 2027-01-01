# A zero byte is shown as U+FFFD

- Date: 2026-12-31
- Status: accepted; built, for a `Hob.Window` and a `Hob.View`
- Follows: `2026-12-31-a-shown-text-may-be-any-bytes.md`

## Context

`<<"te", 0, "xt">>` is valid UTF-8, so it was shown as it is. D-Bus carries no zero byte. On Linux the first
one in any text ended AccessKit's event loop: a screen reader got nothing more from the app until it was
restarted, and nothing was logged.

## Decision

- **`Hob.ShownText.new/1` puts `\uFFFD` in place of a zero byte**, as of what isn't UTF-8. Every shown text goes
  through it. What comes back, such as an ID, raises with one.
- **`clipboard_text` keeps it.** It is copied and not shown.
- **The document of a `text_surface` keeps it** too, since an editor mustn't change a file by showing it.
- **The native code looks once more** at every string it hands to AccessKit, and puts a space there. A space is
  one byte as well, so the lengths and places AccessKit has beside the text stay right.
- **Pasted into a field it becomes `\uFFFD`** before the app hears of it.

D-Bus takes every other control character, so those stay as they are.
