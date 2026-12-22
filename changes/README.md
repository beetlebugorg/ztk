# Changes

Each pull request writes its entry of the changelog as a new file in this
folder, not in `CHANGELOG.md`. Two pull requests never change the same
file, so their entries never conflict.

- Name the file `NUMBER-WORDS.md`: the issue number and a few words, such
  as `1562-text-peers.md`.
- Write one list item in the form of `CHANGELOG.md`: a bold start, the
  issue in parentheses, then the change.
- A pull request with no change for users has no file.

`tclsh tools/changelog.tcl` shows the entries in order. At a release,
`tclsh tools/changelog.tcl --release VERSION` copies them into a new
section of `CHANGELOG.md` with the version and the date, below an empty
section "Unreleased", and moves the files into the folder of the tag, such
as `changes/1.0.0-beta.13/`. The commit of the version has this
move, so the entries of each release stay together. The page Changelog
of the website shows them under "Unreleased" before that.

The page Changelog groups the entries of "Unreleased" by area. A line
`<!-- area: NAME -->` in the file sets the area, such as `Docs`. With no
such line, the site takes the first widget or command in the bold start
(`ztk::NAME`, `ttk::NAME`, or a Tk widget name). Then it tries the keywords
of its table in `docs/site/fm/ztk.tcl`: Docs, Compatibility, Themes, Web,
and Platforms. The area Core is the last choice.
