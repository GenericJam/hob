//! Icons (`Hob.Icon`): shapes in one colour, which is that of the text where they are painted.
//!
//! A tree has the drawing of each icon as the compiler wrote it (`Hob.Icon.SVG`): a line with the view
//! box and one for each shape. An SVG is made of it here, once for each drawing, and GPUI keeps the
//! mask it renders from that for each size. Only the shapes and attributes listed here get into it.

use crate::{decode_element_attrs, gpui};
use rustler::{Atom, Binary, NifResult, Term};
use std::collections::HashMap;
use std::sync::{Arc, LazyLock, Mutex, PoisonError};

/// The side of an icon without a size, in template points.
const SIDE: f32 = 16.0;

/// How much wider than the view box a line may be. Some 200,000 times as wide, the renderer panics, on
/// the thread that draws every window; before that, a curve takes it minutes. `Hob.Icon.SVG` has the
/// same limit, so that a file fails while the app is compiled.
const MAX_LINE: f32 = 1_000.0;

const SHAPES: [&str; 7] = [
    "path", "circle", "ellipse", "rect", "line", "polyline", "polygon",
];
const ATTRIBUTES: [&str; 27] = [
    "d",
    "cx",
    "cy",
    "r",
    "rx",
    "ry",
    "x",
    "y",
    "width",
    "height",
    "x1",
    "y1",
    "x2",
    "y2",
    "points",
    "transform",
    "fill",
    "fill-opacity",
    "fill-rule",
    "stroke",
    "stroke-dasharray",
    "stroke-dashoffset",
    "stroke-linecap",
    "stroke-linejoin",
    "stroke-miterlimit",
    "stroke-opacity",
    "stroke-width",
];

/// The drawings seen so far. An app has as many as its templates name, or at most the whole set.
static DRAWINGS: LazyLock<Mutex<HashMap<Box<[u8]>, IconDrawing>>> = LazyLock::new(Mutex::default);

#[derive(Clone, Debug)]
pub(crate) struct IconDrawing(Arc<Drawing>);

#[derive(Debug)]
struct Drawing {
    svg: String,
    view: [f32; 4],
    /// What GPUI keeps its masks by.
    key: gpui::SharedString,
}

/// The drawing of an icon. Rows of a list name the same few, so each is made once.
pub(crate) fn decode_drawing_attr(element: Term, name: Atom) -> NifResult<IconDrawing> {
    let text = decode_element_attrs(element)?
        .map_get(name)?
        .decode::<Binary>()?;
    IconDrawing::new(text.as_slice()).ok_or(rustler::Error::BadArg)
}

/// What a control of gpui-component shows as its icon, for the drawing in its attributes.
#[cfg(feature = "components")]
pub(crate) fn of_control(drawing: Option<&str>) -> Option<gpui_component::Icon> {
    Some(gpui_component::Icon::empty().data(svg_of(drawing)?.as_bytes()))
}

/// The drawing as an SVG in a square.
#[cfg(any(feature = "components", target_os = "macos"))]
pub(crate) fn svg_of(drawing: Option<&str>) -> Option<String> {
    Some(IconDrawing::new(drawing?.as_bytes())?.0.square())
}

/// The start of an SVG with this view box. What a shape doesn't say is as Lucide has it.
fn opening([x, y, width, height]: [f32; 4]) -> String {
    format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"{x} {y} {width} {height}\" \
         fill=\"none\" stroke=\"black\" stroke-width=\"2\" stroke-linecap=\"round\" \
         stroke-linejoin=\"round\">"
    )
}

impl Drawing {
    /// Nothing, if it isn't one of `Hob.Icon.SVG`.
    fn new(drawing: &str, key: gpui::SharedString) -> Option<Self> {
        let mut lines = drawing.split('\n');
        let view = lines
            .next()?
            .split(' ')
            .map(|number| {
                number
                    .parse::<f32>()
                    .ok()
                    .filter(|number| number.is_finite())
            })
            .collect::<Option<Vec<_>>>()?;
        let view = <[f32; 4]>::try_from(view).ok()?;
        if !(view[2] > 0.0 && view[3] > 0.0) {
            return None;
        }

        let mut svg = opening(view);
        for line in lines {
            let mut parts = line.split('\t');
            let shape = parts.next().filter(|shape| SHAPES.contains(shape))?;
            svg.push('<');
            svg.push_str(shape);
            for part in parts {
                let (name, value) = part.split_once('=')?;
                if !ATTRIBUTES.contains(&name) || !plain(value) {
                    return None;
                }
                svg.extend([" ", name, "=\"", value, "\""]);
            }
            svg.push_str("/>");
        }
        svg.push_str("</svg>");
        if !lines_fit(&svg, view[2].max(view[3])) {
            return None;
        }
        Some(Self { svg, view, key })
    }

    /// The same in the middle of a square, which is the place a control has for its icon. GPUI makes a
    /// picture as wide as its place, and a high one would stand out of it.
    #[cfg(any(feature = "components", target_os = "macos", test))]
    fn square(&self) -> String {
        let [x, y, width, height] = self.view;
        let side = width.max(height);
        let view = [
            x - (side - width) / 2.0,
            y - (side - height) / 2.0,
            side,
            side,
        ];
        opening(view) + &self.svg[opening(self.view).len()..]
    }
}

/// Whether the SVG can be read, and no line in it is far wider than `side`, with its transforms.
fn lines_fit(svg: &str, side: f32) -> bool {
    fn fits(group: &usvg::Group, side: f32) -> bool {
        group.children().iter().all(|node| match node {
            usvg::Node::Group(group) => fits(group, side),
            usvg::Node::Path(path) => path.stroke().is_none_or(|stroke| {
                let to = path.abs_transform();
                let scale = [to.sx, to.kx, to.ky, to.sy]
                    .iter()
                    .map(|part| part * part)
                    .sum::<f32>()
                    .sqrt();
                // Not for one that is no number either.
                stroke.width().get() * scale <= 2.0 * MAX_LINE * side
            }),
            usvg::Node::Image(_) | usvg::Node::Text(_) => false,
        })
    }

    usvg::Tree::from_str(svg, &usvg::Options::default()).is_ok_and(|tree| fits(tree.root(), side))
}

