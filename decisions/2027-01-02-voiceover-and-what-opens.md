# What VoiceOver is told when something opens

## Context

With VoiceOver on, Space on a section of an accordion opened it, and VoiceOver said nothing (found by hand
with the Hob Check, #9). hob did post `AXExpandedChanged`, as WebKit does.

Measured on macOS 27.2.1 by reading VoiceOver's last phrase with AppleScript, in a small AppKit window with
buttons that differ in one thing each:

| The button is | The notification | VoiceOver on Space |
|---|---|---|
| alone | `AXExpandedChanged` and `AXLayoutChanged` for the button | "Section 1 expanded button" |
| in a group | the same | "Section 5 expanded button" |
| in a heading | the same | nothing |
| in a heading | `AXExpandedChanged` only | nothing |
| in a heading | `AXLayoutChanged` for the heading | "heading level 3 Section 4 expanded button" |

Alone with `AXExpandedChanged` only it was silent too; that was heard by a person, in an earlier round.

When the keyboard goes to a button in a heading, VoiceOver's own cursor goes to the heading.

## Decision

- **After `AXExpandedChanged`, `AXLayoutChanged` for the element VoiceOver's cursor is on:** the heading if the
  button is in one, else the button. VoiceOver finds the words, in the person's language.
- **Only for the button with the focus.** VoiceOver goes to the element it is told of, and a section can close
  because another opened.
- **The role is `AXHeading`, with the level as its value.** AccessKit has `Heading`, which is no role of macOS:
  VoiceOver said "You are currently on a Heading". It now says "heading level 3".

Turned down:

- An announcement with the words "expanded" and "collapsed": it works, but hob would have to have them in each
  language.
- No heading around the button on macOS: VoiceOver can go from heading to heading.

## Consequences

- "heading level 3" is said each time a section is opened or closed.
- A test holds what macOS is told, not what VoiceOver says. That needs VoiceOver, aloud, and a permission.
