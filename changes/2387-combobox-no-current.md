<!-- area: Compatibility -->
- **The list of a combobox with no current value** (#2387): with Tk 9.1, the list opens and the wheel steps the value when the text of the combobox is not in its values. `current` gives the empty string in that case, and the library failed with "expected number but got """.
