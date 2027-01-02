//! Encoded images to pixels, and the one limit on how many of them hob makes.

use image::{
    metadata::Orientation, DynamicImage, ImageDecoder, ImageError, ImageReader, Limits, Rgba,
    RgbaImage,
};
use std::io::Cursor;

const MAX_ENCODED_BYTES: usize = 100 * 1_024 * 1_024;
/// As large as a texture can be.
const MAX_SIDE: u32 = 16_384;
/// What the pixels of one image may take, whatever it was made of, unless an app says otherwise.
pub const MAX_DECODED_BYTES: u64 = 256 * 1_024 * 1_024;

/// An image hob makes no pixels of. `width` and `height` are 0 if its file alone is too large.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TooLarge {
    pub width: u32,
    pub height: u32,
    pub bytes: u64,
    pub limit: u64,
}

#[derive(Debug)]
pub enum DecodeError {
    Invalid,
    TooLarge(TooLarge),
}

impl From<ImageError> for DecodeError {
    fn from(_error: ImageError) -> Self {
        Self::Invalid
    }
}

impl From<TooLarge> for DecodeError {
    fn from(too_large: TooLarge) -> Self {
        Self::TooLarge(too_large)
    }
}

/// The bytes of an image as it is drawn, 4 a pixel.
pub fn pixel_bytes(width: u32, height: u32) -> u64 {
    u64::from(width) * u64::from(height) * 4
}

/// Whether an image that takes `bytes` of the `limit` may be made. To be asked before memory is taken.
pub fn check(width: u32, height: u32, bytes: u64, limit: u64) -> Result<(), TooLarge> {
    if width.max(height) > MAX_SIDE || bytes > limit {
        return Err(TooLarge {
            width,
            height,
            bytes,
            limit,
        });
    }
    Ok(())
}

/// A decoder that has read the image's size and not its pixels, which fit the limit. The file may be as
/// large as its pixels may, if that is more than `MAX_ENCODED_BYTES`: a scan often isn't compressed.
fn decoder(bytes: &[u8], limit: u64) -> Result<impl ImageDecoder + '_, DecodeError> {
    let max_encoded = if limit > MAX_DECODED_BYTES {
        limit
    } else {
        MAX_ENCODED_BYTES as u64
    };
    if bytes.len() as u64 > max_encoded {
        return Err(DecodeError::TooLarge(TooLarge {
            width: 0,
            height: 0,
            bytes: bytes.len() as u64,
            limit: max_encoded,
        }));
    }
    let mut reader = ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .map_err(|_error| DecodeError::Invalid)?;
    let mut limits = Limits::default();
    limits.max_alloc = Some(limit);
    reader.limits(limits);
    let decoder = reader.into_decoder()?;
    let (width, height) = decoder.dimensions();
    check(width, height, decoder.total_bytes(), limit)?;
    Ok(decoder)
}

/// Decodes an image to RGBA8 pixels.
pub fn decode(bytes: &[u8]) -> Result<(u32, u32, Vec<u8>), DecodeError> {
    let limit = MAX_DECODED_BYTES;
    let decoder = decoder(bytes, limit)?;
    let (width, height) = decoder.dimensions();
    check(width, height, pixel_bytes(width, height), limit)?;
    let image = DynamicImage::from_decoder(decoder)?.into_rgba8();
    Ok((width, height, image.into_raw()))
}

/// Decodes an image, applies its EXIF orientation, and shrinks it to fit within
/// `max_width` x `max_height` (never enlarging). Returns RGBA8 pixels. `bytes_of` says what an
/// image of a size takes in the end, which the limit is for too.
pub fn decode_thumbnail(
    bytes: &[u8],
    max_width: u32,
    max_height: u32,
    limit: u64,
    bytes_of: impl FnOnce(u32, u32) -> u64,
) -> Result<(u32, u32, Vec<u8>), DecodeError> {
    let mut decoder = decoder(bytes, limit)?;
    let orientation = decoder.orientation()?;
    let (max_width, max_height) = (max_width.max(1), max_height.max(1));
    let (width, height) = fitted(
        upright(decoder.dimensions(), orientation),
        (max_width, max_height),
    );
    check(width, height, bytes_of(width, height), limit)?;
    if decoder.color_type().has_alpha() {
        let (width, height) = decoder.dimensions();
        check(width, height, pixel_bytes(width, height), limit)?;
    }

    let mut image = DynamicImage::from_decoder(decoder)?;
    image.apply_orientation(orientation);
    let image = if image.width() <= max_width && image.height() <= max_height {
        image.into_rgba8()
    } else if image.color().has_alpha() {
        shrunk(&image.into_rgba8(), width, height)
    } else {
        image.thumbnail(max_width, max_height).into_rgba8()
    };
    Ok((image.width(), image.height(), image.into_raw()))
}

