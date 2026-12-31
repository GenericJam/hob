use std::{env, error::Error, fs::File, io, io::Write, process, thread, time::Duration};
use x11rb::{
    connection::Connection,
    properties::WmSizeHints,
    protocol::{
        xinput,
        xproto::{
            AtomEnum, ChangeWindowAttributesAux, ClientMessageEvent, ConfigureWindowAux,
            ConnectionExt, CreateWindowAux, EventMask, ImageFormat, PropMode, Property,
            SelectionNotifyEvent, WindowClass, KEY_PRESS_EVENT, KEY_RELEASE_EVENT,
            SELECTION_NOTIFY_EVENT,
        },
        xtest::ConnectionExt as _,
        Event,
    },
    rust_connection::RustConnection,
    wrapper::ConnectionExt as _,
    CURRENT_TIME,
};

fn main() -> Result<(), Box<dyn Error>> {
    let args = env::args().skip(1).collect::<Vec<_>>();

    match args.as_slice() {
        [command, window] if command == "close-window" => close_window(window.parse()?),
        [command, window] if command == "minimum-size" => minimum_size(window.parse()?),
        [command, window, path] if command == "capture-window" => {
            capture_window(window.parse()?, path)
        }
        [command] if command == "window-manager" => window_manager(),
        [command] if command == "stale-window-manager" => stale_window_manager(),
        [command] if command == "clear-window-manager" => clear_window_manager(),
        [command, actions @ ..] if command == "keys" => keys(actions),
        [command, window] if command == "watch-keys" => watch_keys(window.parse()?),
        [command, delay, names @ ..] if command == "tap-keys" => tap_keys(delay.parse()?, names),
        [command, window, x, y, list, how @ ..] if command == "drag-files" => drag_files(
            window.parse()?,
            (x.parse()?, y.parse()?),
            &std::fs::read(list)?,
            how,
        ),
        _ => Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "usage: hob-e2e-driver close-window WINDOW_ID | minimum-size WINDOW_ID | \
             capture-window WINDOW_ID PATH | window-manager | stale-window-manager | \
             clear-window-manager | keys (down|up KEY)... | watch-keys WINDOW_ID | \
             tap-keys DELAY_MS KEY... | drag-files WINDOW_ID X Y LIST_PATH [in-pieces] [drop-first]",
        )
        .into()),
    }
}

fn close_window(window: u32) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let wm_protocols = connection
        .intern_atom(false, b"WM_PROTOCOLS")?
        .reply()?
        .atom;
    let wm_delete_window = connection
        .intern_atom(false, b"WM_DELETE_WINDOW")?
        .reply()?
        .atom;
    let event = ClientMessageEvent::new(
        32,
        window,
        wm_protocols,
        [wm_delete_window, CURRENT_TIME, 0, 0, 0],
    );

    connection
        .send_event(false, window, EventMask::NO_EVENT, event)?
        .check()?;
    connection.flush()?;
    Ok(())
}

/// Prints the minimum size in the window's WM_NORMAL_HINTS, `WIDTH HEIGHT` in pixels, or
/// nothing when it gives none.
fn minimum_size(window: u32) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let hints = WmSizeHints::get_normal_hints(&connection, window)?.reply()?;
    if let Some((width, height)) = hints.and_then(|hints| hints.min_size) {
        println!("{width} {height}");
    }
    Ok(())
}

/// Presses and releases keys through XTest, to the focused window, all in one request
/// batch: the X server queues the events together, so the app reads them in one go.
/// `KEY` is a keysym name (see `keysym`).
/// Presses and releases each key, `delay` ms after the one before. Both go to the server in one
/// batch: a key that stays down while this program gets no processor time would be repeated.
/// (xdotool waits in between, and switching the repeat off doesn't always reach XTest's keyboard.)
fn tap_keys(delay: u64, keys: &[String]) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let keyboard = Keyboard::of(&connection)?;
    let keycodes = keys
        .iter()
        .map(|key| keyboard.keycode(key))
        .collect::<Result<Vec<_>, _>>()?;
    for keycode in keycodes {
        for event in [KEY_PRESS_EVENT, KEY_RELEASE_EVENT] {
            connection.xtest_fake_input(event, keycode, CURRENT_TIME, x11rb::NONE, 0, 0, 0)?;
        }
        connection.flush()?;
        thread::sleep(Duration::from_millis(delay));
    }
    connection.get_input_focus()?.reply()?;
    Ok(())
}

/// Which key makes which symbol.
struct Keyboard {
    first: u8,
    per_keycode: usize,
    symbols: Vec<u32>,
}

