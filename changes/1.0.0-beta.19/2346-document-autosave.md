<!-- area: ztk::document -->
- **Autosave.** `ztk::document create doc -autosave SECONDS` writes a modified document to a recovery file in the data folder of the app after SECONDS. A save and a clean close delete the file (ztk#2346).
- **`ztk::documents recover`.** Lists the recovery files of a run that crashed, and `recover FILE` opens one as a modified document with the path of its file. The Zig, Go, and Rust APIs have `documents_recover` and `documents_recover_file`.
