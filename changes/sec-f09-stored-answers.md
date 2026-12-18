<!-- area: security -->
- An answer "Always allow" counts only for the same folder of the project and the same `--root`. `ztk run FOLDER` keys the answer on FOLDER, not on the current folder, and when the real path of the folder cannot be read, ztk asks and stores nothing.
