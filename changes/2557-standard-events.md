<!-- area: Fixes -->
- **Fix `event info` and `event delete` for the standard virtual events,**
  such as `<<Copy>>`, `<<SelectAll>>`, and `<<NextWindow>>` (#2557).
  `event info` lists them with their keys, and `event delete` takes a key
  from each widget. `bind all <Key-Tab> {}` no longer stops the Tab key.
- **Add keys of Tk on X11 for Linux:** Control with `b`, `f`, `n`, and `p`
  moves in a text, and the middle button puts the selection into it.
  When the app binds one of these keys, the text leaves the key to the app.
- **Remove Control with `b` and `f` from a text and an entry on Windows,**
  as in Tk. They moved the insert cursor there.
