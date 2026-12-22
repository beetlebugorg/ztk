<!-- area: Compatibility -->
- **`get` of a new scrollbar** (ztk#2400): `get` of a classic scrollbar before any `set` gives `0 0 0 0` at the level 8.6 and `0.0 0.0` at the level 9.1, as Tk does.
