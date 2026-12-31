# Hob Native

hob's native library, with a vanilla and a `gpui-component` host. An app selects one
complete host. On macOS (Apple silicon), Linux (x86-64, glibc) and Windows (x86-64) the
library is downloaded and its checksum compared. Elsewhere it is compiled from source, which
needs Rust 1.100; `mix hob.doctor` says what is missing.

See the [native build guide](../hob/guides/deployment/native-builds.md).
