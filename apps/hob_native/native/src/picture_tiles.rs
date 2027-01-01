//! Large pictures, drawn in tiles.
//!
//! The thread that draws copies to the graphics card what it draws for the first time, and no
//! window draws meanwhile. That is 4 to 6 ms for a megapixel, so a picture that is larger than
//! one tile goes there tile by tile, about `BUDGET` of each frame for all windows together and
//! only the tiles that are seen. Until a tile is there, its place shows the picture at another
//! size: the one seen before while the user zooms, else a small one that is uploaded at once.
//!
//! No two images are drawn over each other, so that a picture with clear parts looks the same.
//! Tiles have more of the picture around them than they show: GPUI draws an image from a whole
//! pixel of it to a whole pixel of the screen, and `Axis::seam` chooses a pair that fits the
//! picture's scale, for the two tiles that meet there.

use crate::gpui;
use crate::stream::render_image;
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

/// The longest side of a tile, with what it has around it.
const TILE: u32 = 1_024;
/// How much of the picture a tile has beyond each side that is inside of the picture.
const AROUND: u32 = 16;
/// How much of a frame goes into uploading tiles.
const BUDGET: Duration = Duration::from_millis(4);
const FRAME: Duration = Duration::from_micros(16_667);
/// What a tile takes before one was measured.
const FIRST_COST: Duration = Duration::from_millis(2);
/// The copies made as a tile is drawn are measured. The one into the graphics card's memory comes
/// at the end of the frame and takes as long again at most.
const UNMEASURED: u32 = 2;

/// Part of one side of a picture: what its tile shows, and what it has.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Span {
    from: u32,
    to: u32,
    has_from: u32,
    has_to: u32,
}

fn spans(length: u32) -> Vec<Span> {
    if length <= TILE {
        return vec![Span {
            from: 0,
            to: length,
            has_from: 0,
            has_to: length,
        }];
    }
    let count = length.div_ceil(TILE - 2 * AROUND);
    let edge = |index: u32| (u64::from(index) * u64::from(length) / u64::from(count)) as u32;
    (0..count)
        .map(|index| {
            let (from, to) = (edge(index), edge(index + 1));
            Span {
                from,
                to,
                has_from: from.saturating_sub(AROUND),
                has_to: (to + AROUND).min(length),
            }
        })
        .collect()
}

/// A picture at one of its sizes.
#[derive(Debug)]
pub(crate) struct Level {
    pub(crate) width: u32,
    pub(crate) height: u32,
    columns: Vec<Span>,
    rows: Vec<Span>,
    /// Row by row.
    tiles: Vec<Arc<gpui::RenderImage>>,
    /// In one piece, for corners that are rounder than a tile is large.
    joined: OnceLock<Arc<gpui::RenderImage>>,
}

impl Level {
    pub(crate) fn new(width: u32, height: u32, bgra: Vec<u8>) -> Self {
        let (columns, rows) = (spans(width), spans(height));
        let tiles = if columns.len() * rows.len() == 1 {
            vec![render_image(width, height, bgra)]
        } else {
            rows.iter()
                .flat_map(|row| columns.iter().map(move |column| (row, column)))
                .map(|(row, column)| cut(&bgra, width, *row, *column))
                .collect()
        };
        Self {
            width,
            height,
            columns,
            rows,
            tiles,
            joined: OnceLock::new(),
        }
    }

    /// The image of a picture that needs no tiles at this size.
    pub(crate) fn single(&self) -> Option<&Arc<gpui::RenderImage>> {
        match self.tiles.as_slice() {
            [image] => Some(image),
            _ => None,
        }
    }

    pub(crate) fn bytes(&self) -> u64 {
        let bytes = |image: &Arc<gpui::RenderImage>| image.as_bytes(0).map_or(0, <[u8]>::len);
        self.tiles.iter().map(|image| bytes(image) as u64).sum()
    }

