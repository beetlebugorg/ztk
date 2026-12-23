<!-- area: Tools -->
- **The section Unreleased of the changelog**: `tools/changelog.tcl --release VERSION` makes the section of the release with its date, and leaves an empty section Unreleased above it, which the docs site needs. `tools/check-repo.tcl` fails when that section is missing.
