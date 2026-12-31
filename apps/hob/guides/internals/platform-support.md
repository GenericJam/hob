# Platform support and development status

Hob has release candidates and no stable release yet. Until 0.1.0 it promises no
stable public API, and it never supports an older wire payload or snapshot format.
Internal contracts may change directly while the architecture is being built.
Version fields validate the components that are running now; they do not imply
support for older project revisions.

## Runtime requirements

Development currently uses Elixir `~> 1.20` and the Rust toolchain pinned in
`rust-toolchain.toml`. Renderer-independent sessions, remote servers, and
`Hob.Test` do not require a Rust toolchain, native library, or display server.
Native source builds require the pinned Rust toolchain. An application on one of the
three systems below downloads its native library and needs no Rust.

## Platform validation

Releases have native libraries for x86-64 GNU/Linux (glibc 2.35 or newer), Apple silicon
macOS and x86-64 Windows. Each release is checked by an application that loads them
without Rust. The desktop tests, with real windows, run under Xvfb with Mesa Lavapipe on
Linux, on a real Mac, and on Windows. Windows
native windows must run in an interactive desktop session rather than a Windows
OpenSSH session. Linux ARM, musl, Intel macOS, Windows ARM, and other target
triples are not currently validated.

See [Native builds and deployment](native-builds.html) for current prerequisites
and how releases are made.

## Architectural boundary

The renderer-independent application pipeline is:

```text
Hob.Application
→ Hob.WindowSpec
→ Hob.Session
→ Hob.Snapshot
→ Hob.Display
```

Application callback tuples, event payloads, topology errors, text coordinates,
and display errors remain authoritative in Elixir. Generated Rust files, native
renderer structs, GPUI entities, AccessKit internals, and RustQ code-generation
modules are implementation details.

Snapshots are ephemeral renderer-independent runtime messages, not durable
files. Applications persist domain state and render fresh snapshots.

## Remote protocol validation

The internal remote protocol version identifies the one wire shape implemented
by the current source tree. Negotiation requires that exact version and the
required peer capabilities so mismatched development processes fail before
mounting a session.

Capabilities describe optional behavior within the current wire shape. They do
not preserve older protocol revisions. When the protocol changes before
0.1.0, the implementation, fixtures, and version may be changed or
replaced directly; no historical peer version is retained unless a concrete
development need requires it.

Presentation support advertisement is informational and cannot change mount
eligibility or application topology.

## Native and accessibility boundaries

The native NIF and pinned GPUI stack are implementation details. Elixir code
must not depend on generated Rust layouts or native renderer symbols.

Accessibility claims are limited to the semantics and actions documented in
[Accessibility](accessibility.html). Hob does
not claim arbitrary ARIA, DOM behavior, or uniform screen-reader behavior across
operating systems.

## Release policy

Public stability, deprecation periods, retained wire versions and a platform matrix will be
defined with 0.1.0. Until then names and behaviour can change between release candidates,
and the changelogs say what did.
