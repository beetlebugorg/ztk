<!-- area: Widgets -->
- **`ztk::document` asks one time about a change of its file** (#2475): a late event of an own save, or a second event of one change, opened the question "The file NAME changed on disk. Reload it?" again. The watch now compares the time of the last write in nanoseconds, so only a new write of the file gives the event or the question.
