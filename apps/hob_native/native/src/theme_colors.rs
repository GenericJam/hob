//! The colours an application gives the component theme (`theme_colors` of
//! `Hob.Display.Native`), over gpui-component's default light and dark themes.
//!
//! A given colour goes into the theme's configuration, so gpui-component derives its hover
//! and pressed shades from it. The default themes also name some shades and surfaces
//! outright; those of a given colour are taken out first (`release`), or they would keep
//! the default hue.

use crate::gpui;
use gpui::{Hsla, SharedString};
use gpui_component::{Theme, ThemeConfig, ThemeConfigColors, ThemeMode, ThemeRegistry};
use hob_core::theme::{Palette, ThemeColor};
use std::rc::Rc;

/// The selected row of a `UI.data_table` in an application that gives no colour for it.
const TABLE_SELECTED: u32 = 0x1D4ED8;

/// Given colours the component theme has no field for as they are drawn here:
/// `UI.data_table`, the keyboard focus ring and `<scroll>`'s scrollbar are this crate's own, and a
/// card is the template's (`bg-card`).
/// None draws the default.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct AppColors {
    pub(crate) ring: Option<Hsla>,
    pub(crate) card: Option<Hsla>,
    pub(crate) card_foreground: Option<Hsla>,
    pub(crate) table_head: Option<Hsla>,
    pub(crate) table_head_foreground: Option<Hsla>,
    pub(crate) table_head_border: Option<Hsla>,
    pub(crate) table_row_border: Option<Hsla>,
    pub(crate) table_selected: Option<Hsla>,
    pub(crate) table_selected_foreground: Option<Hsla>,
    pub(crate) table_selected_border: Option<Hsla>,
    /// Whether the theme's `scrollbar_thumb` is the application's.
    pub(crate) scrollbar_thumb: bool,
}

impl gpui::Global for AppColors {}

impl AppColors {
    pub(crate) fn of(cx: &gpui::App) -> Self {
        cx.try_global::<Self>().copied().unwrap_or_default()
    }

    /// The selected row's background and text. Text the application gives no colour is
    /// white, or near black on a background too light for white.
    pub(crate) fn selected_row(&self) -> (Hsla, Hsla) {
        let background = self
            .table_selected
            .unwrap_or_else(|| gpui::rgb(TABLE_SELECTED).into());
        let foreground = self
            .table_selected_foreground
            .unwrap_or_else(|| readable_on(background));
        (background, foreground)
    }
}

/// White or near black (the light theme's text), whichever contrasts more with
/// `background`, by WCAG's contrast ratio.
fn readable_on(background: Hsla) -> Hsla {
    let dark = Hsla::from(gpui::rgb(0x0A0A0A));
    if contrast(gpui::white(), background) >= contrast(dark, background) {
        gpui::white()
    } else {
        dark
    }
}

/// WCAG's contrast ratio of two opaque colours.
fn contrast(a: Hsla, b: Hsla) -> f32 {
    let (a, b) = (luminance(a), luminance(b));
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}

fn luminance(color: Hsla) -> f32 {
    let gpui::Rgba { r, g, b, a: _ } = color.into();
    let [r, g, b] = [r, g, b].map(|channel| {
        if channel <= 0.04045 {
            channel / 12.92
        } else {
            ((channel + 0.055) / 1.055).powf(2.4)
        }
    });
    0.2126 * r + 0.7152 * g + 0.0722 * b
}

