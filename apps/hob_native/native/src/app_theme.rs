//! Whether the app is light or dark, and its colours: what `Hob.Windows` (`:appearance`,
//! `:theme_colors`) and `Hob.Display.Native` (`:theme`) ask for. There is one for all windows, as
//! gpui-component has one theme.
//!
//! What is wanted is kept beside the thread that draws, so it can be said before GPUI starts. That
//! thread looks (`bring_up_to_date`) before it opens a window, when it is told of a new wish, and
//! when the system turns light or dark. All windows change in the same turn of its loop.

use crate::gpui;
use hob_core::theme::{Palette, ThemeColor};
use std::sync::{Mutex, MutexGuard, PoisonError};

/// The application's own colours for one mode (name and 0xRRGGBB), and the overlay's opacity.
#[derive(Clone, Debug, Default, PartialEq)]
pub(crate) struct Given {
    pub(crate) colors: Vec<(String, u32)>,
    pub(crate) overlay_opacity: Option<f64>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Appearance {
    System,
    Light,
    Dark,
}

#[derive(Clone, Debug)]
struct Wanted {
    appearance: Appearance,
    light: Given,
    dark: Given,
    /// Another for each wish.
    version: u64,
}

struct Shared {
    /// None until somebody asks for a theme that is kept up to date: then nothing here happens by
    /// itself, as for a `Hob.View`.
    wanted: Option<Wanted>,
    wishes: u64,
    /// What is drawn now, for who asks from another thread. None before the first theme.
    drawn: Option<(bool, Palette)>,
}

static SHARED: Mutex<Shared> = Mutex::new(Shared {
    wanted: None,
    wishes: 0,
    drawn: None,
});

fn shared() -> MutexGuard<'static, Shared> {
    SHARED.lock().unwrap_or_else(PoisonError::into_inner)
}

/// The mode that is drawn. Whoever observes it hears of each change.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Mode {
    pub(crate) dark: bool,
}

impl gpui::Global for Mode {}

/// Which wish was met last, and how.
#[derive(Clone, Copy, PartialEq)]
struct Met {
    version: u64,
    dark: bool,
}

impl gpui::Global for Met {}

/// Whether the app is drawn dark.
pub(crate) fn is_dark(cx: &gpui::App) -> bool {
    cx.try_global::<Mode>().is_some_and(|mode| mode.dark)
}

/// Whether the system is.
pub(crate) fn system_is_dark(appearance: gpui::WindowAppearance) -> bool {
    matches!(
        appearance,
        gpui::WindowAppearance::Dark | gpui::WindowAppearance::VibrantDark
    )
}

/// Keeps what is wanted from now on. `bring_up_to_date` does it.
pub(crate) fn want(appearance: Appearance, light: Given, dark: Given) {
    let mut shared = shared();
    shared.wishes += 1;
    shared.wanted = Some(Wanted {
        appearance,
        light,
        dark,
        version: shared.wishes,
    });
}

/// Nothing is kept up to date any more: somebody has set the theme by hand.
pub(crate) fn stop_following() {
    shared().wanted = None;
}

/// The mode drawn and its colours, from any thread.
pub(crate) fn drawn() -> Option<(bool, Palette)> {
    shared().drawn
}

/// Each colour a template can name, as 0xRRGGBBAA, from any thread. The default light ones before a
/// theme was set.
pub(crate) fn named_colors() -> Vec<(&'static str, u32)> {
    let palette = drawn().map_or(Palette::LIGHT, |(_dark, palette)| palette);
    ThemeColor::ALL
        .iter()
        .map(|color| (color.name(), palette.get(*color)))
        .collect()
}

/// Has every window drawn as is wanted now, if that is not what they show.
pub(crate) fn bring_up_to_date(cx: &mut gpui::App) -> Result<(), String> {
    let Some(wanted) = shared().wanted.clone() else {
        return Ok(());
    };
    let new = cx
        .try_global::<Met>()
        .is_none_or(|met| met.version != wanted.version);
    if new {
        // The frame around the contents, where the system lets an app choose (macOS).
        cx.set_window_appearance(match wanted.appearance {
            Appearance::System => None,
            Appearance::Light => Some(gpui::WindowAppearance::Light),
            Appearance::Dark => Some(gpui::WindowAppearance::Dark),
        });
    }
    let dark = match wanted.appearance {
        Appearance::System => system_is_dark(cx.window_appearance()),
        Appearance::Light => false,
        Appearance::Dark => true,
    };
    let met = Met {
        version: wanted.version,
        dark,
    };
    if cx.try_global::<Met>() == Some(&met) {
        return Ok(());
    }
    let given = if dark { &wanted.dark } else { &wanted.light };
    apply(dark, given, cx)?;
    cx.set_global(met);
    Ok(())
}

