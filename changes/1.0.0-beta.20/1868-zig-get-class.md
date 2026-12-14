<!-- area: Widgets -->
- **`get(.class_)`, `get(.type_)`, and `get(.use_)` of the Zig API read the option** (#1868). The call asked Tk for `-class_`, so it failed with "unknown option". It now asks for `-class`.