/// The colours templates name, as the theme has them now.
pub(crate) fn palette(cx: &gpui::App) -> Palette {
    use gpui_component::ActiveTheme;
    use ThemeColor::*;

    let own = AppColors::of(cx);
    let theme = cx.theme();
    let mut palette = Palette::LIGHT;
    for name in ThemeColor::ALL {
        let color = match name {
            Background => theme.background,
            Foreground => theme.foreground,
            Card => own.card.unwrap_or(theme.background),
            CardForeground => own.card_foreground.unwrap_or(theme.foreground),
            Popover => theme.popover,
            PopoverForeground => theme.popover_foreground,
            Primary => theme.primary,
            PrimaryForeground => theme.primary_foreground,
            Secondary => theme.secondary,
            SecondaryForeground => theme.secondary_foreground,
            Muted => theme.muted,
            MutedForeground => theme.muted_foreground,
            Accent => theme.accent,
            AccentForeground => theme.accent_foreground,
            Destructive => theme.danger,
            DestructiveForeground => theme.danger_foreground,
            Success => theme.success,
            SuccessForeground => theme.success_foreground,
            Warning => theme.warning,
            WarningForeground => theme.warning_foreground,
            Info => theme.info,
            InfoForeground => theme.info_foreground,
            Border => theme.border,
            Input => theme.input,
            Ring => theme.ring,
        };
        let gpui::Rgba { r, g, b, a } = color.into();
        let [r, g, b, a] = [r, g, b, a].map(|channel| (channel * 255.0).round() as u8);
        palette.set(*name, u32::from_be_bytes([r, g, b, a]));
    }
    palette
}

/// Makes `mode` the theme, with the `given` colours (name and 0xRRGGBB) and overlay
/// opacity over its default ones. An error names the one at fault and changes nothing.
pub(crate) fn apply(
    mode: ThemeMode,
    given: &[(String, u32)],
    overlay_opacity: Option<f64>,
    cx: &mut gpui::App,
) -> Result<(), String> {
    let registry = ThemeRegistry::global(cx);
    let default = if mode.is_dark() {
        registry.default_dark_theme()
    } else {
        registry.default_light_theme()
    };
    let (config, app_colors) = if given.is_empty() && overlay_opacity.is_none() {
        (default.clone(), AppColors::default())
    } else {
        let (config, app_colors) = configure(default, given, overlay_opacity)?;
        (Rc::new(config), app_colors)
    };

    let theme = Theme::global_mut(cx);
    if mode.is_dark() {
        theme.dark_theme = config;
    } else {
        theme.light_theme = config;
    }
    cx.set_global(app_colors);
    Theme::change(mode, None, cx);
    Ok(())
}

fn configure(
    default: &ThemeConfig,
    given: &[(String, u32)],
    overlay_opacity: Option<f64>,
) -> Result<(ThemeConfig, AppColors), String> {
    let mut config = default.clone();
    let mut app_colors = AppColors::default();
    // All of them before any colour is set: a given `scrollbar_thumb_hover` is also a
    // shade of `scrollbar_thumb`.
    for (name, _rgb) in given {
        release(&mut config.colors, name);
    }
    for (name, rgb) in given {
        set(&mut config.colors, &mut app_colors, name, *rgb)?;
    }
    let gives = |wanted: &str| given.iter().any(|(name, _rgb)| name == wanted);
    if gives("secondary") || gives("secondary_foreground") {
        // What the pointer is over in a menu, select or sidebar is drawn in the secondary
        // colour, so its text is that colour's.
        if !gives("accent_foreground") {
            config.colors.accent_foreground = config.colors.secondary_foreground.clone();
        }
        config.colors.sidebar_accent_foreground = config.colors.secondary_foreground.clone();
    }
    if let Some(opacity) = overlay_opacity {
        if !(0.0..=1.0).contains(&opacity) {
            return Err(format!(
                "theme overlay_opacity is not in 0.0..1.0: {opacity}"
            ));
        }
        let color = overlay_color(&config.colors);
        config.colors.overlay = Some(hex_with_alpha(color, opacity as f32));
    }
    Ok((config, app_colors))
}

/// Unsets the shades and surfaces that follow the colour `name`, for `apply_config` to
/// derive from it.
fn release(colors: &mut ThemeConfigColors, name: &str) {
    match name {
        "background" => {
            colors.accordion = None;
            colors.sidebar = None;
            colors.status_bar = None;
            colors.tab_active = None;
            colors.title_bar = None;
        }
        "foreground" => {
            colors.sidebar_foreground = None;
            colors.tab_active_foreground = None;
            colors.tab_foreground = None;
        }
        "border" => {
            colors.sidebar_border = None;
            colors.status_bar_border = None;
            colors.title_bar_border = None;
            colors.window_border = None;
        }
        "primary" => {
            colors.drag_border = None;
            colors.link = None;
            colors.link_active = None;
            colors.link_hover = None;
            colors.primary_active = None;
            colors.primary_hover = None;
            colors.progress_bar = None;
            colors.slider_bar = None;
        }
        "secondary" => {
            colors.accent = None;
            colors.secondary_active = None;
            colors.secondary_hover = None;
            colors.sidebar_accent = None;
            colors.switch = None;
        }
        "danger" => {
            colors.button_danger_foreground = None;
            colors.danger_active = None;
            colors.danger_hover = None;
        }
        "scrollbar_thumb" => colors.scrollbar_thumb_hover = None,
        _ => {}
    }
}

