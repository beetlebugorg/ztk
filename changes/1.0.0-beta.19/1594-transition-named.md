<!-- area: Themes -->
- **A transition moves only the properties that it names (#1594).** A rule with `transition: min-width 500ms` no longer fades a change of `background`, and a change of a property with no transition of its own shows at once, as in CSS. This holds for widgets and for the parts of ttk widgets, such as `TProgressbar::bar`.