impl Keyboard {
    fn of(connection: &RustConnection) -> Result<Self, Box<dyn Error>> {
        let setup = connection.setup();
        let first = setup.min_keycode;
        let mapping = connection
            .get_keyboard_mapping(first, setup.max_keycode - first + 1)?
            .reply()?;
        Ok(Self {
            first,
            per_keycode: usize::from(mapping.keysyms_per_keycode),
            symbols: mapping.keysyms,
        })
    }

    fn keycode(&self, name: &str) -> Result<u8, Box<dyn Error>> {
        let invalid = |message: String| io::Error::new(io::ErrorKind::InvalidInput, message);
        let symbol = keysym(name).ok_or_else(|| invalid(format!("unknown key {name}")))?;
        let index = self
            .symbols
            .chunks(self.per_keycode)
            .position(|symbols| symbols.contains(&symbol))
            .ok_or_else(|| invalid(format!("no keycode for {name}")))?;
        Ok(self.first + u8::try_from(index)?)
    }

    /// The name `keycode` takes, of the symbol the key makes by itself.
    fn name(&self, keycode: u8) -> String {
        let row = usize::from(keycode - self.first) * self.per_keycode;
        match self.symbols.get(row) {
            Some(0xff08) => "BackSpace".to_string(),
            Some(0x0020) => "space".to_string(),
            Some(&symbol) => char::from_u32(symbol).map_or(symbol.to_string(), String::from),
            None => keycode.to_string(),
        }
    }
}

/// Until its input ends, writes a line for every key: `pressed KEY` for one that was really pressed,
/// and `delivered KEY` or `repeated KEY` for each press the server gave the window. A key that is
/// held down repeats: the window gets more presses, and there is no raw event for them.
fn watch_keys(window: u32) -> Result<(), Box<dyn Error>> {
    use xinput::{ConnectionExt as _, Device, EventMask as XiMask, XIEventMask};

    let (connection, screen) = x11rb::connect(None)?;
    let setup = connection.setup();
    let root = setup.roots[screen].root;
    let keyboard = Keyboard::of(&connection)?;

    connection.xinput_xi_query_version(2, 2)?.reply()?;
    connection.xinput_xi_select_events(
        root,
        &[XiMask {
            deviceid: Device::ALL_MASTER.into(),
            mask: vec![XIEventMask::RAW_KEY_PRESS],
        }],
    )?;
    // Any number of programs may ask for these, and the window's own still gets them all. Not so in
    // XInput's form, which has a mark for repeats: who asks for that takes them from the window.
    connection
        .change_window_attributes(
            window,
            &ChangeWindowAttributesAux::new().event_mask(EventMask::KEY_PRESS),
        )?
        .check()?;

    thread::spawn(|| {
        let _ = io::copy(&mut io::stdin(), &mut io::sink());
        process::exit(0);
    });
    let mut out = io::stdout();
    writeln!(out, "watching")?;
    out.flush()?;

    // Really pressed, and not delivered yet.
    let mut pressed = Vec::new();
    loop {
        match connection.wait_for_event()? {
            Event::XinputRawKeyPress(key) => {
                let keycode = u8::try_from(key.detail)?;
                pressed.push(keycode);
                writeln!(out, "pressed {} {}", keyboard.name(keycode), key.time)?;
            }
            Event::KeyPress(key) => {
                let how = match pressed.iter().position(|keycode| *keycode == key.detail) {
                    Some(at) => {
                        pressed.remove(at);
                        "delivered"
                    }
                    None => "repeated",
                };
                writeln!(out, "{how} {} {}", keyboard.name(key.detail), key.time)?;
            }
            _ => continue,
        }
        out.flush()?;
    }
}

fn keys(keys: &[String]) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let keyboard = Keyboard::of(&connection)?;
    let invalid = |message: String| io::Error::new(io::ErrorKind::InvalidInput, message);

    if !keys.len().is_multiple_of(2) {
        return Err(invalid("keys: (down|up KEY)...".into()).into());
    }
    for pair in keys.chunks(2) {
        let event = match pair[0].as_str() {
            "down" => KEY_PRESS_EVENT,
            "up" => KEY_RELEASE_EVENT,
            action => return Err(invalid(format!("keys: {action} is not down or up")).into()),
        };
        let keycode = keyboard.keycode(&pair[1])?;
        connection.xtest_fake_input(event, keycode, CURRENT_TIME, x11rb::NONE, 0, 0, 0)?;
    }
    // A round trip: the server has handled the fake input before this returns.
    connection.get_input_focus()?.reply()?;
    Ok(())
}

/// The keysym of an X keysym name: one printable ASCII character, or a named key.
fn keysym(name: &str) -> Option<u32> {
    match name.as_bytes() {
        [byte] if byte.is_ascii_graphic() => Some(u32::from(byte.to_ascii_lowercase())),
        _ => match name {
            "space" => Some(0x0020),
            "BackSpace" => Some(0xff08),
            "Tab" => Some(0xff09),
            "Return" => Some(0xff0d),
            "Escape" => Some(0xff1b),
            "Left" => Some(0xff51),
            "Up" => Some(0xff52),
            "Right" => Some(0xff53),
            "Down" => Some(0xff54),
            _ => None,
        },
    }
}