    /// The pixels nobody else holds. Their images end with this call.
    pub(crate) fn into_images(self) -> Vec<gpui::RenderImage> {
        let images = self.tiles.into_iter().chain(self.joined.into_inner());
        images.filter_map(Arc::into_inner).collect()
    }

    fn joined(&self) -> &Arc<gpui::RenderImage> {
        self.joined.get_or_init(|| {
            let stride = self.width as usize * 4;
            let mut bgra = vec![0; stride * self.height as usize];
            self.each_tile(|row, column, image| {
                let pixels = image.as_bytes(0).unwrap_or_default();
                let has = (column.has_to - column.has_from) as usize * 4;
                let (skip, length) = (
                    (column.from - column.has_from) as usize * 4,
                    (column.to - column.from) as usize * 4,
                );
                for y in row.from..row.to {
                    let source = (y - row.has_from) as usize * has + skip;
                    let target = y as usize * stride + column.from as usize * 4;
                    bgra[target..target + length].copy_from_slice(&pixels[source..source + length]);
                }
            });
            render_image(self.width, self.height, bgra)
        })
    }

    fn each_tile(&self, mut each: impl FnMut(Span, Span, &Arc<gpui::RenderImage>)) {
        let mut tiles = self.tiles.iter();
        for row in &self.rows {
            for (column, image) in self.columns.iter().zip(tiles.by_ref()) {
                each(*row, *column, image);
            }
        }
    }
}

fn cut(bgra: &[u8], width: u32, row: Span, column: Span) -> Arc<gpui::RenderImage> {
    let stride = width as usize * 4;
    let (left, right) = (column.has_from as usize * 4, column.has_to as usize * 4);
    let (tile_width, tile_height) = (column.has_to - column.has_from, row.has_to - row.has_from);
    let mut pixels = Vec::with_capacity((right - left) * tile_height as usize);
    for y in row.has_from as usize..row.has_to as usize {
        pixels.extend_from_slice(&bgra[y * stride + left..y * stride + right]);
    }
    render_image(tile_width, tile_height, pixels)
}

/// One side of a place on the screen, in its pixels.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Side {
    from: f64,
    to: f64,
}

impl Side {
    fn and(self, other: Side) -> Side {
        Side {
            from: self.from.max(other.from),
            to: self.to.min(other.to),
        }
    }

    fn is_empty(self) -> bool {
        self.to <= self.from
    }

    fn middle(self) -> f64 {
        (self.from + self.to) / 2.0
    }
}

/// One side of a picture at one of its sizes, on the screen.
#[derive(Clone, Copy)]
struct Axis {
    place: Side,
    length: u32,
}

impl Axis {
    fn scale(self) -> f64 {
        (self.place.to - self.place.from) / f64::from(self.length)
    }

    fn at(self, pixel: u32) -> f64 {
        self.place.from + (f64::from(pixel) * self.scale()).round()
    }

    /// Where two tiles meet at this scale: near `pixel`, where the picture's pixel is nearest to
    /// a whole one of the screen. Both tiles end there, so what crosses it has no step.
    fn seam(self, pixel: u32) -> u32 {
        // The picture's own edges are on whole pixels.
        if pixel == 0 || pixel == self.length {
            return pixel;
        }
        let off = |pixel: u32| {
            let at = f64::from(pixel) * self.scale();
            (at - at.round()).abs()
        };
        // Both need one pixel beyond it, as GPUI mixes neighbours.
        (1..AROUND)
            .flat_map(|away| [pixel - away, pixel + away])
            .fold(pixel, |best, pixel| {
                if off(pixel) + 1e-6 < off(best) {
                    pixel
                } else {
                    best
                }
            })
    }

    /// The pixels of the screen on which the tile of `span` is. Each is of one tile.
    fn shown(self, span: Span) -> Side {
        Side {
            from: self.at(self.seam(span.from)),
            to: self.at(self.seam(span.to)),
        }
    }
}

