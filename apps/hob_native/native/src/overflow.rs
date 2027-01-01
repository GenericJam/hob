//! What of a window's content reaches out of it, where nothing scrolls. In development its process
//! asks for that (`:overflow` of its lifecycle) and tells the author, once for each window.
//!
//! Each container says where its children are. One that scrolls, cuts off or stands by itself
//! (`absolute`) says nothing of what is in it.

use std::{cell::RefCell, rc::Rc};

/// Around the children of a container, in window points.
#[derive(Clone, Copy, Debug)]
struct Extent {
    /// The container's place in the tree (`InspectElement::index`), and how deep it is.
    index: usize,
    depth: usize,
    from: [f32; 2],
    to: [f32; 2],
}

/// How far the content reaches out in one direction, in window points, and the container to scroll.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Excess {
    pub(crate) points: f32,
    pub(crate) index: usize,
}

/// Less is rounding.
const LEAST: f32 = 1.0;

/// Where a container notes its children. Each one inside is one deeper.
#[derive(Clone, Default)]
pub(crate) struct Extents {
    found: Rc<RefCell<Vec<Extent>>>,
    depth: usize,
}

impl Extents {
    pub(crate) fn inside(&self) -> Self {
        Self {
            found: self.found.clone(),
            depth: self.depth + 1,
        }
    }

    pub(crate) fn add<'a>(
        &self,
        index: usize,
        children: impl Iterator<Item = &'a gpui::Bounds<gpui::Pixels>>,
    ) {
        let around = children
            .filter(|child| !child.is_empty())
            .copied()
            .reduce(|one, other| one.union(&other));
        if let Some(around) = around {
            self.found.borrow_mut().push(Extent {
                index,
                depth: self.depth,
                from: [around.left().into(), around.top().into()],
                to: [around.right().into(), around.bottom().into()],
            });
        }
    }

    /// Across and down.
    pub(crate) fn excess(&self, window: gpui::Bounds<gpui::Pixels>) -> [Option<Excess>; 2] {
        let found = self.found.borrow();
        let ends = [f32::from(window.right()), f32::from(window.bottom())];
        let sides = [f32::from(window.size.width), f32::from(window.size.height)];
        [0, 1].map(|way| {
            let end = found.iter().map(|extent| extent.to[way]).reduce(f32::max)?;
            let points = end - ends[way];
            if points < LEAST {
                return None;
            }
            // The innermost one whose content alone is too large: a list, and not its rows, nor
            // the page around it. Without one it is all of them together.
            let large = |extent: &&Extent| extent.to[way] - extent.from[way] > sides[way];
            found
                .iter()
                .filter(large)
                .max_by_key(|extent| extent.depth)
                .or_else(|| found.iter().min_by_key(|extent| extent.depth))
                .map(|extent| Excess {
                    points,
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

    #[test]
    fn names_the_innermost_container_that_is_too_large() {
        let root = Extents::default();
        root.add(0, [at(0., 40.), at(40., 1_000.), at(1_040., 20.)].iter());
        root.inside().add(2, [at(40., 500.), at(540., 500.)].iter());
        root.inside().inside().add(3, [at(540., 500.)].iter());

        let excess = root.excess(at(0., 600.));
        assert_eq!(excess[0], None);
        assert_eq!(
            excess[1],
            Some(Excess {
                points: 460.,
                index: 2
            })
        );
    }

    #[test]
    fn names_the_outermost_one_if_none_is_too_large_alone() {
        let root = Extents::default();
        root.add(0, [at(100., 300.), at(400., 250.)].iter());
        root.inside().add(1, [at(400., 250.)].iter());

        assert_eq!(
            root.excess(at(0., 600.))[1],
            Some(Excess {
                points: 50.,
                index: 0
            })
        );
        assert_eq!(root.excess(at(0., 650.5)), [None, None]);
        assert_eq!(Extents::default().excess(at(0., 600.)), [None, None]);
    }
}
