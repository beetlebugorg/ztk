<!-- area: Examples -->
- **The polyglot example runs on Tcl 9** (ztk#2478): `examples/polyglot` reads its colors by their full names. Tcl 9 does not look up a relative name such as `app::color` in the global namespace, so the example failed in its check.
