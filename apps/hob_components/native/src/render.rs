/// The height a control has in the layout. A styled one is scaled already, the default ones here.
pub fn input_height(
    size: Option<&str>,
    styled_height: Option<gpui::DefiniteLength>,
    ui_scale: f32,
) -> f32 {
    let styled_height = styled_height.and_then(|height| match height {
        gpui::DefiniteLength::Absolute(gpui::AbsoluteLength::Pixels(height)) => {
            Some(f32::from(height))
        }
        _ => None,
    });

    styled_height.unwrap_or_else(|| {
        let height = match size {
            Some("xs") => 20.0,
            Some("sm") => 24.0,
            Some("lg") => 44.0,
            _ => 32.0,
        };
        height * ui_scale
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn component_input_sizes_are_bounded() {
        assert_eq!(input_height(Some("xs"), None, 1.0), 20.0);
        assert_eq!(input_height(Some("lg"), None, 1.5), 66.0);
        let styled = Some(gpui::px(50.0).into());
        assert_eq!(input_height(Some("lg"), styled, 1.5), 50.0);
        assert_eq!(input_height(Some("unknown"), None, 1.0), 32.0);
    }
}