fn set(
    colors: &mut ThemeConfigColors,
    app_colors: &mut AppColors,
    name: &str,
    rgb: u32,
) -> Result<(), String> {
    if rgb > 0xFFFFFF {
        return Err(format!(
            "theme colour {name} is not in 0..0xFFFFFF: {rgb:#X}"
        ));
    }
    let hex = SharedString::from(format!("#{rgb:06x}"));
    let color = Some(Hsla::from(gpui::rgb(rgb)));
    match name {
        "background" => colors.background = Some(hex),
        "foreground" => colors.foreground = Some(hex),
        "border" => colors.border = Some(hex),
        "input" => colors.input = Some(hex),
        "ring" => {
            colors.ring = Some(hex);
            app_colors.ring = color;
        }
        "caret" => colors.caret = Some(hex),
        "selection" => colors.selection = Some(hex),
        "primary" => colors.primary = Some(hex),
        "primary_foreground" => colors.primary_foreground = Some(hex),
        "secondary" => colors.secondary = Some(hex),
        "secondary_foreground" => colors.secondary_foreground = Some(hex),
        "muted" => {
            colors.muted = Some(hex.clone());
            // The bar behind tabs: a muted surface with no name of its own.
            colors.tab_bar = Some(hex.clone());
            colors.tab_bar_segmented = Some(hex);
        }
        "muted_foreground" => colors.muted_foreground = Some(hex),
        "accent" => colors.accent = Some(hex),
        "accent_foreground" => colors.accent_foreground = Some(hex),
        "card" => app_colors.card = color,
        "card_foreground" => app_colors.card_foreground = color,
        "popover" => colors.popover = Some(hex),
        "popover_foreground" => colors.popover_foreground = Some(hex),
        "danger" => colors.danger = Some(hex),
        "danger_foreground" => colors.danger_foreground = Some(hex),
        "progress_bar" => colors.progress_bar = Some(hex),
        "overlay" => {
            // As see-through as the default: an opaque layer behind a dialog would hide the
            // window.
            let alpha = overlay_color(colors).a;
            colors.overlay = Some(hex_with_alpha(gpui::rgb(rgb).into(), alpha));
        }
        "scrollbar" => colors.scrollbar = Some(hex),
        "scrollbar_thumb" => {
            colors.scrollbar_thumb = Some(hex);
            app_colors.scrollbar_thumb = true;
        }
        "scrollbar_thumb_hover" => colors.scrollbar_thumb_hover = Some(hex),
        "table_head" => app_colors.table_head = color,
        "table_head_foreground" => app_colors.table_head_foreground = color,
        "table_head_border" => app_colors.table_head_border = color,
        "table_selected_border" => app_colors.table_selected_border = color,
        "table_row_border" => app_colors.table_row_border = color,
        "table_selected" => app_colors.table_selected = color,
        "table_selected_foreground" => app_colors.table_selected_foreground = color,
        _ => return Err(format!("unknown theme colour: {name}")),
    }
    Ok(())
}

fn overlay_color(colors: &ThemeConfigColors) -> Hsla {
    colors
        .overlay
        .as_ref()
        .and_then(|color| gpui_component::try_parse_color(color).ok())
        .unwrap_or_else(gpui::transparent_black)
}

fn hex_with_alpha(color: Hsla, alpha: f32) -> SharedString {
    let gpui::Rgba { r, g, b, a: _ } = color.into();
    let [r, g, b, a] = [r, g, b, alpha].map(|channel| (channel * 255.0).round() as u8);
    format!("#{r:02x}{g:02x}{b:02x}{a:02x}").into()
}

