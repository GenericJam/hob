//! HOB PATCH: rounded overflow clips.
//!
//! Content masks are rectangles (every renderer's shaders clip to one), so what an element
//! with rounded corners and hidden overflow contains is clipped to its corners here, before
//! it reaches a renderer: quads and images take corner radii from the clip, paths are cut.

use crate::{
    Bounds, Corners, Overflow, Path, PathCurve, PathHalfPlane, Pixels, Point, Style, point, px,
};
use std::borrow::Cow;

/// The rounded rectangle an element that hides its overflow and rounds its corners clips
/// its content to: the content mask's rectangle with the element's inner corner radii
/// (the outer radii less the border the mask leaves out, as CSS does).
///
/// Content masks are rectangles, so primitives painted inside take extra corner radii
/// from it instead (`round`), and paths are cut to it (`clip_path`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RoundedClip {
    bounds: Bounds<Pixels>,
    corner_radii: Corners<Pixels>,
}

impl RoundedClip {
    /// How far a primitive's corner may stick out of the clip's corner and still count as
    /// filling it (layout rounding); a primitive reaching further keeps its own corners,
    /// which the content mask cuts off.
    const SLACK: Pixels = px(0.5);

    /// A clip to `bounds` with `corner_radii`.
    pub fn new(bounds: Bounds<Pixels>, corner_radii: Corners<Pixels>) -> Self {
        Self {
            bounds,
            corner_radii,
        }
    }

    pub(crate) fn largest_radius(&self) -> Pixels {
        let radii = &self.corner_radii;
        (radii.top_left.max(radii.top_right)).max(radii.bottom_right.max(radii.bottom_left))
    }

    /// The clip of an element at `bounds` with `style`, whose content mask is `mask`:
    /// `None` unless it hides its overflow both ways and rounds a corner.
    pub(crate) fn for_style(
        style: &Style,
        bounds: Bounds<Pixels>,
        mask: Bounds<Pixels>,
        rem_size: Pixels,
    ) -> Option<Self> {
        if style.overflow.x == Overflow::Visible || style.overflow.y == Overflow::Visible {
            return None;
        }

        let outer = style
            .corner_radii
            .to_pixels(rem_size)
            .clamp_radii_for_quad_size(bounds.size);
        let (left, top) = (mask.left() - bounds.left(), mask.top() - bounds.top());
        let (right, bottom) = (
            bounds.right() - mask.right(),
            bounds.bottom() - mask.bottom(),
        );
        let inner = |radius: Pixels, x: Pixels, y: Pixels| (radius - x.max(y)).max(px(0.));
        let corner_radii = Corners {
            top_left: inner(outer.top_left, left, top),
            top_right: inner(outer.top_right, right, top),
            bottom_right: inner(outer.bottom_right, right, bottom),
            bottom_left: inner(outer.bottom_left, left, bottom),
        };

        (corner_radii != Corners::default()).then(|| Self::new(mask, corner_radii))
    }

    /// `radii` for a primitive at `bounds` painted inside this clip. A corner of the
    /// primitive that lies outside the clip's arc gets the largest radius whose rounding
    /// removes nothing inside the arc: the clip's radius when the corners coincide, less
    /// as the corner moves in (a corner rounding can't follow another circle exactly, so
    /// a sliver outside the arc may stay visible, but nothing inside it is cut). A corner
    /// inside the rounded shape, beside the clip's straight edges, or sticking out of
    /// the clip (cut by the content mask) keeps its radius.
    pub fn round(&self, bounds: Bounds<Pixels>, radii: Corners<Pixels>) -> Corners<Pixels> {
        let clip = self.bounds;
        let max_radius = bounds.size.width.min(bounds.size.height) / 2.;
        let corner = |radius: Pixels, clip_radius: Pixels, x: Pixels, y: Pixels| {
            if x < -Self::SLACK || y < -Self::SLACK {
                return radius;
            }
            let arc = px(Self::arc_radius(
                f32::from(clip_radius),
                f32::from(x).max(0.),
                f32::from(y).max(0.),
            ));
            radius.max(arc.min(max_radius))
        };

        Corners {
            top_left: corner(
                radii.top_left,
                self.corner_radii.top_left,
                bounds.left() - clip.left(),
                bounds.top() - clip.top(),
            ),
            top_right: corner(
                radii.top_right,
                self.corner_radii.top_right,
                clip.right() - bounds.right(),
                bounds.top() - clip.top(),
            ),
            bottom_right: corner(
                radii.bottom_right,
                self.corner_radii.bottom_right,
                clip.right() - bounds.right(),
                clip.bottom() - bounds.bottom(),
            ),
            bottom_left: corner(
                radii.bottom_left,
                self.corner_radii.bottom_left,
                bounds.left() - clip.left(),
                clip.bottom() - bounds.bottom(),
            ),
        }
    }

