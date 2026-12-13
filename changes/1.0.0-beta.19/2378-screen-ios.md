<!-- area: Platforms -->
- **`ztcl::screen capture -command` on iOS (ztcl#2378):** the iOS host gives the picture of the screen of the app, as `ztk::snapshot .` does; `-display`, `-window`, and `-interactive` give `ZTCL SCREEN UNSUPPORTED`. ztk pins ztcl at 1e0f493d, and `ztk bundle` reads the documents of a target through `documentsOf` of that ztcl.
