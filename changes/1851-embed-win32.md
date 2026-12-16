<!-- area: Platforms -->
- **Embedded toplevels on Windows** (#1851): with the windowing system win32, the container stays when its embedded toplevel is destroyed, and `toplevel -use` of a window that is no container fails with "the window to use is not a Tk container", as Tk on Windows does.
