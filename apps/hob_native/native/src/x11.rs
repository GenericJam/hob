//! hob's own connection to the X server, for what GPUI doesn't tell of a window: its frame, its
//! states, the work area. One for the thread that draws, kept open: a window that is dragged asks
//! with every step, and opening a connection costs more than all the questions.

use std::{cell::RefCell, collections::HashMap, rc::Rc};
use x11rb::{
    connection::Connection,
    protocol::xproto::{self, ConnectionExt as _},
    rust_connection::RustConnection,
};

pub(crate) struct Server {
    pub(crate) connection: RustConnection,
    screen: usize,
    atoms: RefCell<HashMap<&'static [u8], u32>>,
}

thread_local! {
    static SERVER: RefCell<Option<Rc<Server>>> = const { RefCell::new(None) };
}

/// `None` where there is no X server, as on Wayland without one.
pub(crate) fn server() -> Option<Rc<Server>> {
    SERVER.with_borrow_mut(|kept| {
        if kept.as_ref().is_none_or(|server| !server.is_there()) {
            *kept = Server::connect().map(Rc::new);
        }
        kept.clone()
    })
}

impl Server {
    fn connect() -> Option<Self> {
        let (connection, screen) = x11rb::connect(None).ok()?;
        Some(Self {
            connection,
            screen,
            atoms: RefCell::default(),
        })
    }

    /// Also takes away the errors of requests nobody waited for: they would pile up.
    fn is_there(&self) -> bool {
        loop {
            match self.connection.poll_for_event() {
                Ok(Some(_event)) => {}
                Ok(None) => return true,
                Err(_gone) => return false,
            }
        }
    }

    pub(crate) fn root(&self) -> Option<&xproto::Screen> {
        self.connection.setup().roots.get(self.screen)
    }

    /// `None` while nobody has made it, so no window has such a property either.
    pub(crate) fn atom(&self, name: &'static [u8]) -> Option<u32> {
        if let Some(atom) = self.atoms.borrow().get(name) {
            return Some(*atom);
        }
        let reply = self.connection.intern_atom(true, name).ok()?.reply().ok()?;
        if reply.atom == x11rb::NONE {
            return None;
        }
        self.atoms.borrow_mut().insert(name, reply.atom);
        Some(reply.atom)
    }

    /// The numbers in a window's property, at most `length`.
    pub(crate) fn values(
        &self,
        window: xproto::Window,
        name: &'static [u8],
        kind: u32,
        length: u32,
    ) -> Option<Vec<u32>> {
        let reply = self
            .connection
            .get_property(false, window, self.atom(name)?, kind, 0, length)
            .ok()?
            .reply()
            .ok()?;
        reply.value32().map(Iterator::collect)
    }
}