/// Numbers, words and transformations. No such value can end its attribute or point to another thing.
fn plain(value: &str) -> bool {
    value
        .bytes()
        .all(|byte| byte.is_ascii_alphanumeric() || b" .,+-()".contains(&byte))
}

impl IconDrawing {
    fn new(text: &[u8]) -> Option<Self> {
        let mut drawings = DRAWINGS.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(drawing) = drawings.get(text) {
            return Some(drawing.clone());
        }
        let key = format!("hob-icon-{}", drawings.len()).into();
        let drawing = Self(Arc::new(Drawing::new(
            std::str::from_utf8(text).ok()?,
            key,
        )?));
        drawings.insert(text.into(), drawing.clone());
        Some(drawing)
    }

    /// Painted as large as fits in the middle of `bounds`, in the colour of the text there.
    fn paint(&self, bounds: gpui::Bounds<gpui::Pixels>, window: &mut gpui::Window, cx: &gpui::App) {
        let Drawing { svg, key, view, .. } = &*self.0;
        let [_x, _y, width, height] = view;
        let scale =
            (f32::from(bounds.size.width) / width).min(f32::from(bounds.size.height) / height);
        if scale <= 0.0 {
            return;
        }
        let place = gpui::Bounds::centered_at(
            bounds.center(),
            gpui::size(gpui::px(width * scale), gpui::px(height * scale)),
        );
        let color = window.text_style().color;
        let unmoved = gpui::TransformationMatrix::unit();
        // It fails where the graphics card has no room for the mask: then the icon is missing.
        let _ = window.paint_svg(place, key.clone(), Some(svg.as_bytes()), unmoved, color, cx);
    }
}

/// An icon: as large as a line of text, unless it has a size. A row with too little room takes none of it.
pub(crate) fn element(
    drawing: IconDrawing,
    mut style: crate::StyleAttrs,
    label: Option<String>,
    id: Option<String>,
    element_id: String,
    context: &crate::element::ElementRenderContext<'_, '_>,
    observer: Option<gpui::AnyElement>,
) -> gpui::AnyElement {
    use crate::element::state_style::{apply_press_states, apply_states};
    use gpui::{
        InteractiveElement, IntoElement, ParentElement, StatefulInteractiveElement, Styled,
    };

    let side = gpui::px(SIDE * context.runtime.ui_scale());
    let states = style.states.take().unwrap_or_default();
    let drawn = gpui::canvas(
        |_bounds, _window, _cx| (),
        move |bounds, (), window, cx| drawing.paint(bounds, window, cx),
    )
    .size_full();
    let element =
        crate::apply_generated_render_styles(gpui::div().flex_none().w(side).h(side), style);
    let element = apply_states(element, None, &states, false, context.cx)
        .child(drawn)
        .children(observer);
    let mut element = apply_press_states(element.id(element_id), states.press());
    if let Some(id) = id {
        element = element.accessibility_id(id.clone()).debug_selector(|| id);
    }
    match label {
        // Without one it is decoration, of which nobody is told.
        None => element,
        Some(label) => element.role(gpui::Role::Image).aria_label(label),
    }
    .into_any_element()
}

#[cfg(test)]
mod tests {
    use super::Drawing;

    fn drawing(text: &str) -> Option<Drawing> {
        Drawing::new(text, "icon".into())
    }

    #[test]
    fn a_line_far_wider_than_the_icon_is_refused() {
        for (shape, fits) in [
            ("path\td=M1 1h5v5z", true),
            ("path\td=M1 1h5v5z\tstroke-width=24000", true),
            ("path\td=M1 1h5v5z\tstroke-width=1e38", false),
            (
                "circle\tr=5\tstroke-width=1000000\ttransform=scale(1000)",
                false,
            ),
            ("path\td=M1 1h5v5z\ttransform=scale(1e9) scale(1e9)", false),
            (
                "path\td=M1 1h5v5z\tfill=black\tstroke=none\ttransform=scale(1e9)",
                true,
            ),
        ] {
            assert_eq!(
                drawing(&format!("0 0 24 24\n{shape}")).is_some(),
                fits,
                "{shape}"
            );
        }
    }

    #[test]
    fn a_drawing_becomes_an_svg() {
        let drawing = drawing("0 0 24 12\npath\td=M3 6h18\ncircle\tcx=1\tr=2\tfill=black").unwrap();
        let shapes = "<path d=\"M3 6h18\"/><circle cx=\"1\" r=\"2\" fill=\"black\"/></svg>";
        assert!(drawing.svg.contains("viewBox=\"0 0 24 12\""));
        assert!(drawing.svg.ends_with(shapes));
        assert!(drawing.square().contains("viewBox=\"0 -6 24 24\""));
        assert!(drawing.square().ends_with(shapes));
    }

    #[test]
    fn nothing_else_gets_into_it() {
        for text in [
            "",
            "0 0 24",
            "0 0 0 24",
            "0 0 NaN 24",
            "0 0 24 24\"><script",
            "0 0 24 24\nimage\thref=a",
            "0 0 24 24\npath\tstyle=a",
            "0 0 24 24\npath\td",
            "0 0 24 24\npath\td=M0 0\"/><text",
            "0 0 24 24\npath\tfill=url(#a)",
        ] {
            assert!(drawing(text).is_none(), "{text}");
        }
    }
}