/// What a window knows of the tiles it draws.
#[derive(Default)]
struct WindowTiles {
    /// Drawn in the last frame, so they are on the graphics card.
    drawn: HashSet<gpui::ImageId>,
    drawing: HashSet<gpui::ImageId>,
    /// Seen and not there yet, with how far from the middle of what is seen.
    missing: Vec<(f64, gpui::ImageId)>,
    /// Those to upload in this frame.
    next: HashSet<gpui::ImageId>,
    /// This frame uploads all it misses.
    all: bool,
}

impl WindowTiles {
    fn has(&self, image: &gpui::RenderImage) -> bool {
        self.drawn.contains(&image.id) || self.drawing.contains(&image.id)
    }
}

/// The time for uploads, which all windows share. It comes back as time passes.
struct Budget {
    left: f64,
    at: Instant,
    cost: f64,
}

impl Budget {
    /// How many tiles may be uploaded now.
    fn tiles(&mut self, now: Instant) -> usize {
        let passed = now.saturating_duration_since(self.at).as_secs_f64();
        let full = BUDGET.as_secs_f64();
        self.left = (self.left + passed * full / FRAME.as_secs_f64()).min(full);
        self.at = now;
        if self.left <= 0.0 {
            return 0;
        }
        ((self.left / self.cost) as usize).max(1)
    }

    fn took(&mut self, time: Duration) {
        let time = (time * UNMEASURED).as_secs_f64();
        self.left -= time;
        self.cost = (self.cost * 3.0 + time) / 4.0;
    }
}

thread_local! {
    static WINDOWS: RefCell<HashMap<gpui::WindowId, WindowTiles>> = RefCell::default();
    static UPLOADS: RefCell<Budget> = RefCell::new(Budget {
        left: BUDGET.as_secs_f64(),
        at: Instant::now(),
        cost: FIRST_COST.as_secs_f64(),
    });
}

/// A window's tiles, as long as it is open.
pub(crate) struct TilesOf(gpui::WindowId);

impl TilesOf {
    pub(crate) fn new(window: &gpui::Window) -> Self {
        Self(window.window_handle().window_id())
    }

    /// The window starts a draw: chooses the tiles to upload, of those its last draw missed. One
    /// that isn't seen any more was not asked for again, and is forgotten.
    pub(crate) fn draw_started(&self) {
        WINDOWS.with_borrow_mut(|windows| {
            let tiles = windows.entry(self.0).or_default();
            tiles.drawn = std::mem::take(&mut tiles.drawing);
            tiles.next.clear();
            let mut missing = std::mem::take(&mut tiles.missing);
            if missing.is_empty() {
                return;
            }
            let count = UPLOADS.with_borrow_mut(|budget| budget.tiles(Instant::now()));
            missing.sort_by(|one, other| one.0.total_cmp(&other.0));
            tiles
                .next
                .extend(missing.into_iter().take(count).map(|(_far, id)| id));
        });
    }
}

impl Drop for TilesOf {
    fn drop(&mut self) {
        // The thread that draws may be at its end, and what it kept gone.
        let _ = WINDOWS.try_with(|windows| windows.borrow_mut().remove(&self.0));
    }
}

/// Draws the window again with all tiles that its last frame missed, for a capture. A window that
/// is minimized draws no frames of its own, so to wait for them could take forever.
pub(crate) fn draw_sharp(window: &mut gpui::Window, cx: &mut gpui::App) {
    if is_sharp(window) {
        return;
    }
    let id = window.window_handle().window_id();
    let all = |all| {
        WINDOWS.with_borrow_mut(|windows| windows.entry(id).or_default().all = all);
    };
    all(true);
    window.refresh();
    window.draw(cx).clear(cx);
    all(false);
    // That frame isn't on the screen. The next one is, and has the tiles.
    window.refresh();
}