#[cfg(test)]
mod tests {
    use super::{apply, contrast, palette, AppColors, Palette, ThemeColor};
    use crate::gpui;
    use gpui::Hsla;
    use gpui_component::{ActiveTheme, Theme, ThemeMode};

    fn given(colors: &[(&str, u32)]) -> Vec<(String, u32)> {
        colors
            .iter()
            .map(|(name, rgb)| (name.to_string(), *rgb))
            .collect()
    }

    fn hex(color: Hsla) -> u32 {
        let gpui::Rgba { r, g, b, a: _ } = color.into();
        [r, g, b].iter().fold(0, |rgb, channel| {
            rgb << 8 | (channel * 255.0).round() as u32
        })
    }

    fn drawn(cx: &gpui::App) -> String {
        let theme = cx.theme();
        format!("{:?} {:?} {:?}", theme.mode, theme.colors, theme.tokens)
    }

    #[gpui::test]
    fn no_colours_draw_the_default_themes_also_after_some(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            for mode in [ThemeMode::Light, ThemeMode::Dark] {
                Theme::change(mode, None, cx);
                let default = drawn(cx);

                // Select options and menu items are drawn in the popover's text colour where
                // gpui-component takes the window's: by default they are the same.
                assert_eq!(cx.theme().popover_foreground, cx.theme().foreground);

                apply(mode, &[], None, cx).unwrap();
                assert_eq!(drawn(cx), default);

                apply(
                    mode,
                    &given(&[("primary", 0x0F766E), ("ring", 0x123456)]),
                    None,
                    cx,
                )
                .unwrap();
                assert_ne!(drawn(cx), default);

                apply(mode, &[], None, cx).unwrap();
                assert_eq!(drawn(cx), default);
                assert_eq!(AppColors::of(cx), AppColors::default());
            }
        });
    }

    #[gpui::test]
    fn each_mode_keeps_its_own_colours_over_switches(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            for _ in 0..2 {
                apply(
                    ThemeMode::Light,
                    &given(&[("input", 0x112233), ("table_selected", 0xCCFBF1)]),
                    None,
                    cx,
                )
                .unwrap();
                assert_eq!(hex(cx.theme().input), 0x112233);
                assert_eq!(AppColors::of(cx).table_selected.map(hex), Some(0xCCFBF1));

                apply(ThemeMode::Dark, &given(&[("input", 0x445566)]), None, cx).unwrap();
                assert!(cx.theme().is_dark());
                assert_eq!(hex(cx.theme().input), 0x445566);
                assert_eq!(AppColors::of(cx).table_selected, None);
            }
        });
    }

    #[gpui::test]
    fn shades_of_a_given_colour_take_its_hue(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            // Pure red over the default neutrals: a shade that kept its default is grey.
            let red = given(&[
                ("primary", 0xFF0000),
                ("secondary", 0xFF0000),
                ("danger", 0xFF0000),
                ("scrollbar_thumb", 0xFF0000),
            ]);
            for mode in [ThemeMode::Light, ThemeMode::Dark] {
                apply(mode, &red, None, cx).unwrap();
                let theme = cx.theme();
                for (name, shade) in [
                    ("primary_hover", theme.primary_hover),
                    ("primary_active", theme.primary_active),
                    ("button_primary_hover", theme.button_primary_hover),
                    ("button_primary_active", theme.button_primary_active),
                    ("progress_bar", theme.progress_bar),
                    ("slider_bar", theme.slider_bar),
                    ("secondary_hover", theme.secondary_hover),
                    ("secondary_active", theme.secondary_active),
                    ("accent", theme.accent),
                    ("sidebar_accent", theme.sidebar_accent),
                    ("switch", theme.switch),
                    ("danger_hover", theme.danger_hover),
                    ("danger_active", theme.danger_active),
                    ("button_danger_foreground", theme.button_danger_foreground),
                    ("button_danger_hover", theme.button_danger_hover),
                    ("scrollbar_thumb_hover", theme.scrollbar_thumb_hover),
                ] {
                    let color = gpui::Rgba::from(shade);
                    assert!(
                        color.r > color.g + 0.3 && color.r > color.b + 0.3,
                        "{name} in {mode:?}: {color:?}"
                    );
                }
            }
        });
    }

    #[gpui::test]
    fn a_given_hover_colour_wins_and_the_overlay_stays_see_through(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            for mode in [ThemeMode::Light, ThemeMode::Dark] {
                apply(mode, &[], None, cx).unwrap();
                let alpha = cx.theme().overlay.a;
                apply(
                    mode,
                    &given(&[
                        ("scrollbar_thumb_hover", 0x00FF00),
                        ("scrollbar_thumb", 0xFF0000),
                        ("overlay", 0x0000FF),
                    ]),
                    None,
                    cx,
                )
                .unwrap();
                assert_eq!(hex(cx.theme().scrollbar_thumb_hover), 0x00FF00);
                assert_eq!(hex(cx.theme().overlay), 0x0000FF);
                assert!((cx.theme().overlay.a - alpha).abs() < 0.01);
            }
        });
    }

    // WCAG 2.2, 1.4.3: 4.5 to 1 for text of the size controls have.
    #[gpui::test]
    fn text_of_the_default_themes_is_readable(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            let mut faint = Vec::new();
            for mode in [ThemeMode::Light, ThemeMode::Dark] {
                apply(mode, &[], None, cx).unwrap();
                let t = cx.theme();
                macro_rules! pairs {
                    ($($text:ident on $($background:ident)+;)+) => {
                        [$($((stringify!($text), t.colors.$text, stringify!($background), t.colors.$background)),+),+]
                    };
                }
                // As `outline_background` of gpui-component's buttons tints them.
                macro_rules! outlined {
                    ($($text:ident $normal:ident $hover:ident $active:ident;)+) => {
                        [$(
                            (stringify!($text), t.colors.$text, "outlined", t.colors.$normal.opacity(0.1)),
                            (stringify!($text), t.colors.$text, "outlined, hover", t.colors.$hover.opacity(0.2)),
                            (stringify!($text), t.colors.$text, "outlined, pressed", t.colors.$active.opacity(0.4)),
                        )+]
                    };
                }
                let outlined = outlined! {
                    primary primary primary_hover primary_active;
                    secondary_foreground secondary secondary_hover secondary_active;
                    button_danger_foreground danger danger_hover danger_active;
                    button_warning_foreground warning warning_hover warning_active;
                    button_success_foreground success success_hover success_active;
                    button_info_foreground info info_hover info_active;
                };
                for (text, color, name, background) in pairs! {
                    foreground on background popover list list_even list_hover list_active group_box
                        accordion table table_hover table_active table_even table_foot;
                    muted_foreground on background popover muted list group_box;
                    accent_foreground on accent;
                    popover_foreground on popover;
                    group_box_foreground on group_box;
                    description_list_label_foreground on description_list_label;
                    link on background;
                    link_hover on background;
                    link_active on background;
                    list_highlight_foreground on list popover;
                    button_foreground on button button_hover button_active;
                    button_primary_foreground on button_primary button_primary_hover
                        button_primary_active;
                    button_secondary_foreground on button_secondary button_secondary_hover
                        button_secondary_active;
                    button_danger_foreground on button_danger button_danger_hover
                        button_danger_active;
                    button_warning_foreground on button_warning button_warning_hover
                        button_warning_active;
                    button_success_foreground on button_success button_success_hover
                        button_success_active;
                    button_info_foreground on button_info button_info_hover button_info_active;
                    danger on background;
                    warning on background;
                    success on background;
                    info on background;
                    primary_foreground on primary;
                    secondary_foreground on secondary background;
                    danger_foreground on danger;
                    warning_foreground on warning;
                    success_foreground on success;
                    info_foreground on info;
                    sidebar_foreground on sidebar;
                    sidebar_accent_foreground on sidebar_accent;
                    sidebar_primary_foreground on sidebar_primary;
                    tab_foreground on tab_bar tab tab_bar_segmented;
                    tab_active_foreground on tab_active;
                    table_head_foreground on table_head;
                    table_foot_foreground on table_foot;
                }
                .into_iter()
                .chain(outlined)
                {
                    let background = t.background.blend(background);
                    let ratio = contrast(background.blend(color), background);
                    if ratio < 4.5 {
                        faint.push(format!("{mode:?}: {text} on {name} {ratio:.2}"));
                    }
                }
            }
            assert!(faint.is_empty(), "\n{}", faint.join("\n"));
        });
    }

    #[gpui::test]
    fn the_colours_templates_name_are_the_default_themes(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            for (mode, default) in [
                (ThemeMode::Light, Palette::LIGHT),
                (ThemeMode::Dark, Palette::DARK),
            ] {
                apply(mode, &[], None, cx).unwrap();
                for color in ThemeColor::ALL {
                    let (drawn, default) = (palette(cx).get(*color), default.get(*color));
                    let name = color.name();
                    assert_eq!(
                        drawn, default,
                        "{mode:?} {name}: {drawn:08X}, not {default:08X}"
                    );
                }
            }
        });
    }

    // As `text_of_the_default_themes_is_readable`, for what a template puts together by name.
    #[test]
    fn named_text_is_readable_on_what_it_belongs_to() {
        use ThemeColor::*;

        let mut faint = Vec::new();
        for (mode, palette) in [("light", Palette::LIGHT), ("dark", Palette::DARK)] {
            for (text, backgrounds) in [
                (
                    Foreground,
                    &[Background, Card, Popover, Muted, Accent, Secondary][..],
                ),
                (MutedForeground, &[Background, Card, Popover, Muted]),
                (CardForeground, &[Card]),
                (PopoverForeground, &[Popover]),
                (PrimaryForeground, &[Primary]),
                (SecondaryForeground, &[Secondary]),
                (AccentForeground, &[Accent]),
                (DestructiveForeground, &[Destructive]),
                (SuccessForeground, &[Success]),
                (WarningForeground, &[Warning]),
                (InfoForeground, &[Info]),
                (Primary, &[Background, Card]),
                (Destructive, &[Background, Card]),
                (Success, &[Background, Card]),
                (Warning, &[Background, Card]),
                (Info, &[Background, Card]),
            ] {
                for background in backgrounds {
                    let color = |name| Hsla::from(gpui::rgba(palette.get(name)));
                    let ratio = contrast(color(text), color(*background));
                    if ratio < 4.5 {
                        let (text, background) = (text.name(), background.name());
                        faint.push(format!("{mode}: {text} on {background} {ratio:.2}"));
                    }
                }
            }
        }
        assert!(faint.is_empty(), "\n{}", faint.join("\n"));
    }

    /// WCAG 1.4.11. The ring of a field is around it, that of the keyboard inside what has the focus.
    #[test]
    fn the_focus_is_seen_on_each_surface() {
        use ThemeColor::*;

        let mut faint = Vec::new();
        let keyboard = crate::element::state_style::FOCUS_RING_COLORS;
        for (palette, keyboard) in [Palette::LIGHT, Palette::DARK].into_iter().zip(keyboard) {
            let color = |name| Hsla::from(gpui::rgba(palette.get(name)));
            for surface in [Background, Card, Popover, Muted, Accent, Secondary, Primary] {
                for (ring, drawn) in [
                    ("field", color(Ring)),
                    ("keyboard", gpui::rgb(keyboard).into()),
                ] {
                    let ratio = contrast(drawn, color(surface));
                    if ratio < 3.0 {
                        faint.push(format!("{ring} on {} {ratio:.2}", surface.name()));
                    }
                }
            }
        }
        assert!(faint.is_empty(), "\n{}", faint.join("\n"));
    }

    #[gpui::test]
    fn an_applications_colours_are_the_ones_templates_name(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            let drawn = |names: &[(&str, u32)], color, cx: &mut gpui::App| {
                apply(ThemeMode::Dark, &given(names), None, cx).unwrap();
                palette(cx).get(color)
            };
            let none = Palette::DARK;
            for (name, color) in [
                ("background", ThemeColor::Background),
                ("danger", ThemeColor::Destructive),
                ("muted_foreground", ThemeColor::MutedForeground),
                ("accent", ThemeColor::Accent),
                ("accent_foreground", ThemeColor::AccentForeground),
                ("card", ThemeColor::Card),
                ("card_foreground", ThemeColor::CardForeground),
            ] {
                assert_eq!(drawn(&[(name, 0x123456)], color, cx), 0x123456FF, "{name}");
            }
            // A card is drawn on the background unless it has a colour of its own.
            assert_eq!(
                drawn(&[("background", 0x123456)], ThemeColor::Card, cx),
                0x123456FF
            );
            assert_eq!(drawn(&[], ThemeColor::Card, cx), none.get(ThemeColor::Card));
        });
    }

    #[test]
    fn selected_row_text_is_readable_on_the_background_given() {
        let row = |background: Option<u32>, text: Option<u32>| {
            let color = |rgb| Hsla::from(gpui::rgb(rgb));
            let colors = AppColors {
                table_selected: background.map(color),
                table_selected_foreground: text.map(color),
                ..AppColors::default()
            };
            let (background, text) = colors.selected_row();
            (hex(background), hex(text))
        };
        assert_eq!(row(None, None), (0x1D4ED8, 0xFFFFFF));
        assert_eq!(row(Some(0xCCFBF1), None), (0xCCFBF1, 0x0A0A0A));
        assert_eq!(row(Some(0x134E4A), None), (0x134E4A, 0xFFFFFF));
        assert_eq!(row(Some(0xCCFBF1), Some(0x0F766E)), (0xCCFBF1, 0x0F766E));
        assert_eq!(row(None, Some(0xFDE68A)), (0x1D4ED8, 0xFDE68A));
    }

    #[gpui::test]
    fn highlighted_options_take_the_text_colour_given_for_their_background(
        cx: &mut gpui::TestAppContext,
    ) {
        cx.update(|cx| {
            gpui_component::init(cx);
            for mode in [ThemeMode::Light, ThemeMode::Dark] {
                apply(mode, &[], None, cx).unwrap();
                let default = cx.theme().accent_foreground;
                apply(
                    mode,
                    &given(&[("secondary_foreground", 0xFFFF00)]),
                    None,
                    cx,
                )
                .unwrap();
                assert_eq!(hex(cx.theme().accent_foreground), 0xFFFF00);
                // The popover's text is the options' at rest: the highlighted one keeps its.
                apply(mode, &given(&[("popover_foreground", 0x00FF00)]), None, cx).unwrap();
                assert_eq!(cx.theme().accent_foreground, default);
                assert_eq!(hex(cx.theme().popover_foreground), 0x00FF00);
            }
        });
    }

    #[gpui::test]
    fn the_overlay_takes_the_opacity_given_with_or_without_its_colour(
        cx: &mut gpui::TestAppContext,
    ) {
        cx.update(|cx| {
            gpui_component::init(cx);
            for mode in [ThemeMode::Light, ThemeMode::Dark] {
                apply(mode, &given(&[("overlay", 0x0E131B)]), Some(0.5), cx).unwrap();
                assert_eq!(hex(cx.theme().overlay), 0x0E131B);
                assert!((cx.theme().overlay.a - 0.5).abs() < 0.01);

                apply(mode, &[], Some(0.0), cx).unwrap();
                assert_eq!(cx.theme().overlay.a, 0.0);

                apply(mode, &[], Some(1.0), cx).unwrap();
                assert_eq!(hex(cx.theme().overlay), 0x000000);
                assert_eq!(cx.theme().overlay.a, 1.0);
            }
        });
    }

    #[gpui::test]
    fn a_wrong_colour_is_named_and_changes_nothing(cx: &mut gpui::TestAppContext) {
        cx.update(|cx| {
            gpui_component::init(cx);
            let before = drawn(cx);
            let unknown = given(&[("primary", 0xFF0000), ("primry", 0)]);
            assert_eq!(
                apply(ThemeMode::Dark, &unknown, None, cx),
                Err("unknown theme colour: primry".to_string())
            );
            let wide = given(&[("primary", 0x1000000)]);
            assert_eq!(
                apply(ThemeMode::Dark, &wide, None, cx),
                Err("theme colour primary is not in 0..0xFFFFFF: 0x1000000".to_string())
            );
            assert_eq!(
                apply(ThemeMode::Dark, &[], Some(1.5), cx),
                Err("theme overlay_opacity is not in 0.0..1.0: 1.5".to_string())
            );
            assert_eq!(drawn(cx), before);
        });
    }
}