/// Draws every window light or dark from now on, with the `given` colours. An error names the one
/// at fault and changes nothing.
pub(crate) fn apply(dark: bool, given: &Given, cx: &mut gpui::App) -> Result<(), String> {
    let palette = apply_here(dark, given, cx)?;
    shared().drawn = Some((dark, palette));
    // What is set by hand isn't what was wanted before.
    if cx.has_global::<Met>() {
        cx.remove_global::<Met>();
    }
    Ok(())
}

/// The same for the windows of this thread's `App` only: each window of `Hob.Test` has one of its own.
pub(crate) fn apply_here(dark: bool, given: &Given, cx: &mut gpui::App) -> Result<Palette, String> {
    let palette = palette(dark, given, cx)?;
    palette.install();
    let mode = Mode { dark };
    if cx.try_global::<Mode>() != Some(&mode) {
        cx.set_global(mode);
    }
    cx.refresh_windows();
    Ok(palette)
}

#[cfg(feature = "components")]
fn palette(dark: bool, given: &Given, cx: &mut gpui::App) -> Result<Palette, String> {
    use gpui_component::ThemeMode;

    let mode = if dark {
        ThemeMode::Dark
    } else {
        ThemeMode::Light
    };
    crate::theme_colors::apply(mode, &given.colors, given.overlay_opacity, cx)?;
    Ok(crate::theme_colors::palette(cx))
}

/// Without the component library there is only what templates name.
#[cfg(not(feature = "components"))]
fn palette(dark: bool, given: &Given, _cx: &mut gpui::App) -> Result<Palette, String> {
    use ThemeColor::*;

    let mut palette = if dark { Palette::DARK } else { Palette::LIGHT };
    let of = |name: &str| {
        let given = given.colors.iter().find(|(known, _rgb)| known == name);
        given.map(|(_name, rgb)| rgb << 8 | 0xFF)
    };
    for color in ThemeColor::ALL {
        // What gpui-component takes from another colour where an application gives only that one.
        let from = match color {
            Card => of("background"),
            CardForeground => of("foreground"),
            Accent => of("secondary"),
            AccentForeground => of("secondary_foreground"),
            _ => None,
        };
        let name = match color {
            Destructive => "danger",
            DestructiveForeground => "danger_foreground",
            color => color.name(),
        };
        if let Some(rgba) = of(name).or(from) {
            palette.set(*color, rgba);
        }
    }
    Ok(palette)
}

/// The `app_theme` NIF: what the app should look like from now on, whether GPUI has started or not.
/// `appearance` is "system", "light" or "dark".
pub(crate) fn app_theme_impl<'a>(
    env: rustler::Env<'a>,
    appearance: String,
    light: (Vec<(String, u32)>, Option<f64>),
    dark: (Vec<(String, u32)>, Option<f64>),
) -> rustler::NifResult<rustler::Term<'a>> {
    let appearance = match appearance.as_str() {
        "system" => Appearance::System,
        "light" => Appearance::Light,
        "dark" => Appearance::Dark,
        _ => return Err(rustler::Error::BadArg),
    };
    let given = |(colors, overlay_opacity)| Given {
        colors,
        overlay_opacity,
    };
    want(appearance, given(light), given(dark));
    let result = match crate::runtime::running_gpui().filter(|commands| !commands.is_closed()) {
        // The first window finds it.
        None => Ok(()),
        Some(commands) => {
            let (reply, receiver) = std::sync::mpsc::sync_channel(1);
            commands
                .unbounded_send(crate::window::WindowCommand::FollowTheme { reply })
                .map_err(|_| "hob_runtime_stopped".to_string())
                .and_then(|()| {
                    receiver
                        .recv_timeout(std::time::Duration::from_secs(5))
                        .map_err(|_| "hob_command_timeout".to_string())?
                })
        }
    };
    crate::encode_command_result(env, result)
}

/// The `app_theme_drawn` NIF: `{:ok, {"light" | "dark", [{name, 0xRRGGBBAA}]}}`, or `{:ok, nil}` while
/// no theme was set yet.
pub(crate) fn app_theme_drawn_impl(env: rustler::Env) -> rustler::NifResult<rustler::Term> {
    let theme = drawn().map(|(dark, _palette)| {
        let mode = if dark { "dark" } else { "light" };
        (mode, named_colors())
    });
    crate::encode_command_result(env, Ok::<_, String>(theme))
}
