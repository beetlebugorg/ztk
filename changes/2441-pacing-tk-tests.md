<!-- area: Platforms -->
- **The frame pacing of the headless backend keeps the Tk tests (ztk#2441).** The pacing of ztk#2441 starts only after three quick frames in a row, `update` draws at once, and `after MS` waits its full time while a frame waits. Six tests of the Tk suite that the pacing broke pass again.
