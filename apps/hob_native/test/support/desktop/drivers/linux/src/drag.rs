//! Files dragged from another program, as a file manager does it (XDND 5), and as one that is broken
//! or means harm.

use crate::atom;
use std::{
    error::Error,
    io, process, thread,
    time::{Duration, Instant},
};
use x11rb::{
    connection::Connection,
    protocol::{
        xproto::{
            AtomEnum, ChangeWindowAttributesAux, ClientMessageEvent, ConnectionExt,
            CreateWindowAux, EventMask, PropMode, Property, SelectionNotifyEvent,
            SelectionRequestEvent, WindowClass, SELECTION_NOTIFY_EVENT,
        },
        Event,
    },
    rust_connection::RustConnection,
    wrapper::ConnectionExt as _,
    CURRENT_TIME,
};

/// What a toolkit sends at once of a long list.
pub const PIECE: usize = 65_536;

/// Drags files onto `window` and drops them at a point of it. `list` is the `text/uri-list` that is
/// offered. `how`:
///
/// - `at-once`, `in-pieces` (INCR): as file managers do;
/// - `drop-first`: in pieces, and dropped before the window has been given any;
/// - `text-first`: offers a text before the list;
/// - `only-text`: offers the list as a text, and nothing else;
/// - `late-answer`: leaves with the list asked for, comes again with another drag, and then
///   answers the first request too, on both windows;
/// - `wrong-type`: gives a text where the list was asked for;
/// - `announces-1gb`: says that a gigabyte will come, and sends a byte now and then;
/// - `endless`: says that little will come, and sends pieces for ever;
/// - `trickles`: says that little will come, and sends a byte now and then;
/// - `silent`: never answers;
/// - `window-closes`: drops, asks the window to close, and gives the list once it is gone;
/// - `dies`: ends in the middle of the list, without a word;
/// - `dies-over-it`: ends once the list was given, before a drop.
///
/// Prints what the window said of the drop: `taken` or `refused`. The two that die print `died`.
pub fn files(window: u32, at: (i16, i16), list: &[u8], how: &str) -> Result<(), Box<dyn Error>> {
    let mut source = Source::new(window, at)?;
    let offered = match how {
        "text-first" => [source.text, source.uri_list, 0],
        "only-text" => [source.text, 0, 0],
        _other => [source.uri_list, 0, 0],
    };
    source.come(offered, 1_000)?;

    if how == "only-text" {
        source.drop()?;
        return source.end(None);
    }
    let request = source.asked()?;
    match how {
        "at-once" | "text-first" => {
            source.give(&request, request.target, list)?;
            source.answer(&request, request.time)?;
            source.drop()?;
            source.end(None)
        }
        "in-pieces" | "drop-first" => {
            if how == "drop-first" {
                source.drop()?;
                // Long enough for the window to have read it.
                thread::sleep(Duration::from_millis(200));
            }
            source.announce(&request, list.len())?;
            for piece in list.chunks(PIECE).chain([&[][..]]) {
                source.taken(&request)?;
                source.give(&request, source.uri_list, piece)?;
            }
            if how == "in-pieces" {
                source.drop()?;
            }
            source.end(None)
        }
        "late-answer" => {
            source.tell(b"XdndLeave", [source.window, 0, 0, 0, 0])?;
            source.come(offered, 2_000)?;
            let next = source.asked()?;
            let wrong = b"file:///of/the/drag/before";
            // Its window is gone, or this would be taken for the answer.
            let _gone = source.give(&request, request.target, wrong);
            let _gone = source.answer(&request, request.time);
            source.give(&next, next.target, wrong)?;
            source.answer(&next, request.time)?;
            thread::sleep(Duration::from_millis(200));
            source.give(&next, next.target, list)?;
            source.answer(&next, next.time)?;
            source.drop()?;
            source.end(None)
        }
        "wrong-type" => {
            source.give(&request, AtomEnum::STRING.into(), list)?;
            source.answer(&request, request.time)?;
            source.drop()?;
            source.end(None)
        }
        "announces-1gb" | "trickles" => {
            let size = if how == "trickles" { 1_000 } else { 1 << 30 };
            source.announce(&request, size)?;
            source.drop()?;
            source.end(Some((&request, b"a", Duration::from_millis(100))))
        }
        "endless" => {
            source.announce(&request, 1_000)?;
            source.drop()?;
            source.end(Some((&request, &[b'a'; PIECE], Duration::ZERO)))
        }
        "silent" => {
            source.drop()?;
            source.end(None)
        }
        "window-closes" => {
            source.drop()?;
            crate::close_window(window)?;
            let end = Instant::now() + Duration::from_secs(60);
            while source
                .connection
                .get_window_attributes(window)?
                .reply()
                .is_ok()
            {
                if Instant::now() > end {
                    return Err(io::Error::from(io::ErrorKind::TimedOut).into());
                }
                thread::sleep(Duration::from_millis(1));
            }
            // What it asked with may be gone too.
            let _gone = source.give(&request, request.target, list);
            let _gone = source.answer(&request, request.time);
            source.end(None)
        }
        "dies" => {
            source.announce(&request, list.len())?;
            source.taken(&request)?;
            source.give(&request, source.uri_list, &list[..list.len() / 2])?;
            println!("died");
            process::exit(0)
        }
        "dies-over-it" => {
            source.give(&request, request.target, list)?;
            source.answer(&request, request.time)?;
            source.taken(&request)?;
            source.come_closer(3_000)?;
            thread::sleep(Duration::from_millis(200));
            println!("died");
            process::exit(0)
        }
        _other => Err(io::Error::new(io::ErrorKind::InvalidInput, how).into()),
    }
}