/// The image at a smaller size, each pixel the mean of those it stands for, in which a clear
/// pixel's colour counts for nothing: `thumbnail` lets it in, which is a dark edge.
fn shrunk(image: &RgbaImage, width: u32, height: u32) -> RgbaImage {
    let span = |at: u32, of: u32, from: u32| {
        let edge = |at: u32| u64::from(at) * u64::from(from);
        let end = edge(at + 1).div_ceil(u64::from(of)) as u32;
        (edge(at) / u64::from(of)) as u32..end
    };
    RgbaImage::from_fn(width, height, |x, y| {
        let (mut color, mut alpha, mut count) = ([0u64; 3], 0u64, 0u64);
        for from_y in span(y, height, image.height()) {
            for from_x in span(x, width, image.width()) {
                let [red, green, blue, opacity] = image.get_pixel(from_x, from_y).0;
                let opacity = u64::from(opacity);
                for (sum, value) in color.iter_mut().zip([red, green, blue]) {
                    *sum += u64::from(value) * opacity;
                }
                alpha += opacity;
                count += 1;
            }
        }
        let mean = |sum: u64, count: u64| (sum + count / 2).checked_div(count).unwrap_or(0) as u8;
        let [red, green, blue] = color.map(|sum| mean(sum, alpha));
        Rgba([red, green, blue, mean(alpha, count)])
    })
}

fn upright((width, height): (u32, u32), orientation: Orientation) -> (u32, u32) {
    match orientation {
        Orientation::Rotate90
        | Orientation::Rotate270
        | Orientation::Rotate90FlipH
        | Orientation::Rotate270FlipH => (height, width),
        _ => (width, height),
    }
}

/// The size of an image shrunk to fit in a box.
fn fitted((width, height): (u32, u32), (max_width, max_height): (u32, u32)) -> (u32, u32) {
    let ratio = (f64::from(max_width) / f64::from(width))
        .min(f64::from(max_height) / f64::from(height))
        .min(1.0);
    let side = |side: u32| ((f64::from(side) * ratio).round() as u32).max(1);
    (side(width), side(height))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_invalid_image_bytes() {
        assert!(decode(b"not an image").is_err());
    }

    #[test]
    fn rejects_images_beyond_the_dimension_limit() {
        use image::ImageFormat;
        let image = RgbaImage::new(MAX_SIDE + 1, 1);
        let mut encoded = Cursor::new(Vec::new());
        DynamicImage::ImageRgba8(image)
            .write_to(&mut encoded, ImageFormat::Bmp)
            .expect("test image should encode");

        assert!(decode(encoded.get_ref()).is_err());
    }

    #[test]
    fn thumbnails_fit_within_the_requested_box() {
        use image::ImageFormat;
        let image = RgbaImage::new(400, 200);
        let mut encoded = Cursor::new(Vec::new());
        DynamicImage::ImageRgba8(image)
            .write_to(&mut encoded, ImageFormat::Png)
            .expect("test image should encode");

        let (width, height, data) =
            decode_thumbnail(encoded.get_ref(), 100, 100, MAX_DECODED_BYTES, pixel_bytes).unwrap();
        assert_eq!((width, height), (100, 50));
        assert_eq!(data.len(), 100 * 50 * 4);
    }

    /// A BMP of gray pixels, 1 byte each, whose pixels aren't there.
    fn header_only(width: u32, height: u32) -> Vec<u8> {
        let mut file = b"BM".to_vec();
        for field in [0, 0, 54 + 1_024, 40, width, height] {
            file.extend(u32::to_le_bytes(field));
        }
        file.extend([1, 0, 8, 0]);
        file.resize(54 + 1_024, 0);
        file
    }

    #[test]
    fn an_image_over_the_limit_is_refused_by_its_header_with_its_size() {
        let too_large = |result| match result {
            Err(DecodeError::TooLarge(too_large)) => too_large,
            other => panic!("{other:?}"),
        };
        // 3 bytes a pixel as it is decoded, and 4 as it is drawn.
        let file = header_only(9_000, 9_000);
        let expected = TooLarge {
            width: 9_000,
            height: 9_000,
            bytes: 324_000_000,
            limit: MAX_DECODED_BYTES,
        };
        assert_eq!(too_large(decode(&file)), expected);
        let whole = decode_thumbnail(&file, MAX_SIDE, MAX_SIDE, MAX_DECODED_BYTES, pixel_bytes);
        assert_eq!(too_large(whole), expected);

        // Shrunk it would do. It fails only for the pixels that are missing.
        let shrunk = decode_thumbnail(&file, 100, 100, MAX_DECODED_BYTES, pixel_bytes);
        assert!(matches!(shrunk, Err(DecodeError::Invalid)));
        // What the caller makes of it counts.
        let shrunk = decode_thumbnail(&file, 100, 100, MAX_DECODED_BYTES, |_width, _height| {
            u64::MAX
        });
        assert_eq!(too_large(shrunk).width, 100);
    }

    #[test]
    fn a_higher_limit_lets_a_larger_image_and_its_file_through() {
        let refused = |result| match result {
            Err(DecodeError::TooLarge(too_large)) => Some(too_large.limit),
            // Its pixels aren't there.
            Err(DecodeError::Invalid) => None,
            Ok(_) => panic!("no pixels"),
        };
        let whole = |file: &[u8], limit| {
            refused(decode_thumbnail(
                file,
                MAX_SIDE,
                MAX_SIDE,
                limit,
                pixel_bytes,
            ))
        };
        let file = header_only(9_000, 9_000);
        assert_eq!(whole(&file, 324_000_000), None);
        assert_eq!(whole(&file, 323_999_999), Some(323_999_999));
        // A file of 100 MiB and a byte, at most as large as what comes out.
        let mut long = header_only(10, 10);
        long.resize(MAX_ENCODED_BYTES + 1, 0);
        assert_eq!(
            whole(&long, MAX_DECODED_BYTES),
            Some(MAX_ENCODED_BYTES as u64)
        );
        assert!(decode_thumbnail(&long, 10, 10, MAX_DECODED_BYTES + 1, pixel_bytes).is_ok());
    }
}
