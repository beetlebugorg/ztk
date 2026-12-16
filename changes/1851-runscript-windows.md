<!-- area: Platforms -->
- **The main script on Windows** (#1851): a collection in a top command of the main script could free the parsed script, and ztk then stopped with a panic. The script stays live until its last command runs.
