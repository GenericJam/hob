# accesskit_atspi_common (patched copy)

The published crate `accesskit_atspi_common` 0.19.1 from crates.io, substituted through
`[patch.crates-io]`. MIT OR Apache-2.0, as upstream; hob uses it under Apache-2.0. Each change carries a
`HOB PATCH:` comment; `diff -r` against the published crate shows nothing else but this file and the
two licences, which the published crate leaves out.

## Patches

**What is disabled says so** (`src/node.rs`, `NodeWrapper::state`), for every role. AT-SPI tells it by
the states `Enabled` and `Sensitive` missing. Upstream leaves them out only for roles that can be
read-only, such as a checkbox or a list. A button, a tree, a tab or a row was told as usable. Upstream
also leaves them out for what is read-only and not disabled; here such a text has them, as in GTK.

The adapters for macOS and Windows ask `is_disabled()` for every role already. Drop this copy once
upstream does the same here (hob#124).

**Of how many** (`src/node.rs`, `NodeWrapper::size_of_set`): the total an item has itself comes before
that of its container. Upstream looks only at the container (hob#230).

Tested in `os_a11y_atspi_e2e_test.exs` (E2E): the numbers of a list, code and a tree; every control of `Hob.UI` that can be disabled, and the
rows of the lists.
