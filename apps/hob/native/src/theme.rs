//! The colours a template names (`bg-muted`), looked up when they are drawn.
//!
//! A style holds the name, so the app needs no new tree when the theme changes: the next frame draws
//! the new colours. The palette belongs to the thread that draws, as GPUI and its theme do.

use std::cell::Cell;

macro_rules! theme_colors {
    ($($name:ident $text:literal $light:literal $dark:literal,)+) => {
        /// A colour by its name in the theme. `Hob.Theme` has the same names.
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        pub enum ThemeColor {
            $($name),+
        }

        impl ThemeColor {
            pub const ALL: &'static [Self] = &[$(Self::$name),+];

            pub fn name(self) -> &'static str {
                match self {
                    $(Self::$name => $text),+
                }
            }

            pub fn from_name(name: &str) -> Option<Self> {
                match name {
                    $($text => Some(Self::$name),)+
                    _ => None,
                }
            }
        }

        impl Palette {
            /// The default themes' colours. `hob_nif` tests that they are gpui-component's.
            pub const LIGHT: Self = Self([$($light),+]);
            pub const DARK: Self = Self([$($dark),+]);
        }

        const COLORS: usize = [$($text),+].len();
    };
}

theme_colors! {
    Background "background" 0xFFFFFFFF 0x0A0A0AFF,
    Foreground "foreground" 0x0A0A0AFF 0xFAFAFAFF,
    Card "card" 0xFFFFFFFF 0x0A0A0AFF,
    CardForeground "card_foreground" 0x0A0A0AFF 0xFAFAFAFF,
    Popover "popover" 0xFFFFFFFF 0x0A0A0AFF,
    PopoverForeground "popover_foreground" 0x0A0A0AFF 0xFAFAFAFF,
    Primary "primary" 0x171717FF 0xFAFAFAFF,
    PrimaryForeground "primary_foreground" 0xFAFAFAFF 0x171717FF,
    Secondary "secondary" 0xE5E5E5FF 0x262626FF,
    SecondaryForeground "secondary_foreground" 0x171717FF 0xFAFAFAFF,
    Muted "muted" 0xF5F5F5FF 0x262626FF,
    MutedForeground "muted_foreground" 0x6B6B6BFF 0xA3A3A3FF,
    Accent "accent" 0xF5F5F5FF 0x262626FF,
    AccentForeground "accent_foreground" 0x171717FF 0xFAFAFAFF,
    Destructive "destructive" 0xDC2626FF 0xF87171FF,
    DestructiveForeground "destructive_foreground" 0xFAFAFAFF 0x0A0A0AFF,
    Success "success" 0x15803DFF 0x4ADE80FF,
    SuccessForeground "success_foreground" 0xFAFAFAFF 0x0A0A0AFF,
    Warning "warning" 0xB45309FF 0xFACC15FF,
    WarningForeground "warning_foreground" 0xFAFAFAFF 0x0A0A0AFF,
    Info "info" 0x0E7490FF 0x22D3EEFF,
    InfoForeground "info_foreground" 0xFAFAFAFF 0x0A0A0AFF,
    Border "border" 0xE5E5E5FF 0x262626FF,
    Input "input" 0xE5E5E5FF 0x2F2F2FFF,
    Ring "ring" 0x737373FF 0x737373FF,
}

/// Each named colour as 0xRRGGBBAA.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Palette([u32; COLORS]);

thread_local! {
    static PALETTE: Cell<Palette> = const { Cell::new(Palette::LIGHT) };
}

impl Palette {
    pub fn get(&self, color: ThemeColor) -> u32 {
        self.0[color as usize]
    }

    pub fn set(&mut self, color: ThemeColor, rgba: u32) {
        self.0[color as usize] = rgba;
    }

    /// Has what this thread draws from now on use these colours.
    pub fn install(self) {
        PALETTE.set(self);
    }

    pub fn installed() -> Self {
        PALETTE.get()
    }
}

/// A colour in a style.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StyleColor {
    /// 0xRRGGBBAA.
    Rgba(u32),
    /// By its name, and how much of it in percent: `bg-muted/50`.
    Theme(ThemeColor, u8),
}

impl StyleColor {
    /// 0xRRGGBBAA, as it is now.
    pub fn drawn(self) -> u32 {
        match self {
            Self::Rgba(rgba) => rgba,
            Self::Theme(color, percent) => {
                let rgba = Palette::installed().get(color);
                // As `Hob.Tailwind` does it for a colour of its own.
                let alpha = ((rgba & 0xFF) * u32::from(percent) + 50) / 100;
                (rgba & 0xFFFF_FF00) | alpha
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_is_the_colour_the_theme_has_now() {
        let muted = StyleColor::Theme(ThemeColor::Muted, 100);
        let half = StyleColor::Theme(ThemeColor::Muted, 50);
        assert_eq!(muted.drawn(), 0xF5F5F5FF);
        Palette::DARK.install();
        assert_eq!((muted.drawn(), half.drawn()), (0x262626FF, 0x26262680));
        let mut own = Palette::DARK;
        own.set(ThemeColor::Muted, 0x11223344);
        own.install();
        assert_eq!((muted.drawn(), half.drawn()), (0x11223344, 0x11223322));
        assert_eq!(StyleColor::Rgba(0x01020304).drawn(), 0x01020304);
    }

    #[test]
    fn every_colour_is_found_by_its_name() {
        for color in ThemeColor::ALL {
            assert_eq!(ThemeColor::from_name(color.name()), Some(*color));
        }
        assert_eq!(ThemeColor::from_name("mutd"), None);
    }
}
