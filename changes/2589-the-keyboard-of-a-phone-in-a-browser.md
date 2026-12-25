- **`tk insets` knows the keyboard of a phone in a browser** (#2589): on
  the web, `tk insets` gave `keyboard 0` while the keyboard covered the
  foot of the page, so a text field stayed under it. The page reads its
  visual viewport now: the part of the window below it is the keyboard,
  with an `<<Insets>>` event as it comes and goes. A page that a person
  zoomed in has no keyboard.
