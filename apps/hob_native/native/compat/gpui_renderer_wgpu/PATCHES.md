# gpui_renderer_wgpu (patched copy)

The published crate `gpui_renderer_wgpu` 0.3.0 from crates.io, substituted through
`[patch.crates-io]`. Apache-2.0, as upstream. Every change carries a `HOB PATCH:` comment;
`diff -r` against the published crate shows nothing else but this file.

## Patch

**`WgpuRenderer::render_to_image`** (`src/wgpu_renderer.rs`, feature `test-support`), for the
inspector's screenshots on Linux (`PlatformWindow::render_to_image`; upstream implements it on
macOS and Windows only). It renders a scene with the window's own pipelines and atlas into a
texture of the surface's size and format that is never presented, and reads it back as RGBA.
`gpui_platform_linux` beside this crate calls it. Drop it once upstream has an equivalent.

0.3.0 has a headless renderer that does the same for tests, so most of the old patch is gone:

- Rendering is upstream's `WgpuRendererCore::render_frame`; the old `write_frame_globals` was
  dropped.
- Reading back is upstream's `WgpuHeadlessRenderer::read_image`, whose body is now
  `TargetReadback::read_image`, so both renderers can call it. Its lines are otherwise
  untouched, but for the check for GPU errors, which moved to the headless caller. The old
  `read_texture_rgba` and `unpad_rows_to_rgba` were dropped.
- The `test-support` feature and the `image` dependency are upstream's.

`TargetReadback` reads `Rgba8Unorm` and `Bgra8Unorm`, the two formats GPUI prefers for a
surface; for any other `render_to_image` fails with an error naming the format. The old copy
also read their sRGB variants.

## Tests

The old unit test of the row unpadding was dropped with its function: upstream's
`headless_renderer_captures_each_requested_size` (13-pixel rows, padded) and
`headless_renderer_draws_quads_with_distinct_colors` cover the shared code. The windowed side
is covered by the E2E suite's screenshots.
