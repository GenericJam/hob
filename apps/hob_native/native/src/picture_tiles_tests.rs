//! What a window draws of a large picture, frame by frame: GPUI's scene, without a graphics card.

use crate::gpui::{
    self, div, px, size, InteractiveElement, IntoElement, ParentElement, Render, Styled,
    TestAppContext, VisualTestContext,
};
use crate::picture::{element, Picture};
use crate::picture_tiles::{draw_sharp, is_sharp, TilesOf};
use std::collections::HashSet;
use std::sync::Arc;

/// Shows a picture at `scale`, moved by `left` and `top`, in a window of 800 by 600 pixels.
struct Desk {
    picture: Arc<Picture>,
    scale: f32,
    left: f32,
    top: f32,
    tiles: Option<TilesOf>,
}

const SIDE: u32 = 6_000;

impl Render for Desk {
    fn render(
        &mut self,
        window: &mut gpui::Window,
        _cx: &mut gpui::Context<Self>,
    ) -> impl IntoElement {
        self.tiles
            .get_or_insert_with(|| TilesOf::new(window))
            .draw_started();
        // All here is in pixels of the screen, two for a point.
        assert_eq!(window.scale_factor(), 2.0);
        let side = Some(px(SIDE as f32 * self.scale / 2.0).into());
        let page = div()
            .id("page")
            .absolute()
            .left(px(self.left / 2.0))
            .top(px(self.top / 2.0))
            .child(element(
                self.picture.clone(),
                (side, side),
                Default::default(),
                1.0,
            ));
        div().relative().size_full().overflow_hidden().child(page)
    }
}

/// What one frame drew.
#[derive(Debug)]
struct Drawn {
    /// How large a pixel of the picture is on the screen, for each image drawn.
    scales: Vec<f32>,
    /// What of each image is seen: left, top, right, bottom.
    parts: Vec<[f32; 4]>,
    images: HashSet<String>,
}

fn drawn(cx: &mut VisualTestContext) -> Drawn {
    cx.update(|window, _cx| {
        let sprites = &window.rendered_scene().polychrome_sprites;
        let part = |sprite: &gpui::PolychromeSprite| {
            let seen = sprite.bounds.intersect(&sprite.content_mask.bounds);
            [seen.left(), seen.top(), seen.right(), seen.bottom()].map(|at| at.as_f32())
        };
        Drawn {
            scales: sprites
                .iter()
                .map(|sprite| {
                    sprite.bounds.size.width.as_f32() / sprite.tile.bounds.size.width.0 as f32
                })
                .collect(),
            parts: sprites.iter().map(part).collect(),
            images: sprites
                .iter()
                .map(|sprite| format!("{:?} {:?}", sprite.tile.texture_id, sprite.tile.tile_id))
                .collect(),
        }
    })
}

impl Drawn {
    /// Every pixel of the window is drawn, and once.
    fn assert_whole(&self) {
        let area = |[left, top, right, bottom]: &[f32; 4]| (right - left) * (bottom - top);
        let sum: f32 = self.parts.iter().map(area).sum();
        assert_eq!(
            sum,
            800.0 * 600.0,
            "a hole or a pixel drawn twice: {self:?}"
        );
        for (index, one) in self.parts.iter().enumerate() {
            for other in &self.parts[index + 1..] {
                let apart = one[2] <= other[0]
                    || other[2] <= one[0]
                    || one[3] <= other[1]
                    || other[3] <= one[1];
                assert!(apart, "{one:?} and {other:?} are drawn over each other");
            }
        }
    }

    fn all_at(&self, scale: f32) -> bool {
        self.scales.iter().all(|drawn| (drawn - scale).abs() < 0.01)
    }
}

fn open(cx: &mut TestAppContext) -> (gpui::Entity<Desk>, &mut VisualTestContext) {
    let pixels = vec![255; (SIDE * SIDE * 4) as usize];
    let picture = Picture::new(SIDE, SIDE, pixels);
    let (desk, cx) = cx.add_window_view(|_window, _cx| Desk {
        picture,
        scale: 1.0,
        left: -600.0,
        top: -600.0,
        tiles: None,
    });
    cx.simulate_resize(size(px(400.0), px(300.0)));
    cx.run_until_parked();
    (desk, cx)
}

/// Draws the next frame, if something asked for one.
fn next_frame(cx: &mut VisualTestContext) -> bool {
    let asked = cx.update(|window, cx| window.simulate_next_frame(cx)) > 0;
    cx.run_until_parked();
    asked
}

fn sharp(cx: &mut VisualTestContext) -> bool {
    cx.update(|window, _cx| is_sharp(window))
}

