defmodule Hob.Maintainer.Notices.ByHand do
  @moduledoc """
  What a person had to look up, because the package doesn't say it or says it only in its
  source files.

  Each decision names exact versions, so a new version stops `mix hob.notices` until someone
  has looked again. `texts` are files of the package (a pattern works too), or `ours:` files
  in `dev/hob/maintainer/notices/texts`. Of a source file only the comments with a copyright
  are taken. `license` is for packages that declare none.
  """

  @type decision :: %{
          for: [String.t()],
          license: String.t() | nil,
          texts: [String.t()],
          why: String.t()
        }

  @doc "All decisions."
  @spec all() :: [decision()]
  def all do
    [
      decide(
        [
          "block2 0.6.2",
          "objc-sys 0.3.5",
          "objc2 0.5.2",
          "objc2 0.6.4",
          "objc2-app-kit 0.2.2",
          "objc2-encode 4.1.0",
          "objc2-foundation 0.2.2",
          "objc2-foundation 0.3.2"
        ],
        [texts: ["ours:objc2.txt", "ours:objc2-new.txt"]],
        "MIT without a text. These are the two that github.com/madsmtm/objc2 has had: " <>
          "LICENSE.txt until 2025 (at 4fc083f) and today's LICENSE-MIT.txt (at ee9a7ad)."
      ),
      decide(
        ["malloc_buf 0.0.6"],
        [texts: ["ours:malloc_buf.txt"]],
        "MIT without a text. This is the one its author added to github.com/SSheldon/malloc_buf " <>
          "later (d9a3e53)."
      ),
      decide(
        ["harfrust 0.5.2"],
        [texts: ["ours:harfrust.txt"]],
        "MIT without a text. From github.com/harfbuzz/harfrust at the crate's commit, efdae31."
      ),
      decide(
        ["pulp-wasm-simd-flag 0.1.1"],
        [texts: ["ours:pulp.txt"]],
        "MIT without a text. From the crate `pulp`, which is in the same repository."
      ),
      decide(
        ["rust-i18n-macro 4.2.1", "rust-i18n-support 4.2.1"],
        [texts: ["ours:rust-i18n.txt"]],
        "MIT without a text. From the crate `rust-i18n`, which is in the same repository."
      ),
      decide(
        ["seahash 4.1.0"],
        [texts: ["ours:seahash.txt"]],
        "MIT without a text. From gitlab.redox-os.org/redox-os/seahash; it names no " <>
          "copyright holder. The manifest names ticki and Tom Almeida as authors."
      ),
      decide(
        ["taffy 0.16.1"],
        [texts: ["ours:taffy.txt"]],
        "MIT without a text. From github.com/DioxusLabs/taffy at the crate's commit, d0ab9cf."
      ),
      decide(
        ["zed-xim-ctext 0.3.0", "zed-xim-parser 0.3.0"],
        [texts: ["ours:xim.txt"]],
        "MIT without a text. From the crate `zed-xim`, which is in the same repository."
      ),
      decide(
        ["freetype-sys 0.20.1"],
        [
          texts: [
            "freetype2/docs/FTL.TXT",
            "freetype2/src/bdf/README",
            "freetype2/src/pcf/README",
            "freetype2/src/gzip/zlib.h",
            "freetype2/src/autofit/ft-hb.c",
            "freetype2/src/base/fthash.c"
          ]
        ],
        "Its MIT licence is for the bindings. It also compiles FreeType into the library when " <>
          "the build machine has no FreeType 2.12.1 or newer; the releases' Ubuntu 22.04 has 2.11.1. Of " <>
          "FreeType's two licences this is the FreeType License, not GPL-2.0, with the texts of " <>
          "the parts that have their own."
      ),
      decide(
        ["wayland-client 0.31.15"],
        [texts: ["wayland.xml"]],
        "The code is generated from this protocol file, which has its own MIT notice."
      ),
      decide(
        ["wayland-protocols 0.32.13"],
        [texts: ["protocols/{stable,staging,unstable}/**/*.xml"]],
        "The code is generated from these protocol files, which have their own MIT notices."
      ),
      decide(
        ["wayland-protocols-wlr 0.3.12"],
        [texts: ["wlr-protocols/unstable/wlr-layer-shell-unstable-v1.xml"]],
        "The code hob uses is generated from this protocol file, which has its own notice in " <>
          "the terms of the X Window System."
      ),
      decide(
        ["xkbcommon 0.8.0"],
        [texts: ["src/xkb/keysyms.rs"]],
        "The key names come from X.Org's headers, with their notices."
      ),
      decide(
        [
          "accesskit 0.24.1",
          "accesskit_atspi_common 0.19.1",
          "accesskit_consumer 0.38.0",
          "accesskit_macos 0.26.3",
          "accesskit_windows 0.34.0"
        ],
        [texts: ["ours:chromium.txt"]],
        "Parts come from Chromium under BSD-3-Clause. The source files point to " <>
          "LICENSE.chromium, which the crates leave out; this is it, from " <>
          "github.com/AccessKit/accesskit at e3d1bcf."
      ),
      decide(
        ["futures-channel 0.3.34"],
        [texts: ["src/mpsc/queue.rs"]],
        "The queue is Dmitry Vyukov's, under BSD-2-Clause."
      ),
      decide(
        ["image 0.25.10"],
        [texts: ["src/codecs/jpeg/transform.rs"]],
        "The JPEG transform comes from the Independent JPEG Group's library, under its terms."
      ),
      decide(
        ["gpui 0.3.0", "gpui_renderer_d3d11 0.3.0", "gpui_renderer_wgpu 0.3.0"],
        [texts: ["ours:microsoft-terminal.txt"]],
        "The gamma correction of text comes from Microsoft's Terminal, under MIT. From " <>
          "github.com/microsoft/terminal at 1283c0f, the commit the source files name."
      ),
      decide(
        ["gpui_platform_apple 0.3.0", "gpui_renderer_d3d11 0.3.0", "gpui_renderer_wgpu 0.3.0"],
        [texts: ["ours:slug.txt"]],
        "The drawing of curves comes from Eric Lengyel's Slug, under MIT. From " <>
          "github.com/EricLengyel/Slug at be3c13e, the commit the source files name."
      ),
      decide(
        ["gpui_platform_linux 0.3.0"],
        [texts: ["src/linux/x11/clipboard.rs"]],
        "The X11 clipboard comes from arboard, under Apache-2.0 or MIT."
      ),
      decide(
        ["gpui_platform_macos 0.3.0"],
        [texts: ["ours:display-link.txt"]],
        "The display link comes from the crate display-link, under MIT. From " <>
          "github.com/BrainiumLLC/display-link at 3278013; it names no copyright holder."
      ),
      decide(
        ["gpui_http_client 0.3.0"],
        [texts: ["ours:isahc.txt"]],
        "The body of a request comes from isahc, under MIT. From github.com/sagebind/isahc at " <>
          "5c533f1, the commit the source file names."
      ),
      decide(
        ["gpui-base 1.2.0"],
        [
          texts: [
            "ours:html5minify.txt",
            "ours:d3-shape.txt",
            "ours:d3-scale.txt",
            "ours:d3-sankey.txt"
          ]
        ],
        "It has a copy of the crate html5minify, which is MIT without a text anywhere, and " <>
          "charts made after d3-shape and d3-scale (ISC) and d3-sankey (BSD-3-Clause), which its " <>
          "source files name. D3's texts are today's: 4897863, 69056cd and bb7233e."
      ),
      decide(
        ["resvg 0.49.0"],
        [texts: ["ours:getreuer.txt", "ours:fastblur.txt"]],
        "One blur comes from Pascal Getreuer, under BSD-2-Clause, says the source file; his page " <>
          "is gone. The other comes from fastblur, under MIT. From github.com/fschutt/fastblur " <>
          "at 3c3b9db; it names no copyright holder."
      ),
      decide(
        ["accesskit_unix 0.22.1"],
        [texts: ["src/executor.rs"]],
        "A part comes from zbus, under MIT. The text of the licence is with zbus."
      ),
      decide(
        ["color_quant 1.1.0"],
        [texts: ["src/lib.rs"]],
        "Anthony Dekker's notice for NeuQuant is in the source file and not in the licence file."
      ),
      decide(
        ["schemars 1.2.2"],
        [texts: ["src/_private/regex_syntax.rs"]],
        "A function comes from the crate regex-syntax, with its MIT notice."
      ),
      decide(
        ["uuid 1.26.0"],
        [texts: ["src/rng.rs"]],
        "A function comes from the crate getrandom, with its MIT notice."
      ),
      decide(
        ["num-bigint-dig 0.9.1"],
        [texts: ["ours:go.txt"]],
        "The greatest common divisor is made after Go's, under BSD-3-Clause. From " <>
          "github.com/golang/go at 64a77d9."
      ),
      decide(
        ["zbus 6.10.0", "zgvariant 2.0.0", "zvariant 5.15.2"],
        [],
        "All MIT. The function that prints a value says it is based on GLib's, which is " <>
          "LGPL-2.1-or-later. I compared them: it gives the same output format and keeps two of " <>
          "the comments, in Rust code of its own. Kept as MIT."
      )
    ]
  end

  defp decide(packages, options, why) do
    %{
      for: packages,
      license: options[:license],
      texts: Keyword.get(options, :texts, []),
      why: why
    }
  end
end
