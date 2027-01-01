//! Pictures the app holds as values (`Hob.Picture`).
//!
//! The pixels exist once, in the order GPUI uploads. Processes hold them through a handle, and so
//! does each tree that shows the picture: it lives until the last of them lets go. A window lets go
//! of its texture with the next thing GPUI does after that.
//!
//! Beside the whole picture there are smaller ones, each half as large as the one before. A window
//! draws the smallest that has a pixel for each of the screen's: GPUI reads four pixels for one of
//! the screen, so in a much larger picture it would miss most of them. What is still large is drawn
//! in tiles (`crate::picture_tiles`).

use crate::element::points;
use crate::picture_tiles::{self, Level};
use crate::stream::{to_bgra, FrameFormat, FrameLayout};
use crate::{atoms, gpui, image_error};
use hob_core::image_decode;
use rustler::{Binary, Encoder, Env, NifResult, ResourceArc, Term};
use std::sync::{
    atomic::{AtomicU64, Ordering},
    mpsc::{channel, Sender},
    Arc, LazyLock,
};

/// The longest side a picture may have without a smaller one beside it.
const SMALLEST: u32 = 128;

/// What takes too long to give back on the thread that draws.
const LARGE: u64 = 16 * 1_024 * 1_024;

/// The queue of the one thread that gives large pictures back, however many go at once.
static FREED: LazyLock<Sender<Vec<gpui::RenderImage>>> = LazyLock::new(|| {
    let (sender, freed) = channel();
    std::thread::spawn(move || freed.into_iter().for_each(drop));
    sender
});

static COUNT: AtomicU64 = AtomicU64::new(0);
static BYTES: AtomicU64 = AtomicU64::new(0);

#[derive(Debug)]
pub(crate) struct Picture {
    /// The whole picture, then the smaller ones. Never empty.
    sizes: Vec<Level>,
}

impl Picture {
    pub(crate) fn new(width: u32, height: u32, bgra: Vec<u8>) -> Arc<Self> {
        let mut smaller = Vec::new();
        let mut size = (width, height);
        let mut from = bgra.as_slice();
        while let Some(next) = next_smaller(size) {
            smaller.push((next, halved(size, from)));
            size = next;
            from = &smaller[smaller.len() - 1].1;
        }
        let sizes = std::iter::once(((width, height), bgra))
            .chain(smaller)
            .map(|((width, height), pixels)| Level::new(width, height, pixels))
            .collect();
        let picture = Self { sizes };
        COUNT.fetch_add(1, Ordering::Relaxed);
        BYTES.fetch_add(picture.bytes(), Ordering::Relaxed);
        Arc::new(picture)
    }

    fn size(&self) -> gpui::Size<gpui::DevicePixels> {
        let whole = &self.sizes[0];
        gpui::size(whole.width.into(), whole.height.into())
    }

    /// What to draw where the picture is made to fit in `width` by `height` pixels of the screen:
    /// one image, so the largest that needs no tiles if that is too much for one.
    pub(crate) fn fitting(&self, (width, height): (f32, f32)) -> &Arc<gpui::RenderImage> {
        let size = self.size();
        let (whole_width, whole_height) = (size.width.0 as f32, size.height.0 as f32);
        let ratio = (width / whole_width).min(height / whole_height);
        self.sizes[self.drawn_at(whole_width * ratio, whole_height * ratio)..]
            .iter()
            .find_map(Level::single)
            .expect("the smallest size is one image")
    }

    /// Which of the sizes to draw where the picture takes `width` by `height` pixels of the screen.
    fn drawn_at(&self, width: f32, height: f32) -> usize {
        // Places on the screen are rounded to its pixels.
        let enough =
            |size: &Level| size.width as f32 + 0.5 >= width && size.height as f32 + 0.5 >= height;
        self.sizes.iter().rposition(enough).unwrap_or(0)
    }

    fn bytes(&self) -> u64 {
        self.sizes.iter().map(Level::bytes).sum()
    }
}

impl Drop for Picture {
    fn drop(&mut self) {
        COUNT.fetch_sub(1, Ordering::Relaxed);
        let bytes = self.bytes();
        BYTES.fetch_sub(bytes, Ordering::Relaxed);
        // The last to let go is often the thread that draws. To give back the 250 MB of a large
        // picture would hold it up for 30 ms. Its images end here all the same, as their textures
        // go by that.
        if bytes >= LARGE {
            let images: Vec<_> = self.sizes.drain(..).flat_map(Level::into_images).collect();
            // A queue that is gone gives them back, and they go here.
            let _ = FREED.send(images);
        }
    }
}

