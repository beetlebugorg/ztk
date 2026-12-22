<!-- area: Bindings -->
- **`Double` and `Triple` count as in Tk** (ztk#2504): `<Double-Key>` and `<Triple-Key>` need presses of the same key, so typing h and i runs no `<Double-Key>` binding. `<Double-ButtonRelease-1>` counts the releases before it, so generated releases with no press match, and one release after three presses does not.