    /// The largest radius `r` for a corner inset `x` and `y` (both >= 0) from a clip
    /// corner of radius `clip_radius` whose rounding cuts nothing inside the clip's arc;
    /// 0 or less when the corner isn't outside the arc.
    ///
    /// With `u = R - min(x, y)` and `v = R - max(x, y)` (the corner's offsets from the
    /// arc's centre), the corner's arc stays outside the clip's while
    /// `r^2 - 2ur + u^2 + v^2 - R^2 >= 0`, so `r = u - sqrt(R^2 - v^2)`: `R` for a
    /// corner on the clip's, `<= 0` for one inside the arc (`u^2 + v^2 <= R^2`).
    fn arc_radius(clip_radius: f32, x: f32, y: f32) -> f32 {
        let (u, v) = (clip_radius - x.min(y), clip_radius - x.max(y));
        if v <= 0. {
            return 0.;
        }
        u - (clip_radius * clip_radius - v * v).sqrt()
    }

    /// Cuts `path` to this clip's rounded corners (the content mask cuts it to the
    /// rectangle), at most `tolerance` outside their arcs and never inside them.
    ///
    /// Each arc stands for the half-planes under its tangents, and cutting to a half-plane
    /// moves the parts of the contours beyond its line onto the line
    /// ([`PathCurve::cut`]). The contours stay closed, so the path winds around every
    /// point inside as before and around none beyond, whichever fill rule it has. Curves
    /// inside the arcs stay as they are, and a path with no other keeps its curves.
    pub fn clip_path(&self, path: &mut Path, tolerance: Pixels) {
        let Some(bounds) = path.bounds() else { return };
        let mut curves = Cow::Borrowed(path.curves());
        for corner in self.arc_corners() {
            if corner.square.intersects(&bounds)
                && !curves.iter().all(|curve| corner.contains(curve))
            {
                curves = Cow::Owned(corner.cut(&curves, f32::from(tolerance)));
            }
        }
        if let Cow::Owned(curves) = curves {
            path.set_curves(curves);
        }
    }

    /// The clip's rounded corners.
    fn arc_corners(&self) -> impl Iterator<Item = ArcCorner> {
        let clip = self.bounds;
        let radii = self.corner_radii;
        [
            (radii.top_left, clip.origin, point(-1., -1.)),
            (radii.top_right, clip.top_right(), point(1., -1.)),
            (radii.bottom_right, clip.bottom_right(), point(1., 1.)),
            (radii.bottom_left, clip.bottom_left(), point(-1., 1.)),
        ]
        .into_iter()
        .filter(|(radius, ..)| *radius > px(0.))
        .map(|(radius, corner, outward)| {
            let centre = point(corner.x - radius * outward.x, corner.y - radius * outward.y);
            ArcCorner {
                square: Bounds::from_corners(corner.min(&centre), corner.max(&centre)),
                centre: centre.map(f32::from),
                radius: f32::from(radius),
                outward,
            }
        })
    }
}

/// A rounded corner of a `RoundedClip`.
#[derive(Clone, Copy, Debug)]
struct ArcCorner {
    /// Between the arc's centre and the clip's corner: where the arc cuts.
    square: Bounds<Pixels>,
    centre: Point<f32>,
    radius: f32,
    /// The signs of the axes from the centre toward the clip's corner.
    outward: Point<f32>,
}

impl ArcCorner {
    /// How far the lines lie outside the arc: enough that rounding never puts a point
    /// inside the arc (`contains`) beyond one of them.
    const CLEARANCE: f32 = 1e-3;

    /// Whether all of `curve` lies under every tangent of the arc, by its box.
    fn contains(&self, curve: &PathCurve) -> bool {
        let reach = |p0: f32, p1: f32, centre: f32, outward: f32| {
            ((p0 - centre) * outward)
                .max((p1 - centre) * outward)
                .max(0.)
        };
        let x = reach(curve.p0.x, curve.p1.x, self.centre.x, self.outward.x);
        let y = reach(curve.p0.y, curve.p1.y, self.centre.y, self.outward.y);
        x * x + y * y <= self.radius * self.radius
    }