/// The other program.
pub struct Source {
    pub connection: RustConnection,
    pub window: u32,
    target: u32,
    /// Where the pointer is on the screen, as XdndPosition has it.
    place: u32,
    pub uri_list: u32,
    pub text: u32,
}

impl Source {
    /// One that drags nothing.
    pub fn idle() -> Result<Self, Box<dyn Error>> {
        let (connection, screen) = x11rb::connect(None)?;
        let root = connection.setup().roots[screen].root;
        let window = connection.generate_id()?;
        let aux = CreateWindowAux::new();
        let class = WindowClass::INPUT_ONLY;
        connection
            .create_window(0, window, root, 0, 0, 1, 1, 0, class, 0, &aux)?
            .check()?;
        Ok(Self {
            uri_list: atom(&connection, b"text/uri-list")?,
            text: atom(&connection, b"text/plain;charset=utf-8")?,
            place: 0,
            target: root,
            connection,
            window,
        })
    }

    fn new(target: u32, (x, y): (i16, i16)) -> Result<Self, Box<dyn Error>> {
        let Self {
            connection,
            window,
            target: root,
            ..
        } = Self::idle()?;
        let selection = atom(&connection, b"XdndSelection")?;
        connection
            .set_selection_owner(window, selection, CURRENT_TIME)?
            .check()?;
        let at = connection
            .translate_coordinates(target, root, x, y)?
            .reply()?;
        connection
            .warp_pointer(x11rb::NONE, target, 0, 0, 0, 0, x, y)?
            .check()?;
        Ok(Self {
            uri_list: atom(&connection, b"text/uri-list")?,
            text: atom(&connection, b"text/plain;charset=utf-8")?,
            place: (u32::from(at.dst_x as u16) << 16) | u32::from(at.dst_y as u16),
            connection,
            window,
            target,
        })
    }

    fn tell(&self, name: &[u8], data: [u32; 5]) -> Result<(), Box<dyn Error>> {
        let message = ClientMessageEvent::new(32, self.target, atom(&self.connection, name)?, data);
        self.connection
            .send_event(false, self.target, EventMask::NO_EVENT, message)?
            .check()?;
        Ok(())
    }

    fn come(&self, [first, second, third]: [u32; 3], time: u32) -> Result<(), Box<dyn Error>> {
        let enter = [self.window, 5 << 24, first, second, third];
        self.tell(b"XdndEnter", enter)?;
        self.come_closer(time)
    }

    fn come_closer(&self, time: u32) -> Result<(), Box<dyn Error>> {
        let copy = atom(&self.connection, b"XdndActionCopy")?;
        self.tell(b"XdndPosition", [self.window, 0, self.place, time, copy])
    }

