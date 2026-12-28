<!-- area: Fixes -->
- **Fix `ztk::document`, which could ask to reload a file that only the app itself had saved** (ztk#2475): on a busy Mac the system tells of a save some seconds later. The document compares the time of the file in nanoseconds now, so it sees that nothing changed. New permissions of a file bring no question either.