    /// `curves` cut by enough tangents of the arc that where two of them meet is at most
    /// `tolerance` from it (or as close as 64 allow). The clip's edges, which the content
    /// mask cuts, are the tangents at the arc's ends.
    fn cut(&self, curves: &[PathCurve], tolerance: f32) -> Vec<PathCurve> {
        use std::f32::consts::FRAC_PI_2;

        let max_step = 2. * (self.radius / (self.radius + tolerance.max(0.))).acos();
        let steps = (FRAC_PI_2 / max_step).ceil().clamp(1., 64.) as usize;
        let mut half_planes = smallvec::SmallVec::<[PathHalfPlane; 16]>::new();
        half_planes.extend((1..steps).map(|step| {
            let (sin, cos) = (FRAC_PI_2 * step as f32 / steps as f32).sin_cos();
            PathHalfPlane {
                centre: self.centre,
                normal: point(cos * self.outward.x, sin * self.outward.y),
                reach: self.radius + Self::CLEARANCE,
            }
        }));

        let mut result = Vec::with_capacity(curves.len() + 2 * steps);
        let (mut pieces, mut cut) = (Vec::new(), Vec::new());
        for curve in curves {
            if self.contains(curve) {
                result.push(*curve);
                continue;
            }
            pieces.clear();
            pieces.push(*curve);
            for half_plane in &half_planes {
                cut.clear();
                for piece in &pieces {
                    piece.cut(half_plane, &mut cut);
                }
                std::mem::swap(&mut pieces, &mut cut);
            }
            result.append(&mut pieces);
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{PathBuilder, size};
    use gpui_util::collections::FxHashMap;
    use proptest::prelude::*;

    const TOLERANCE: f32 = 0.05;

    fn clip(x: f32, y: f32, width: f32, height: f32, radii: [f32; 4]) -> RoundedClip {
        let [top_left, top_right, bottom_right, bottom_left] = radii.map(px);
        RoundedClip::new(
            Bounds::new(point(px(x), px(y)), size(px(width), px(height))),
            Corners {
                top_left,
                top_right,
                bottom_right,
                bottom_left,
            },
        )
    }

    /// How far `at` lies outside `clip` (negative inside it).
    fn outside(clip: &RoundedClip, at: Point<f32>) -> f32 {
        let bounds = clip.bounds.map(f32::from);
        let centre = bounds.center();
        let radius = f32::from(match (at.x < centre.x, at.y < centre.y) {
            (true, true) => clip.corner_radii.top_left,
            (false, true) => clip.corner_radii.top_right,
            (false, false) => clip.corner_radii.bottom_right,
            (true, false) => clip.corner_radii.bottom_left,
        });
        let x = (at.x - centre.x).abs() - bounds.size.width / 2. + radius;
        let y = (at.y - centre.y).abs() - bounds.size.height / 2. + radius;
        x.max(y).min(0.) + x.max(0.).hypot(y.max(0.)) - radius
    }

    /// Every endpoint begins as many curves as it ends, bit for bit: what the binner and
    /// the shaders need of a path (`path_winding::tests::endpoints_balance`).
    fn assert_closed(path: &Path) {
        let mut balance = FxHashMap::<(u32, u32), f32>::default();
        for curve in path.curves() {
            for (at, sign) in [(curve.p0, curve.sign), (curve.p1, -curve.sign)] {
                *balance.entry((at.x.to_bits(), at.y.to_bits())).or_default() += sign;
            }
        }
        for ((x, y), sum) in balance {
            let (x, y) = (f32::from_bits(x), f32::from_bits(y));
            assert_eq!(sum, 0., "({x}, {y}) isn't balanced");
        }
    }

    /// At every sample point the clips' content masks leave, the cut path is there exactly
    /// when the uncut path is and the point lies inside every rounded shape (either way
    /// next to an arc, or where curves pass so close that rounding decides). Returns how
    /// many points the cut left and took away.
    fn assert_cut_to(clips: &[RoundedClip], uncut: &Path) -> (usize, usize) {
        let mut cut = uncut.clone();
        for clip in clips {
            clip.clip_path(&mut cut, px(TOLERANCE));
        }
        assert_closed(&cut);
        assert_eq!(
            cut.bounds(),
            uncut.bounds(),
            "gradients are placed in the bounds"
        );

        let mask = clips
            .iter()
            .map(|clip| clip.bounds)
            .reduce(|mask, bounds| mask.intersect(&bounds))
            .unwrap()
            .map(f32::from);
        let (mut left, mut taken) = (0, 0);
        for column in 0..mask.size.width as usize {
            for row in 0..mask.size.height as usize {
                let at = point(
                    mask.origin.x + column as f32 + 0.237,
                    mask.origin.y + row as f32 + 0.261,
                );
                let distances = clips.iter().map(|clip| outside(clip, at));
                let distance = distances.clone().fold(f32::MIN, f32::max);
                if distances
                    .into_iter()
                    .any(|distance| (-0.01..=TOLERANCE + 0.01).contains(&distance))
                {
                    continue;
                }
                let at = at.map(px);
                let near =
                    [(-0.01, 0.), (0.01, 0.)].map(|(x, y)| point(at.x + px(x), at.y + px(y)));
                if near
                    .iter()
                    .any(|near| uncut.covers(*near) != uncut.covers(at))
                {
                    continue;
                }
                let expected = uncut.covers(at) && distance < 0.;
                left += usize::from(expected);
                taken += usize::from(uncut.covers(at) && !expected);
                assert_eq!(
                    cut.covers(at),
                    expected,
                    "{at:?}, {distance} px outside {clips:?}"
                );
            }
        }
        (left, taken)
    }

    fn polygon(points: &[(f32, f32)]) -> Path {
        let mut path = PathBuilder::fill();
        let points: Vec<_> = points.iter().map(|&(x, y)| point(px(x), px(y))).collect();
        path.add_polygon(&points, true);
        path.build().unwrap()
    }

    fn rectangle(left: f32, top: f32, right: f32, bottom: f32) -> Path {
        polygon(&[(left, top), (right, top), (right, bottom), (left, bottom)])
    }

    #[test]
    fn a_path_is_cut_to_rounded_shapes() {
        let cases = [
            clip(0., 0., 100., 100., [20.; 4]),
            // Pills and circles: arcs that meet on the clip's edges.
            clip(0.3, 0.7, 100., 60., [30.; 4]),
            clip(1000.5, 700.25, 60., 60., [30.; 4]),
            clip(0., 0., 7., 7., [3.5; 4]),
            // Unequal corners, one square.
            clip(10., 5., 100., 80., [40., 0., 12.5, 40.]),
        ];
        for clip in cases {
            let bounds = clip.bounds.map(f32::from);
            let (left, top) = (bounds.left(), bounds.top());
            let (right, bottom) = (bounds.right(), bounds.bottom());
            let filled = assert_cut_to(&[clip], &rectangle(left, top, right, bottom));
            assert!(filled.0 > 0 && filled.1 > 0, "{filled:?}");
            for path in [
                rectangle(left - 500., top - 5., right + 9., bottom + 700.),
                rectangle(left - 5., top + 2., right + 5., top + 5.),
                polygon(&[
                    (left - 9., top + 30.),
                    (left + 30., top - 9.),
                    (right, bottom),
                ]),
                // Outside the first corner's arc altogether, when it is a wide one.
                polygon(&[(left, top), (left + 4., top), (left, top + 4.)]),
            ] {
                assert_cut_to(&[clip], &path);
            }

            // An outline along the clip's edges, and a round spot on a corner.
            let mut outline = PathBuilder::stroke(px(6.));
            outline.add_polygon(
                &[(left, top), (right, top), (right, bottom), (left, bottom)]
                    .map(|(x, y)| point(px(x), px(y))),
                true,
            );
            assert_cut_to(&[clip], &outline.build().unwrap());
            let mut spot = PathBuilder::fill();
            let radius = point(px(9.), px(9.));
            spot.move_to(point(px(left - 5.), px(top + 3.)));
            spot.arc_to(
                radius,
                px(0.),
                false,
                true,
                point(px(left + 13.), px(top + 3.)),
            );
            spot.arc_to(
                radius,
                px(0.),
                false,
                true,
                point(px(left - 5.), px(top + 3.)),
            );
            assert_cut_to(&[clip], &spot.build().unwrap());
        }
    }

    #[test]
    fn nested_clips_cut_a_path_to_every_shape() {
        let clips = [
            clip(0., 0., 100., 100., [20.; 4]),
            clip(10., 0., 80., 100., [30.; 4]),
            clip(10., 10., 80., 80., [5., 35., 0., 20.]),
        ];
        assert_cut_to(&clips[..2], &rectangle(0., 0., 100., 100.));
        assert_cut_to(&clips, &rectangle(0., 0., 100., 100.));
    }

    #[test]
    fn a_path_inside_the_rounded_shape_keeps_its_curves() {
        let clip = clip(0., 0., 100., 100., [20.; 4]);
        for uncut in [
            polygon(&[(30., 5.), (70., 5.), (50., 95.)]),
            // Reaching into a corner's square, not past its arc.
            polygon(&[(10., 10.), (30., 8.), (30., 30.)]),
            // Past the clip's edges, away from its corners.
            rectangle(-10., 40., 110., 60.),
        ] {
            let mut cut = uncut.clone();
            clip.clip_path(&mut cut, px(TOLERANCE));
            assert!(std::ptr::eq(cut.curves(), uncut.curves()));
        }
    }

    /// Paths of lines, quadratic and cubic curves that cross themselves, filled by either
    /// rule or stroked.
    fn any_path() -> impl Strategy<Value = Path> {
        let at = || (-30f32..130., -30f32..130.).prop_map(|(x, y)| point(px(x), px(y)));
        let segment = (0..3, at(), at(), at());
        let contours = prop::collection::vec((at(), prop::collection::vec(segment, 2..6)), 1..3);
        (contours, 0..3).prop_map(|(contours, style)| {
            let mut path = match style {
                0 => PathBuilder::fill(),
                1 => PathBuilder::fill().with_style(crate::PathStyle::Fill(crate::FillOptions {
                    fill_rule: crate::FillRule::NonZero,
                })),
                _ => PathBuilder::stroke(px(4.)),
            };
            for (start, segments) in contours {
                path.move_to(start);
                for (kind, to, ctrl1, ctrl2) in segments {
                    match kind {
                        0 => path.line_to(to),
                        1 => path.curve_to(to, ctrl1),
                        _ => path.cubic_bezier_to(to, ctrl1, ctrl2),
                    }
                }
                path.close();
            }
            path.build().unwrap()
        })
    }

    proptest! {
        #[test]
        fn a_cut_path_is_where_the_path_and_the_rounded_shape_both_are(
            path in any_path(),
            radii in prop::array::uniform4(prop_oneof![Just(0f32), 0f32..40.]),
            inner in prop::array::uniform4(0f32..30.),
        ) {
            assert_cut_to(
                &[
                    clip(0., 0., 100., 80., radii),
                    clip(5., 0., 60., 80., inner),
                ],
                &path,
            );
        }
    }

    /// The cost of cutting paths: `cargo test --release -p gpui --lib clip_path_timing --
    /// --ignored --nocapture`.
    #[test]
    #[ignore = "a timing report, not a check"]
    fn clip_path_timing() {
        use std::time::Instant;

        // `count` triangles in a row, along the clip's top edge or well inside it.
        let strip = |count: usize, y: f32| {
            let step = 600. / count as f32;
            let mut path = PathBuilder::fill();
            for index in 0..count {
                let x = index as f32 * step;
                path.add_polygon(
                    &[(x, y), (x + step, y), (x + step / 2., y + 3.)]
                        .map(|(x, y)| point(px(x), px(y))),
                    true,
                );
            }
            path.build().unwrap()
        };
        for count in [1_000, 10_000] {
            for radius in [16., 256.] {
                let clip = clip(0., 0., 600., 600., [radius; 4]);
                for (case, y) in [("edge", -1.), ("inside", 300.)] {
                    let uncut = strip(count, y);
                    let time = |work: &dyn Fn() -> usize| {
                        (0..5)
                            .map(|_| {
                                let started = Instant::now();
                                let curves = work();
                                (started.elapsed(), curves)
                            })
                            .min()
                            .unwrap()
                    };
                    let (cutting, curves) = time(&|| {
                        let mut cut = uncut.clone();
                        clip.clip_path(&mut cut, px(TOLERANCE));
                        cut.curves().len()
                    });
                    let (binning, _) = time(&|| uncut.bin(2.).tiles().len());
                    println!(
                        "{count:>6} triangles, radius {radius:>3}, {case:<6}: cut {cutting:>9.2?} \
                         ({} -> {curves} curves), bin {binning:>9.2?}",
                        uncut.curves().len(),
                    );
                }
            }
        }
    }
}