/// A window manager without EWMH (as twm): owns the root window's substructure redirect,
/// maps the windows that ask to be mapped and configures them as they ask. Prints `ready`,
/// then `activate WINDOW` for each `_NET_ACTIVE_WINDOW` request, which it doesn't act on.
/// Stops when its standard input gets a line or closes.
fn window_manager() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    let active_window = atom(&connection, b"_NET_ACTIVE_WINDOW")?;
    let redirect = ChangeWindowAttributesAux::new()
        .event_mask(EventMask::SUBSTRUCTURE_REDIRECT | EventMask::SUBSTRUCTURE_NOTIFY);
    connection
        .change_window_attributes(root, &redirect)?
        .check()?;
    println!("ready");

    thread::spawn(|| {
        let _ = io::stdin().read_line(&mut String::new());
        process::exit(0);
    });

    loop {
        match connection.wait_for_event()? {
            Event::MapRequest(request) => {
                connection.map_window(request.window)?;
            }
            Event::ConfigureRequest(request) => {
                let configure = ConfigureWindowAux::from_configure_request(&request);
                connection.configure_window(request.window, &configure)?;
            }
            Event::ClientMessage(message) if message.type_ == active_window => {
                println!("activate {}", message.window);
            }
            _ => {}
        }
        connection.flush()?;
    }
}

/// Leaves on the root window the EWMH properties of a window manager that died: it
/// supports `_NET_ACTIVE_WINDOW`, and its supporting window goes away with this process.
fn stale_window_manager() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    let supported = atom(&connection, b"_NET_SUPPORTED")?;
    let active_window = atom(&connection, b"_NET_ACTIVE_WINDOW")?;
    let check = atom(&connection, b"_NET_SUPPORTING_WM_CHECK")?;

    let window = connection.generate_id()?;
    connection
        .create_window(
            0,
            window,
            root,
            0,
            0,
            1,
            1,
            0,
            WindowClass::INPUT_ONLY,
            0,
            &CreateWindowAux::new(),
        )?
        .check()?;
    for (on, property, kind, value) in [
        (window, check, AtomEnum::WINDOW, window),
        (root, check, AtomEnum::WINDOW, window),
        (root, supported, AtomEnum::ATOM, active_window),
    ] {
        connection
            .change_property32(PropMode::REPLACE, on, property, kind, &[value])?
            .check()?;
    }
    Ok(())
}

/// Removes what `stale_window_manager` left.
fn clear_window_manager() -> Result<(), Box<dyn Error>> {
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    for name in [&b"_NET_SUPPORTED"[..], b"_NET_SUPPORTING_WM_CHECK"] {
        let property = atom(&connection, name)?;
        connection.delete_property(root, property)?.check()?;
    }
    Ok(())
}

fn atom(connection: &RustConnection, name: &[u8]) -> Result<u32, Box<dyn Error>> {
    Ok(connection.intern_atom(false, name)?.reply()?.atom)
}

fn capture_window(window: u32, path: &str) -> Result<(), Box<dyn Error>> {
    let (connection, _screen) = x11rb::connect(None)?;
    let geometry = connection.get_geometry(window)?.reply()?;
    let image = connection
        .get_image(
            ImageFormat::Z_PIXMAP,
            window,
            0,
            0,
            geometry.width,
            geometry.height,
            u32::MAX,
        )?
        .reply()?;

    let width = usize::from(geometry.width);
    let height = usize::from(geometry.height);
    let row_size = (width * 3 + 3) & !3;
    let image_size = row_size * height;
    let file_size = 54 + image_size;
    let mut header = Vec::with_capacity(54);
    header.extend_from_slice(b"BM");
    header.extend_from_slice(&(file_size as u32).to_le_bytes());
    header.extend_from_slice(&[0; 4]);
    header.extend_from_slice(&54_u32.to_le_bytes());
    header.extend_from_slice(&40_u32.to_le_bytes());
    header.extend_from_slice(&(width as i32).to_le_bytes());
    header.extend_from_slice(&(height as i32).to_le_bytes());
    header.extend_from_slice(&1_u16.to_le_bytes());
    header.extend_from_slice(&24_u16.to_le_bytes());
    header.extend_from_slice(&0_u32.to_le_bytes());
    header.extend_from_slice(&(image_size as u32).to_le_bytes());
    header.extend_from_slice(&2835_i32.to_le_bytes());
    header.extend_from_slice(&2835_i32.to_le_bytes());
    header.extend_from_slice(&[0; 8]);

    let mut file = File::create(path)?;
    file.write_all(&header)?;
    let padding = vec![0; row_size - width * 3];
    for row in (0..height).rev() {
        let start = row * width * 4;
        for pixel in image.data[start..start + width * 4].as_chunks::<4>().0 {
            file.write_all(&pixel[..3])?;
        }
        file.write_all(&padding)?;
    }
    Ok(())
}