/// The size of the picture to keep beside one of `size`.
fn next_smaller((width, height): (u32, u32)) -> Option<(u32, u32)> {
    (width.max(height) > SMALLEST).then(|| (width.div_ceil(2), height.div_ceil(2)))
}

/// What a picture takes, with the smaller ones beside it. Tiles take a few percent more.
fn bytes_with_smaller(width: u32, height: u32) -> u64 {
    std::iter::successors(Some((width, height)), |size| next_smaller(*size))
        .map(|(width, height)| image_decode::pixel_bytes(width, height))
        .sum()
}

/// The picture half as wide and high, rounded up: each pixel the mean of the four it stands for,
/// in which a clear pixel's colour counts for nothing.
fn halved((width, height): (u32, u32), pixels: &[u8]) -> Vec<u8> {
    let (width, height) = (width as usize, height as usize);
    let (half_width, half_height) = (width.div_ceil(2), height.div_ceil(2));
    let mut out = vec![0; half_width * half_height * 4];
    let pixels = pixels.as_chunks::<4>().0;

    for (y, out) in out.chunks_exact_mut(half_width * 4).enumerate() {
        let upper = &pixels[y * 2 * width..][..width];
        let lower = &pixels[(y * 2 + 1).min(height - 1) * width..][..width];
        for (x, out) in out.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let (left, right) = (x * 2, (x * 2 + 1).min(width - 1));
            *out = mean([upper[left], upper[right], lower[left], lower[right]]);
        }
    }
    out
}

#[inline]
fn mean(four: [[u8; 4]; 4]) -> [u8; 4] {
    let sum = |channel: usize| -> u32 { four.iter().map(|pixel| u32::from(pixel[channel])).sum() };
    let alpha = sum(3);
    if alpha == 4 * 255 {
        return [sum(0), sum(1), sum(2), alpha].map(|sum| ((sum + 2) / 4) as u8);
    }
    let color = |channel: usize| {
        let sum: u32 = four
            .iter()
            .map(|pixel| u32::from(pixel[channel]) * u32::from(pixel[3]))
            .sum();
        (sum + alpha / 2).checked_div(alpha).unwrap_or(0) as u8
    };
    [color(0), color(1), color(2), ((alpha + 2) / 4) as u8]
}

/// An element that shows `picture`, laid out as GPUI's `img` is: in an element with both sides in
/// points the largest that fits, in one with another size as large as that, and else as large as
/// the picture is, times the UI scale.
pub(crate) fn element(
    picture: Arc<Picture>,
    (width, height): (Option<gpui::DefiniteLength>, Option<gpui::DefiniteLength>),
    radius: Option<f32>,
    ui_scale: f32,
) -> gpui::AnyElement {
    use gpui::{px, IntoElement, Styled};

    let size = picture.size();
    let (whole_width, whole_height) = (size.width.0 as f32, size.height.0 as f32);
    let canvas = gpui::canvas(
        |_bounds, _window, _cx| {},
        move |bounds, _prepaint, window, _cx| {
            let place = gpui::ObjectFit::Contain.get_bounds(bounds, size);
            let scale = window.scale_factor();
            let (larger, sizes) = picture.sizes.split_at(picture.drawn_at(
                f32::from(place.size.width) * scale,
                f32::from(place.size.height) * scale,
            ));
            let radius = px(radius.unwrap_or_default());
            match sizes[0].single() {
                Some(image) => {
                    let corners = gpui::Corners::all(radius);
                    let _ = window.paint_image(bounds, place, corners, image.clone(), 0, false);
                }
                None => picture_tiles::paint(larger, sizes, place, radius, window),
            }
        },
    );
    let sized = |scale: f32| (px(whole_width * scale), px(whole_height * scale));
    let mut canvas = match (points(width), points(height)) {
        (Some(width), Some(height)) => {
            let (width, height) = sized((width / whole_width).min(height / whole_height));
            canvas.w(width).h(height)
        }
        _ if width.is_some() || height.is_some() => canvas.size_full(),
        _ => {
            let (width, height) = sized(ui_scale);
            canvas.w(width).h(height)
        }
    };
    canvas.style().aspect_ratio = Some(whole_width / whole_height);
    canvas.into_any_element()
}

pub(crate) struct PictureResource(Arc<Picture>);

#[rustler::resource_impl]
impl rustler::Resource for PictureResource {}

impl PictureResource {
    pub(crate) fn picture(&self) -> Arc<Picture> {
        self.0.clone()
    }
}