/// Draws until nothing asks for a frame. Each frame has no hole.
fn settle(cx: &mut VisualTestContext) -> usize {
    (0..2_000)
        .take_while(|_frame| {
            drawn(cx).assert_whole();
            // The time for uploads comes back as it passes.
            std::thread::sleep(std::time::Duration::from_millis(2));
            next_frame(cx)
        })
        .count()
}

fn change(desk: &gpui::Entity<Desk>, cx: &mut VisualTestContext, change: impl FnOnce(&mut Desk)) {
    desk.update(cx, |desk, cx| {
        change(desk);
        cx.notify();
    });
    cx.run_until_parked();
}

#[gpui::test]
fn a_large_picture_is_there_at_once_and_then_sharp_and_then_idle(cx: &mut TestAppContext) {
    let (desk, cx) = open(cx);
    // Another picture, in a window that draws already.
    let pixels = vec![9; (SIDE * SIDE * 4) as usize];
    change(&desk, cx, |desk| {
        desk.picture = Picture::new(SIDE, SIDE, pixels)
    });

    let first = drawn(cx);
    first.assert_whole();
    assert_eq!(first.images.len(), 1, "only the small size at first");
    assert!(first.scales.iter().all(|scale| *scale > 6.0));
    assert!(!sharp(cx));

    assert!(settle(cx) >= 1);
    assert!(sharp(cx));
    assert!(drawn(cx).all_at(1.0));
    assert!(!next_frame(cx), "a sharp picture asks for no frame");
}

#[gpui::test]
fn what_is_seen_before_stands_in_as_the_user_zooms(cx: &mut TestAppContext) {
    let (desk, cx) = open(cx);
    settle(cx);

    // At 0.4 the half size is drawn, a pixel of it on 0.8 of the screen's.
    change(&desk, cx, |desk| {
        (desk.scale, desk.left, desk.top) = (0.4, -400.0, -400.0)
    });
    settle(cx);
    assert!(drawn(cx).all_at(0.8));

    // The whole size isn't there yet. The half size is, and is sharper than the small one.
    change(&desk, cx, |desk| {
        (desk.scale, desk.left, desk.top) = (0.55, -500.0, -500.0)
    });
    let zoomed = drawn(cx);
    zoomed.assert_whole();
    assert!(!sharp(cx));
    assert!(
        zoomed.scales.iter().any(|scale| (scale - 1.1).abs() < 0.01),
        "{zoomed:?}"
    );
    settle(cx);
    assert!(drawn(cx).all_at(0.55));
}

#[gpui::test]
fn tiles_passed_over_quickly_are_not_uploaded(cx: &mut TestAppContext) {
    let (desk, cx) = open(cx);
    settle(cx);
    let mut images = drawn(cx).images;

    // Somewhere else each frame, so a tile asked for in one isn't seen in the next.
    for (left, top) in [
        (0.0, 0.0),
        (-2_700.0, 0.0),
        (-5_100.0, 0.0),
        (0.0, -2_700.0),
    ] {
        change(&desk, cx, |desk| (desk.left, desk.top) = (left, top));
        let passed = drawn(cx);
        passed.assert_whole();
        images.extend(passed.images);
    }
    // The four of the start and the small size.
    assert!(images.len() <= 5, "{} images were uploaded", images.len());
}

#[gpui::test]
fn a_capture_of_a_window_that_draws_no_frames_is_sharp(cx: &mut TestAppContext) {
    // The window shows the small size, and no frame comes after.
    let (_desk, cx) = open(cx);
    assert!(!sharp(cx));

    cx.update(|window, cx| {
        draw_sharp(window, cx);
        assert!(is_sharp(window));
    });
    let captured = drawn(cx);
    captured.assert_whole();
    assert!(captured.all_at(1.0));
    settle(cx);
    assert!(drawn(cx).all_at(1.0));
}

#[gpui::test]
fn corners_rounder_than_a_tile_are_drawn_in_one_piece(cx: &mut TestAppContext) {
    let (desk, cx) = open(cx);
    settle(cx);
    assert!(drawn(cx).images.len() > 1);
    drop(desk);

    let picture = Picture::new(1_200, 1_200, vec![255; 1_200 * 1_200 * 4]);
    struct Round(Arc<Picture>);
    impl Render for Round {
        fn render(
            &mut self,
            _window: &mut gpui::Window,
            _cx: &mut gpui::Context<Self>,
        ) -> impl IntoElement {
            element(
                self.0.clone(),
                (None, None),
                gpui::Corners::all(px(600.0)),
                1.0,
            )
        }
    }
    let (_round, cx) = cx.add_window_view(|_window, _cx| Round(picture));
    cx.run_until_parked();
    let whole = drawn(cx);
    assert_eq!(whole.images.len(), 1);
    assert!(whole.all_at(2.0));
}
