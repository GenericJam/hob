use hob_core::Style;

pub fn refine<T>(mut component: T, style: Style) -> T
where
    T: gpui::Styled,
{
    use gpui::{Refineable, Styled};

    let mut refinement = hob_core::style::apply(gpui::div(), style);
    component.style().refine(refinement.style());
    component
}
