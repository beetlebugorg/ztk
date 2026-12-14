- **SDK libraries:** the libraries of the SDK of macOS load only from `@loader_path`, `@rpath`, and the system. `libtk` had a run path to a folder of the build. The kit tool now fails on a library with such a path (#2382).
<!-- area: Tools -->