/// Whether all that the window's last frame showed of its pictures was there.
pub(crate) fn is_sharp(window: &gpui::Window) -> bool {
    WINDOWS.with_borrow(|windows| {
        windows
            .get(&window.window_handle().window_id())
            .is_none_or(|tiles| tiles.missing.is_empty())
    })
}

/// Draws a picture at the first of `levels`, which is in tiles, with the smaller ones after it
/// and `larger` ones before it to stand in. `place` is where all of it is.
pub(crate) fn paint(
    larger: &[Level],
    levels: &[Level],
    place: gpui::Bounds<gpui::Pixels>,
    corners: gpui::Corners<gpui::Pixels>,
    window: &mut gpui::Window,
) {
    let Some((level, smaller)) = levels.split_first() else {
        return;
    };
    let screen = Screen::new(place, corners, window);
    if screen.across.is_empty() || screen.down.is_empty() {
        return;
    }
    if !screen.can_round(level, window) {
        let _ = window.paint_image(place, place, corners, level.joined().clone(), 0, false);
        return;
    }

    let id = window.window_handle().window_id();
    let mut tiles = WINDOWS
        .with_borrow_mut(|windows| windows.remove(&id))
        .unwrap_or_default();
    let asked = !tiles.missing.is_empty();
    let small = smaller.iter().find(|level| level.single().is_some());
    let others: Vec<&Level> = smaller
        .iter()
        .filter(|level| level.single().is_none())
        .chain(larger.iter().rev())
        .collect();
    let (across, down) = screen.axes(level);

    level.each_tile(|row, column, image| {
        let part = (across.shown(column), down.shown(row));
        let seen = (part.0.and(screen.seen.0), part.1.and(screen.seen.1));
        if seen.0.is_empty() || seen.1.is_empty() {
            return;
        }
        let there = tiles.has(image);
        if there || tiles.all || tiles.next.contains(&image.id) {
            let start = Instant::now();
            let painted = screen.paint(level, (row, column), image, part, window);
            // A capture isn't a frame that could be late.
            if !there && !tiles.all {
                UPLOADS.with_borrow_mut(|budget| budget.took(start.elapsed()));
            }
            if painted {
                tiles.drawing.insert(image.id);
            }
            return;
        }
        let far = (seen.0.middle() - screen.middle.0).hypot(seen.1.middle() - screen.middle.1);
        tiles.missing.push((far, image.id));
        let other = others
            .iter()
            .copied()
            .find(|other| screen.has_all(other, seen, &tiles));
        if let Some(other) = other.or(small) {
            screen.paint_part(other, seen, &mut tiles, window);
        }
    });

    if !asked && !tiles.missing.is_empty() {
        window.request_animation_frame();
    }
    WINDOWS.with_borrow_mut(|windows| windows.insert(id, tiles));
}

/// Where a picture is on the screen, in its pixels.
struct Screen {
    scale: f64,
    corners: gpui::Corners<gpui::Pixels>,
    across: Side,
    down: Side,
    /// What is seen where the picture is, whether the picture reaches there or not.
    seen: (Side, Side),
    middle: (f64, f64),
}

impl Screen {
    fn new(
        place: gpui::Bounds<gpui::Pixels>,
        corners: gpui::Corners<gpui::Pixels>,
        window: &gpui::Window,
    ) -> Self {
        let factor = window.scale_factor();
        // As GPUI rounds places.
        let whole = |at: gpui::Pixels| {
            let at = f32::from(at) * factor;
            f64::from((at.abs() - 0.5).ceil().copysign(at))
        };
        let scale = f64::from(factor);
        let exact = |at: gpui::Pixels| f64::from(f32::from(at)) * scale;
        let mask = window.content_mask().bounds;
        let seen = (
            Side {
                from: exact(mask.left()),
                to: exact(mask.right()),
            },
            Side {
                from: exact(mask.top()),
                to: exact(mask.bottom()),
            },
        );
        Self {
            scale,
            corners,
            across: Side {
                from: whole(place.left()),
                to: whole(place.right()),
            },
            down: Side {
                from: whole(place.top()),
                to: whole(place.bottom()),
            },
            middle: (seen.0.middle(), seen.1.middle()),
            seen,
        }
    }