pub(crate) fn picture_new_impl<'a>(
    env: Env<'a>,
    data: Binary<'a>,
    format: String,
    width: u32,
    height: u32,
    stride: u32,
) -> NifResult<Term<'a>> {
    let layout = FrameLayout {
        format: FrameFormat::parse(&format)
            .filter(|format| matches!(format, FrameFormat::Rgba | FrameFormat::Bgra))
            .ok_or(rustler::Error::BadArg)?,
        width,
        height,
        stride,
    };
    if let Err(size) = image_decode::check(width, height, bytes_with_smaller(width, height)) {
        return Ok(image_error(env, size.into()));
    }
    match to_bgra(&layout, data.as_slice()) {
        Ok((width, height, bgra)) => Ok(answer(env, width, height, bgra)),
        Err(reason) => Ok((atoms::error(), reason).encode(env)),
    }
}

pub(crate) fn picture_decode_impl<'a>(
    env: Env<'a>,
    bytes: Binary<'a>,
    max_width: u32,
    max_height: u32,
) -> NifResult<Term<'a>> {
    let bytes = bytes.as_slice();
    match image_decode::decode_thumbnail(bytes, max_width, max_height, bytes_with_smaller) {
        Ok((width, height, mut pixels)) => {
            for pixel in pixels.as_chunks_mut::<4>().0 {
                pixel.swap(0, 2);
            }
            Ok(answer(env, width, height, pixels))
        }
        Err(error) => Ok(image_error(env, error)),
    }
}

fn answer(env: Env, width: u32, height: u32, bgra: Vec<u8>) -> Term {
    let handle = ResourceArc::new(PictureResource(Picture::new(width, height, bgra)));
    (atoms::ok(), (width, height, handle)).encode(env)
}

pub(crate) fn picture_memory_impl(env: Env) -> NifResult<Term> {
    let (count, bytes) = (COUNT.load(Ordering::Relaxed), BYTES.load(Ordering::Relaxed));
    Ok((atoms::ok(), (count, bytes)).encode(env))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn side(image: &gpui::RenderImage) -> i32 {
        image.size(0).width.0
    }

    #[test]
    fn the_smallest_with_a_pixel_for_each_of_the_screens_is_drawn() {
        let picture = Picture::new(1_001, 1_001, vec![0; 1_001 * 1_001 * 4]);
        let sizes: Vec<_> = picture.sizes.iter().map(|size| size.width).collect();
        assert_eq!(sizes, [1_001, 501, 251, 126]);

        for (drawn, expected) in [
            (3_000.0, 1_001),
            (502.0, 1_001),
            (501.0, 501),
            (252.0, 501),
            (20.0, 126),
        ] {
            assert_eq!(
                picture.sizes[picture.drawn_at(drawn, drawn)].width,
                expected,
                "at {drawn}"
            );
        }
        assert_eq!(picture.sizes[picture.drawn_at(20.0, 400.0)].width, 501);
        // The preview of a drag, whose box isn't square.
        assert_eq!(side(picture.fitting((200.0, 300.0))), 251);
        // In tiles at its full size, which a drag can't show.
        let large = Picture::new(1_100, 10, vec![0; 1_100 * 10 * 4]);
        assert_eq!(side(large.fitting((1_100.0, 10.0))), 550);
    }

    #[test]
    fn a_halved_pixel_is_the_mean_of_four_and_the_last_ones_count_twice() {
        let gray = |value: u8| [value, value, value, 255];
        let pixels = [gray(0), gray(100), gray(9), gray(200), gray(100), gray(9)].concat();
        assert_eq!(halved((3, 2), &pixels), [gray(100), gray(9)].concat());
        assert_eq!(halved((1, 1), &gray(7)), gray(7));
    }

    #[test]
    fn a_clear_pixel_gives_no_colour_to_its_neighbours() {
        let pixels = [[200, 0, 0, 255], [0, 255, 0, 0]].concat();
        assert_eq!(halved((2, 1), &pixels), [200, 0, 0, 128]);
        assert_eq!(halved((2, 1), &[0; 8]), [0; 4]);
    }

    #[test]
    fn a_picture_counts_until_the_last_holder_lets_go() {
        let before = BYTES.load(Ordering::Relaxed);
        let held = Picture::new(1_000, 1_000, vec![0; 4_000_000]);
        let shown = held.clone();
        assert_eq!(held.bytes(), bytes_with_smaller(1_000, 1_000));
        drop(held);
        assert!(BYTES.load(Ordering::Relaxed) >= before + 5_000_000);
        assert_eq!(shown.sizes[0].width, 1_000);
        drop(shown);
        assert!(BYTES.load(Ordering::Relaxed) < before + 5_000_000);
    }
}
