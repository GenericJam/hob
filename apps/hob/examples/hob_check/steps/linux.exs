# What to try on Linux: {id, title, what to do and what should happen}. Written for GNOME.
[
  {"accents", "Accents",
   "Add it once: Settings, Keyboard, Input Sources, +, English (US, intl., with dead keys). Switch to it with Super-Space. In One line, type ' and then e. It should give é."},
  {"japanese", "Japanese",
   "Once: install ibus-mozc, log out and in, and add Japanese (Mozc) to the input sources. Switch to it, choose Hiragana and type nihongo in One line and in Several lines. It should be underlined; Space offers 日本語, Return takes it. The choices should appear next to the text."},
  {"screen_reader", "Orca",
   "Press Super-Alt-S. Tab through the fields and buttons. Each should say its name, what it is and what is in it."},
  {"dialog", "Dialog",
   "With Orca on, press Open dialog. It should say the title and stay inside the dialog. Escape closes it and returns you to where you were."},
  {"list", "List",
   "Go to the list and use the arrow keys. It should read each item as you reach it."},
  {"announcement", "Announcement",
   "Press Save. Without moving, you should hear: Saved, 3 notes. Then turn Orca off with Super-Alt-S."},
  {"scrolling", "Scrolling",
   "Scroll the list with two fingers and with a mouse wheel. It should follow smoothly and in the right direction."},
  {"sleep", "Sleep",
   "Suspend the computer for half a minute and wake it. The clock should go on and the window should look the same."},
  {"displays", "Two displays",
   "Only with a second display, best with another scale: drag the window over and back. Text should stay sharp and the size sensible."},
  {"wayland", "Wayland",
   "Only if you can: log out, choose the Wayland session with the gear on the login screen, start this again and repeat Accents, Scrolling and Two displays."}
]