    fn axes(&self, level: &Level) -> (Axis, Axis) {
        (
            Axis {
                place: self.across,
                length: level.width,
            },
            Axis {
                place: self.down,
                length: level.height,
            },
        )
    }

    /// Whether each tile has room for a rounded corner, of the picture or of what clips it. GPUI
    /// rounds an image by half of its shorter side at most.
    fn can_round(&self, level: &Level, window: &gpui::Window) -> bool {
        let side = |side: Side| side.to - side.from;
        let radius = f32::from(self.corners.max().max(window.largest_rounded_clip()));
        let most = side(self.across).min(side(self.down));
        let needed = (2.0 * f64::from(radius) * self.scale).min(most);
        let (across, down) = self.axes(level);
        let enough =
            |axis: Axis, spans: &[Span]| spans.iter().all(|span| side(axis.shown(*span)) >= needed);
        enough(across, &level.columns) && enough(down, &level.rows)
    }

    /// Draws `part` of the screen from one tile.
    fn paint(
        &self,
        level: &Level,
        (row, column): (Span, Span),
        image: &Arc<gpui::RenderImage>,
        part: (Side, Side),
        window: &mut gpui::Window,
    ) -> bool {
        use gpui::{point, px};

        let (across, down) = self.axes(level);
        let (left, right) = (across.seam(column.from), across.seam(column.to));
        let (top, bottom) = (down.seam(row.from), down.seam(row.to));
        let (x, y) = (across.shown(column), down.shown(row));
        let points = |at: f64| px((at / self.scale) as f32);
        let bounds = |x: Side, y: Side| {
            gpui::Bounds::from_corners(
                point(points(x.from), points(y.from)),
                point(points(x.to), points(y.to)),
            )
        };
        // Where the whole tile would be.
        let whole = |side: Side, (from, to): (u32, u32), span: Span| {
            let scale = (side.to - side.from) / f64::from(to - from);
            Side {
                from: side.from - f64::from(from - span.has_from) * scale,
                to: side.to + f64::from(span.has_to - to) * scale,
            }
        };
        let tile = bounds(
            whole(x, (left, right), column),
            whole(y, (top, bottom), row),
        );
        // GPUI rounds a mask outward; a little less than the part comes out as the part.
        let less = |side: Side| Side {
            from: side.from + 0.1,
            to: side.to - 0.1,
        };
        let mask = gpui::ContentMask {
            bounds: bounds(less(part.0), less(part.1)),
        };
        let corner = |x: bool, y: bool, radius| if x && y { radius } else { px(0.0) };
        let (first, last) = (left == 0, right == level.width);
        let (upper, lower) = (top == 0, bottom == level.height);
        let corners = gpui::Corners {
            top_left: corner(first, upper, self.corners.top_left),
            top_right: corner(last, upper, self.corners.top_right),
            bottom_right: corner(last, lower, self.corners.bottom_right),
            bottom_left: corner(first, lower, self.corners.bottom_left),
        };
        window.with_content_mask(Some(mask), |window| {
            window
                .paint_image(bounds(x, y), tile, corners, image.clone(), 0, false)
                .is_ok()
        })
    }

    /// Whether all tiles of `level` that `part` needs are on the graphics card.
    fn has_all(&self, level: &Level, part: (Side, Side), tiles: &WindowTiles) -> bool {
        let mut all = true;
        self.tiles_in(level, part, |_tile, image, _part| all &= tiles.has(image));
        all
    }

