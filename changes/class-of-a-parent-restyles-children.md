<!-- area: Styles -->
- **A class or a state of a widget changes the widgets inside it at
  once**: with `:root.wide { --size: 60px }` or
  `:root.wide Label { font-size: 60px }`, `ztk::class . add wide` did
  nothing to widgets that were there already, unless the look of the
  window itself changed too. The same was true for a rule such as
  `.row:hover Label`. A state that no such rule names still gives no
  widget inside a new style.