/// Drags files onto a window and drops them at a point of it, as a file manager does (XDND 5).
/// `list` is the `text/uri-list` it offers. `in-pieces` sends that in pieces of 64 KB (INCR), as
/// toolkits do with a long one, and `drop-first` drops before the window has been given it.
/// Returns once the window has said that it is done.
fn drag_files(
    window: u32,
    (x, y): (i16, i16),
    list: &[u8],
    how: &[String],
) -> Result<(), Box<dyn Error>> {
    let in_pieces = how.iter().any(|word| word == "in-pieces");
    let drop_first = how.iter().any(|word| word == "drop-first");
    let (connection, screen) = x11rb::connect(None)?;
    let root = connection.setup().roots[screen].root;
    let source = connection.generate_id()?;
    let aux = CreateWindowAux::new();
    let class = WindowClass::INPUT_ONLY;
    connection
        .create_window(0, source, root, 0, 0, 1, 1, 0, class, 0, &aux)?
        .check()?;
    let selection = atom(&connection, b"XdndSelection")?;
    let uri_list = atom(&connection, b"text/uri-list")?;
    let incr = atom(&connection, b"INCR")?;
    let finished = atom(&connection, b"XdndFinished")?;
    let copy = atom(&connection, b"XdndActionCopy")?;
    connection
        .set_selection_owner(source, selection, CURRENT_TIME)?
        .check()?;

    let tell = |name: &[u8], data: [u32; 5]| -> Result<(), Box<dyn Error>> {
        let message = ClientMessageEvent::new(32, window, atom(&connection, name)?, data);
        connection
            .send_event(false, window, EventMask::NO_EVENT, message)?
            .check()?;
        Ok(())
    };
    let drop_files = || tell(b"XdndDrop", [source, 0, CURRENT_TIME, 0, 0]);
    let at = connection
        .translate_coordinates(window, root, x, y)?
        .reply()?;
    let place = (u32::from(at.dst_x as u16) << 16) | u32::from(at.dst_y as u16);
    connection
        .warp_pointer(x11rb::NONE, window, 0, 0, 0, 0, x, y)?
        .check()?;
    tell(b"XdndEnter", [source, 5 << 24, uri_list, 0, 0])?;
    tell(b"XdndPosition", [source, 0, place, CURRENT_TIME, copy])?;

    let mut pieces = list.chunks(65_536);
    let mut sending = None;
    let mut dropped = false;
    loop {
        match connection.wait_for_event()? {
            Event::SelectionRequest(request) => {
                if drop_first {
                    drop_files()?;
                    dropped = true;
                    // Long enough for the window to have read it.
                    thread::sleep(std::time::Duration::from_millis(200));
                }
                let (to, property) = (request.requestor, request.property);
                if in_pieces {
                    let watched =
                        ChangeWindowAttributesAux::new().event_mask(EventMask::PROPERTY_CHANGE);
                    connection.change_window_attributes(to, &watched)?.check()?;
                    let size = [u32::try_from(list.len())?];
                    connection
                        .change_property32(PropMode::REPLACE, to, property, incr, &size)?
                        .check()?;
                    sending = Some(property);
                } else {
                    connection
                        .change_property8(PropMode::REPLACE, to, property, request.target, list)?
                        .check()?;
                }
                let notice = SelectionNotifyEvent {
                    response_type: SELECTION_NOTIFY_EVENT,
                    sequence: 0,
                    time: request.time,
                    requestor: to,
                    selection: request.selection,
                    target: request.target,
                    property,
                };
                connection
                    .send_event(false, to, EventMask::NO_EVENT, notice)?
                    .check()?;
                if !in_pieces && !dropped {
                    drop_files()?;
                    dropped = true;
                }
            }
            // The window has taken a piece: the next, and at last an empty one.
            Event::PropertyNotify(notice)
                if Some(notice.atom) == sending && notice.state == Property::DELETE =>
            {
                let piece = pieces.next().unwrap_or_default();
                connection
                    .change_property8(
                        PropMode::REPLACE,
                        notice.window,
                        notice.atom,
                        uri_list,
                        piece,
                    )?
                    .check()?;
                if piece.is_empty() {
                    sending = None;
                    if !dropped {
                        drop_files()?;
                        dropped = true;
                    }
                }
            }
            Event::ClientMessage(message) if message.type_ == finished => return Ok(()),
            _ => {}
        }
    }
}
