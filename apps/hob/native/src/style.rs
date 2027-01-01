use crate::{Length, Style};

impl From<Length> for gpui::Length {
    fn from(value: Length) -> Self {
        match value {
            Length::Auto => gpui::Length::Auto,
            Length::Pixels(value) => gpui::px(value).into(),
            Length::Rems(value) => gpui::rems(value).into(),
            Length::Fraction(value) => gpui::relative(value).into(),
        }
    }
}

impl From<Length> for gpui::DefiniteLength {
    fn from(value: Length) -> Self {
        match value {
            Length::Auto => gpui::DefiniteLength::default(),
            Length::Pixels(value) => gpui::px(value).into(),
            Length::Rems(value) => gpui::rems(value).into(),
            Length::Fraction(value) => gpui::relative(value),
        }
    }
}

/// The line under a text or through it: one or the other, or none. Each ends the other, also one that
/// comes from around the element or from another state of it, which a refinement alone can't.
pub trait TextLines: gpui::Styled + Sized {
    fn underlined(self) -> Self {
        self.text_lines(1., 0.)
    }

    fn struck_through(self) -> Self {
        self.text_lines(0., 1.)
    }

    fn without_lines(self) -> Self {
        self.text_lines(0., 0.)
    }

    /// The last of so many lines ends in "…" if there are more, as in a browser.
    fn clamped_lines(self, lines: u16) -> Self {
        self.line_clamp(usize::from(lines)).text_ellipsis()
    }

    fn text_lines(mut self, under: f32, through: f32) -> Self {
        let text = self.text_style();
        text.underline = Some(gpui::UnderlineStyle {
            thickness: gpui::px(under),
            ..Default::default()
        });
        text.strikethrough = Some(gpui::StrikethroughStyle {
            thickness: gpui::px(through),
            ..Default::default()
        });
        self
    }
}

impl<T: gpui::Styled> TextLines for T {}

mod generated {
    use super::{Style, TextLines};
    use gpui::Styled;

    include!("generated/style_application.rs");
}

pub use generated::apply;

fn length(value: Length) -> gpui::Length {
    match value {
        Length::Auto => gpui::Length::Auto,
        Length::Pixels(value) => gpui::px(value).into(),
        Length::Rems(value) => gpui::rems(value).into(),
        Length::Fraction(value) => gpui::relative(value).into(),
    }
}

fn definite_length(value: Length) -> Option<gpui::DefiniteLength> {
    match value {
        Length::Auto => None,
        Length::Pixels(value) => Some(gpui::px(value).into()),
        Length::Rems(value) => Some(gpui::rems(value).into()),
        Length::Fraction(value) => Some(gpui::relative(value)),
    }
}

pub fn apply_layout(mut element: gpui::Div, style: &Style) -> gpui::Div {
    use gpui::Styled;

    if let Some(width) = style.width.and_then(definite_length) {
        element = element.w(width);
    }
    if let Some(height) = style.height.and_then(definite_length) {
        element = element.h(height);
    }
    if let Some(value) = style.flex_grow {
        element = element.flex_grow(value);
    }
    if let Some(value) = style.flex_shrink {
        element = element.flex_shrink(value);
    }
    if let Some(value) = style.flex_basis {
        element = element.flex_basis(length(value));
    }
    if let Some(value) = style.opacity {
        element = element.opacity(value);
    }
    if let Some(value) = style.background {
        element = element.bg(gpui::rgba(value.drawn()));
    }
    if let Some(value) = style.color {
        element = element.text_color(gpui::rgba(value.drawn()));
    }
    if let Some(value) = style.gap {
        element = element.gap(gpui::px(value));
    }
    if let Some(value) = style.padding {
        element = element.p(gpui::px(value));
    }
    if let Some(value) = style.margin {
        element = element.m(length(value));
    }
    if let Some(value) = style.border_width {
        element = element.border(gpui::px(value));
    }
    if let Some(value) = style.border_color {
        element = element.border_color(gpui::rgba(value.drawn()));
    }
    if let Some(value) = style.border_radius {
        element = element.rounded(gpui::px(value));
    }
    element
}
