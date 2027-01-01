use crate::picture::{Picture, PictureResource};
use crate::{atoms, decode_element_attrs, gpui, NativeEvent, SharedRuntime};
use rustler::{Atom, Binary, NifResult, ResourceArc, Term};
use std::sync::Arc;

include!("generated/resources.rs");

/// What an element that shows a picture was given.
#[derive(Clone, Debug)]
pub(crate) enum ImageData {
    /// Nothing yet.
    Nothing,
    /// A `Hob.Picture`.
    Picture(Arc<Picture>),
    /// The pixels of a `Hob.Raster`.
    Raster(Arc<gpui::RenderImage>),
    /// Whatever has this name as it is drawn: a stream, or a resource of `Hob.Runtime`.
    Named(Arc<str>),
    /// A `Hob.Picture` whose pixels aren't in this VM, as it says itself.
    Elsewhere(Arc<str>),
}

impl ImageData {
    /// The image to draw in window `window_id` now, if there is one.
    pub(crate) fn image(
        &self,
        runtime: &SharedRuntime,
        window_id: u64,
        window: &gpui::Window,
        cx: &mut gpui::App,
    ) -> Shown {
        let missing = match self {
            Self::Nothing => return Shown::Nothing,
            Self::Picture(picture) => return Shown::Picture(picture.clone()),
            Self::Raster(image) => return Shown::Image(image.clone()),
            Self::Elsewhere(name) => name,
            Self::Named(name) => {
                // A stream's latest frame; before its first, an installed resource of the same
                // name (a still), else nothing: also before the stream opens or after it closes,
                // so a view may show a stream's picture before the stream exists.
                let streamed =
                    crate::stream::frame_for_window(runtime, name, window_id, window, cx);
                let streaming = streamed.is_some();
                let image = streamed.flatten().or_else(|| installed(runtime, name));
                if image.is_some() || streaming {
                    runtime.found(name);
                    return image.map_or(Shown::Nothing, Shown::Image);
                }
                name
            }
        };
        if runtime.is_first_miss(missing) {
            let id = missing.to_string();
            let _ = crate::push_event(runtime, NativeEvent::MissingResource { window_id, id });
        }
        Shown::Missing
    }

    /// The still image, for a drag's preview that fits in `place`, in pixels of the screen: a
    /// stream's name shows none.
    pub(crate) fn still(
        &self,
        runtime: &SharedRuntime,
        place: (f32, f32),
    ) -> Option<Arc<gpui::RenderImage>> {
        match self {
            Self::Picture(picture) => Some(picture.fitting(place).clone()),
            Self::Raster(image) => Some(image.clone()),
            Self::Named(name) => installed(runtime, name),
            Self::Nothing | Self::Elsewhere(_) => None,
        }
    }
}

/// What is drawn of an `ImageData`.
pub(crate) enum Shown {
    Nothing,
    Picture(Arc<Picture>),
    Image(Arc<gpui::RenderImage>),
    Missing,
}

/// The resource `name` of `Hob.Runtime`.
fn installed(runtime: &SharedRuntime, name: &str) -> Option<Arc<gpui::RenderImage>> {
    runtime.resources.lock().ok()?.get(name).cloned()
}

/// The picture attribute `name` of an element. Pixels are made into an image here, once for the
/// tree, and not each time it is drawn.
pub(crate) fn decode_picture_attr(element: Term, name: Atom) -> NifResult<ImageData> {
    let Ok(value) = decode_element_attrs(element)?.map_get(name) else {
        return Ok(ImageData::Nothing);
    };
    if value == rustler::types::atom::nil().to_term(value.get_env()) {
        return Ok(ImageData::Nothing);
    }
    if let Ok(name) = value.decode::<String>() {
        return Ok(if name.is_empty() {
            ImageData::Nothing
        } else {
            ImageData::Named(name.into())
        });
    }
    let kind = value
        .map_get(atoms::__type__())
        .and_then(|kind| kind.atom_to_string());
    match kind.as_deref() {
        Ok("resource_ref") => decode_resource_ref(value).map(|name| ImageData::Named(name.into())),
        Ok("picture") => decode_picture(value),
        _raster => {
            let raster = decode_raster_resource(value)?;
            raster.validate()?;
            Ok(ImageData::Raster(raster.into_render_image()))
        }
    }
}

fn decode_picture(picture: Term) -> NifResult<ImageData> {
    match picture
        .map_get(atoms::handle())?
        .decode::<ResourceArc<PictureResource>>()
    {
        Ok(handle) => Ok(ImageData::Picture(handle.picture())),
        // Sent from another node, or read back from a file.
        Err(_no_handle) => Ok(ImageData::Elsewhere(
            picture.map_get(atoms::name())?.decode::<String>()?.into(),
        )),
    }
}

fn decode_resource_ref(term: Term) -> NifResult<String> {
    let resource = decode_resource_ref_data(term)?;

    hob_core::resource::validate_raster_ref(&resource.resource_type, &resource.id)
        .map_err(resource_ref_error)?;

    Ok(resource.id)
}

fn resource_ref_error(error: hob_core::resource::ResourceRefError) -> rustler::Error {
    use hob_core::resource::ResourceRefError;

    let reason = match error {
        ResourceRefError::UnsupportedType => "unsupported_resource_type",
        ResourceRefError::InvalidId => "invalid_resource_id",
    };
    rustler::Error::Term(Box::new(reason))
}

impl RasterData {
    fn core_raster(self) -> hob_core::raster::Raster {
        hob_core::raster::Raster {
            width: self.width,
            height: self.height,
            format: self.format,
            stride: self.stride,
            data: self.data,
        }
    }

    pub(crate) fn validate(&self) -> NifResult<()> {
        hob_core::raster::Raster {
            width: self.width,
            height: self.height,
            format: self.format.clone(),
            stride: self.stride,
            data: self.data.clone(),
        }
        .validate()
        .map_err(raster_error)
    }

    /// Converts the raster into a GPU-uploadable image. Installed resources do this once,
    /// so every frame that references them reuses one image (and one atlas texture).
    pub(crate) fn into_render_image(self) -> Arc<gpui::RenderImage> {
        use image::{Frame, RgbaImage};

        let width = self.width;
        let height = self.height;
        let mut data = self.core_raster().into_rgba().unwrap_or_default();
        // GPUI uploads frames as BGRA (its own image loader swaps too); rasters are RGBA.
        for pixel in data.as_chunks_mut::<4>().0 {
            pixel.swap(0, 2);
        }
        let image =
            RgbaImage::from_raw(width, height, data).unwrap_or_else(|| RgbaImage::new(1, 1));
        Arc::new(gpui::RenderImage::new(vec![Frame::new(image)]))
    }
}

fn raster_error(error: hob_core::raster::RasterError) -> rustler::Error {
    use hob_core::raster::RasterError;

    let reason = match error {
        RasterError::InvalidDimensions => "invalid_raster_dimensions",
        RasterError::UnsupportedFormat => "unsupported_raster_format",
        RasterError::SizeOverflow => "raster_size_overflow",
        RasterError::InvalidStride => "invalid_raster_stride",
        RasterError::InvalidData => "invalid_raster_data",
    };
    rustler::Error::Term(Box::new(reason))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_core_validation_errors_to_nif_errors() {
        let raster = RasterData {
            width: 0,
            height: 1,
            format: "rgba8".to_string(),
            stride: None,
            data: Vec::new(),
        };

        assert!(raster.validate().is_err());
    }
}