    fn drop(&self) -> Result<(), Box<dyn Error>> {
        self.tell(b"XdndDrop", [self.window, 0, CURRENT_TIME, 0, 0])
    }

    /// The next event that `wanted` takes. Fails after a minute without one.
    fn wait<T>(&self, mut wanted: impl FnMut(&Event) -> Option<T>) -> Result<T, Box<dyn Error>> {
        let end = Instant::now() + Duration::from_secs(60);
        while Instant::now() < end {
            match self.connection.poll_for_event()? {
                Some(event) => {
                    if let Some(found) = wanted(&event) {
                        return Ok(found);
                    }
                }
                None => thread::sleep(Duration::from_millis(1)),
            }
        }
        Err(io::Error::from(io::ErrorKind::TimedOut).into())
    }

    /// Waits until the window asks for the list. From then on it is told what the window takes.
    fn asked(&mut self) -> Result<SelectionRequestEvent, Box<dyn Error>> {
        let request = self.wait(|event| match event {
            Event::SelectionRequest(request) => Some(*request),
            _other => None,
        })?;
        let watch = ChangeWindowAttributesAux::new().event_mask(EventMask::PROPERTY_CHANGE);
        // The window may have given up already.
        let _gone = self
            .connection
            .change_window_attributes(request.requestor, &watch)?
            .check();
        Ok(request)
    }

    pub fn give(
        &self,
        request: &SelectionRequestEvent,
        kind: u32,
        bytes: &[u8],
    ) -> Result<(), Box<dyn Error>> {
        let (to, property) = (request.requestor, request.property);
        self.connection
            .change_property8(PropMode::REPLACE, to, property, kind, bytes)?
            .check()?;
        Ok(())
    }

    /// Says that what was asked for is there.
    pub fn answer(&self, request: &SelectionRequestEvent, time: u32) -> Result<(), Box<dyn Error>> {
        let notice = SelectionNotifyEvent {
            response_type: SELECTION_NOTIFY_EVENT,
            sequence: 0,
            time,
            requestor: request.requestor,
            selection: request.selection,
            target: request.target,
            property: request.property,
        };
        self.connection
            .send_event(false, request.requestor, EventMask::NO_EVENT, notice)?
            .check()?;
        Ok(())
    }

    /// Says that the list will come in pieces, `size` bytes or more.
    pub fn announce(
        &self,
        request: &SelectionRequestEvent,
        size: usize,
    ) -> Result<(), Box<dyn Error>> {
        let incr = atom(&self.connection, b"INCR")?;
        let (to, property) = (request.requestor, request.property);
        let size = [u32::try_from(size)?];
        self.connection
            .change_property32(PropMode::REPLACE, to, property, incr, &size)?
            .check()?;
        self.answer(request, request.time)
    }

    /// Waits until the window has taken what it was given.
    fn taken(&self, request: &SelectionRequestEvent) -> Result<(), Box<dyn Error>> {
        self.wait(|event| took(event, request).then_some(()))
    }

    /// Waits for what the window says of the drop, and prints it. Until then it is given
    /// `more` each time it has taken the last, after a pause.
    fn end(
        &self,
        more: Option<(&SelectionRequestEvent, &[u8], Duration)>,
    ) -> Result<(), Box<dyn Error>> {
        let finished = atom(&self.connection, b"XdndFinished")?;
        let taken = self.wait(|event| {
            if let (Some((request, bytes, pause)), Event::PropertyNotify(_)) = (more, event) {
                if took(event, request) {
                    thread::sleep(pause);
                    // The window has given up. What it says of it comes next.
                    let _gone = self.give(request, self.uri_list, bytes);
                }
            }
            match event {
                Event::ClientMessage(message) if message.type_ == finished => {
                    Some(message.data.as_data32()[1] & 1 == 1)
                }
                _other => None,
            }
        })?;
        println!("{}", if taken { "taken" } else { "refused" });
        Ok(())
    }
}

pub fn took(event: &Event, request: &SelectionRequestEvent) -> bool {
    matches!(event, Event::PropertyNotify(notice)
        if notice.window == request.requestor
            && notice.atom == request.property
            && notice.state == Property::DELETE)
}