    fn paint_part(
        &self,
        level: &Level,
        part: (Side, Side),
        tiles: &mut WindowTiles,
        window: &mut gpui::Window,
    ) {
        self.tiles_in(level, part, |tile, image, part| {
            if self.paint(level, tile, image, part, window) {
                tiles.drawing.insert(image.id);
            }
        });
    }

    fn tiles_in(
        &self,
        level: &Level,
        part: (Side, Side),
        mut each: impl FnMut((Span, Span), &Arc<gpui::RenderImage>, (Side, Side)),
    ) {
        let (across, down) = self.axes(level);
        level.each_tile(|row, column, image| {
            let part = (
                part.0.and(across.shown(column)),
                part.1.and(down.shown(row)),
            );
            if !part.0.is_empty() && !part.1.is_empty() {
                each((row, column), image, part);
            }
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tiles_show_all_of_a_side_once_and_have_some_around_it() {
        for length in [1, 1_024, 1_025, 2_000, 6_144, 16_384] {
            let spans = spans(length);
            assert_eq!((spans[0].from, spans[0].has_from), (0, 0));
            let last = spans[spans.len() - 1];
            assert_eq!((last.to, last.has_to), (length, length));
            for span in &spans {
                assert!(span.has_to - span.has_from <= TILE, "{length}: {span:?}");
            }
            for pair in spans.windows(2) {
                assert_eq!(pair[0].to, pair[1].from);
                assert_eq!(pair[0].has_to, pair[0].to + AROUND);
                assert_eq!(pair[1].has_from, pair[1].from - AROUND);
            }
        }
    }

    #[test]
    fn tiles_meet_where_the_picture_is_on_a_whole_pixel_of_the_screen() {
        let length = 3_000;
        let seams = |wide: u32| {
            let place = Side {
                from: -300.0,
                to: -300.0 + f64::from(wide),
            };
            let axis = Axis { place, length };
            assert_eq!((axis.seam(0), axis.seam(length)), (0, length));
            let inner = spans(length).into_iter().skip(1);
            let off = inner.map(move |span| {
                let seam = axis.seam(span.from);
                assert!(seam.abs_diff(span.from) < AROUND);
                (axis.at(seam) - place.from - f64::from(seam) * axis.scale()).abs()
            });
            off.fold(0.0, f64::max)
        };
        for wide in [1_800, 2_250, 3_000, 3_750, 4_500, 6_000, 9_900, 24_000] {
            assert!(seams(wide) < 1e-6, "{wide}");
        }
        for wide in [1_537, 2_310, 3_333, 4_601, 7_777] {
            assert!(seams(wide) < 0.1, "{wide}: {}", seams(wide));
        }
    }

    #[test]
    fn the_tiles_together_are_the_picture() {
        let (width, height) = (1_100_u32, 2_050_u32);
        let pixels: Vec<u8> = (0..width * height * 4)
            .map(|at| (at * 7 / 5) as u8)
            .collect();
        let level = Level::new(width, height, pixels.clone());
        assert_eq!(level.tiles.len(), 2 * 3);
        assert!(level.single().is_none());
        assert_eq!(level.joined().as_bytes(0), Some(pixels.as_slice()));
    }

    #[test]
    fn uploads_take_their_share_of_the_time_and_no_more() {
        let start = Instant::now();
        let mut budget = Budget {
            left: BUDGET.as_secs_f64(),
            at: start,
            cost: 0.002,
        };
        assert_eq!(budget.tiles(start), 2);
        // Both took longer than thought, so the next frame has less, and the one after that less.
        budget.took(Duration::from_millis(3));
        budget.took(Duration::from_millis(3));
        assert_eq!(budget.tiles(start + FRAME), 0);
        assert_eq!(budget.tiles(start + FRAME * 2), 0);
        assert_eq!(budget.tiles(start + FRAME * 3), 1);
        // Time that nobody used isn't saved up.
        assert_eq!(budget.tiles(start + FRAME * 900), 1);
        assert!(budget.left <= BUDGET.as_secs_f64());
    }
}
