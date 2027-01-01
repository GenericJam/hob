//! What of a window's content reaches out of it, where nothing scrolls. In development its process
//! asks for that (`:overflow` of its lifecycle) and tells the author, once for each window.
//!
//! Each container says where its children are, across and down. One that scrolls or cuts off one way
//! says nothing of that way, and one that stands by itself (`absolute`) nothing at all.

use std::{cell::RefCell, rc::Rc};

/// Around the children of a container, in window points.
#[derive(Clone, Copy, Debug)]
struct Extent {
    /// The container's place in the tree (`InspectElement::index`), and how deep it is.
    index: usize,
    depth: usize,
    /// Which ways count: across, down.
    ways: [bool; 2],
    from: [f32; 2],
    to: [f32; 2],
}

/// How far the content reaches out in one direction, in window points, and the container to scroll.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Excess {
    /// In all, and how much of it at the left or the top, where scrolling doesn't reach.
    pub(crate) points: f32,
    pub(crate) before: f32,
    pub(crate) index: usize,
}

/// Less is rounding.
const LEAST: f32 = 1.0;

/// Where a container notes its children. Each one inside is one deeper.
#[derive(Clone)]
pub(crate) struct Extents {
    found: Rc<RefCell<Vec<Extent>>>,
    depth: usize,
    ways: [bool; 2],
}

impl Default for Extents {
    fn default() -> Self {
        Self {
            found: Rc::default(),
            depth: 0,
            ways: [true; 2],
        }
    }
}

impl Extents {
    /// For a container in which only these ways count, or `None` if none is left.
    pub(crate) fn within(&self, ways: [bool; 2]) -> Option<Self> {
        let ways = [self.ways[0] && ways[0], self.ways[1] && ways[1]];
        (ways[0] || ways[1]).then(|| Self {
            ways,
            ..self.clone()
        })
    }

    pub(crate) fn inside(&self) -> Self {
        Self {
            depth: self.depth + 1,
            ..self.clone()
        }
    }

    pub(crate) fn add(
        &self,
        index: usize,
        children: impl Iterator<Item = gpui::Bounds<gpui::Pixels>>,
    ) {
        let around = children
            .filter(|child| !child.is_empty())
            .reduce(|one, other| one.union(&other));
        if let Some(around) = around {
            self.found.borrow_mut().push(Extent {
                index,
                depth: self.depth,
                ways: self.ways,
                from: [around.left().into(), around.top().into()],
                to: [around.right().into(), around.bottom().into()],
            });
        }
    }

    /// Across and down.
    pub(crate) fn excess(&self, window: gpui::Bounds<gpui::Pixels>) -> [Option<Excess>; 2] {
        let found = self.found.borrow();
        let starts = [f32::from(window.left()), f32::from(window.top())];
        let ends = [f32::from(window.right()), f32::from(window.bottom())];
        [0, 1].map(|way| {
            let found = || found.iter().filter(move |extent| extent.ways[way]);
            let large = || {
                found().filter(|extent| extent.to[way] - extent.from[way] > ends[way] - starts[way])
            };
            let after = found().map(|extent| extent.to[way]).reduce(f32::max)? - ends[way];
            // Something small that reaches out there is meant to, as with a negative margin. What is
            // too large and pushed to the end or the middle isn't.
            let before = large()
                .map(|extent| starts[way] - extent.from[way])
                .fold(0., f32::max);
            let (after, before) = (
                if after < LEAST { 0. } else { after },
                if before < LEAST { 0. } else { before },
            );
            if after + before == 0. {
                return None;
            }
            // The innermost one whose content alone is too large: a list, and not its rows, nor
            // the page around it. Without one it is all of them together.
            large()
                .max_by_key(|extent| extent.depth)
                .or_else(|| found().min_by_key(|extent| extent.depth))
                .map(|extent| Excess {
                    points: after + before,
                    before,
                    index: extent.index,
                })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::{bounds, point, px, size};

    fn at(top: f32, height: f32) -> gpui::Bounds<gpui::Pixels> {
        bounds(point(px(0.), px(top)), size(px(100.), px(height)))
    }

    fn down(extents: &Extents, height: f32) -> Option<(f32, f32, usize)> {
        let [across, down] = extents.excess(at(0., height));
        assert_eq!(across, None);
        down.map(|excess| (excess.points, excess.before, excess.index))
    }

    #[test]
    fn names_the_innermost_container_that_is_too_large() {
        let root = Extents::default();
        root.add(
            0,
            [at(0., 40.), at(40., 1_000.), at(1_040., 20.)].into_iter(),
        );
        root.inside()
            .add(2, [at(40., 500.), at(540., 500.)].into_iter());
        root.inside().inside().add(3, [at(540., 500.)].into_iter());
        assert_eq!(down(&root, 600.), Some((460., 0., 2)));
    }

    #[test]
    fn names_the_outermost_one_if_none_is_too_large_alone() {
        let root = Extents::default();
        root.add(0, [at(100., 300.), at(400., 250.)].into_iter());
        root.inside().add(1, [at(400., 250.)].into_iter());
        assert_eq!(down(&root, 600.), Some((50., 0., 0)));
        assert_eq!(down(&root, 649.5), None);
        assert_eq!(down(&Extents::default(), 600.), None);
    }

    #[test]
    fn counts_what_is_pushed_out_at_the_start() {
        let middle = Extents::default();
        middle.add(0, [at(-450., 1_500.)].into_iter());
        assert_eq!(down(&middle, 600.), Some((900., 450., 0)));

        let end = Extents::default();
        end.add(0, [at(-900., 1_500.)].into_iter());
        assert_eq!(down(&end, 600.), Some((900., 900., 0)));

        // A negative margin is meant.
        let small = Extents::default();
        small.add(0, [at(-8., 100.)].into_iter());
        assert_eq!(down(&small, 600.), None);
    }

    #[test]
    fn each_way_counts_by_itself() {
        let root = Extents::default();
        let sideways = root.within([false, true]).unwrap();
        let large = bounds(point(px(0.), px(0.)), size(px(900.), px(900.)));
        sideways.inside().add(1, [large].into_iter());
        assert_eq!(down(&root, 600.), Some((300., 0., 1)));
        assert!(sideways.within([true, false]).is_none());
    }
}
