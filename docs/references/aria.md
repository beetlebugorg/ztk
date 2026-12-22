# ARIA

The elements of the web build for a screen reader (`web/ztk.js`, `src/a11y_json.zig`, ztk#1224) follow these specifications of the W3C. ztk has no code or text from them.

| Source | How ztk uses it |
|---|---|
| [WAI-ARIA 1.2](https://www.w3.org/TR/wai-aria-1.2/), W3C Recommendation | The roles, the states, and the properties of each element, the roles whose children are presentational, `aria-activedescendant` for the active row, tab, or menu entry, and the live regions |
| [ARIA in HTML](https://www.w3.org/TR/html-aria/), W3C Recommendation | The roles that an `<input>` and a `<textarea>` can have |
| [ARIA Authoring Practices Guide](https://www.w3.org/WAI/ARIA/apg/) | The keyboard and the states of a combobox, a menu bar, a tree, and tabs |

The manual page `accessible` of Tk 9.1 gives the names of the roles that `tk accessible set_acc_role` takes ([Tk](tk.md)).
