# What scrolls answers the keys

- Date: 2027-01-01
- Status: accepted (GenericJam/hob#140)

## Context

`<scroll>` and elements with `overflow-y-auto` could be scrolled with a wheel or a touchpad only. Without a mouse
the end of a long text couldn't be read. A class with a browser's name promises that it can.

## Decision

- **An element that scrolls answers the keys that nothing in it took:** the arrows (40 points, as in Chrome), Page
  Up and Down (seven eighths of what is in view), Home and End. So a button in it keeps Space, a field Home and
  End, a list its arrows, and a field with one line lets Page Up and Down through.
- **Page Up and Down, Home, End and Space are for up and down only.** What only scrolls sideways leaves them to the
  page around it, as WebKit does (tried).
- **At its end the key goes on** to the next element around it that scrolls, as the wheel does.
- **It is a Tab stop itself while it has more than it shows and Tab stops at nothing in it,** as in Chrome and
  Firefox. Whether Tab stops in it is known after each frame from what was painted. So a disabled button, a radio
  that isn't its group's stop, or a list that isn't drawn count as what they are, with no list of kinds
  to keep.
- **A click gives it the focus only while it is a stop.**
- **Space scrolls it only when it has the focus itself.** GPUI offers a key to what is around a field before the
  field types it: nobody could type a space in a form that scrolls.
- **The focus ring is drawn over the content,** which would cover one behind it. A `focus-visible:` style replaces it.

Turned down:

- Every scrolling element as a stop. A form would have one more on the way to each field.

## Consequences

- One that has the focus keeps it when it has no more to scroll. The keys are for what is around it then.
- It becomes a stop, or none, one frame after its content changed.
- Keys with Ctrl, Alt or Cmd do nothing here. Cmd and the arrows for the ends, as on a Mac, are not there.
