- **`configure` gives back the old value after a nested `configure`**
  (ISSUE-TBD). When `configure` set an option to its same text, a write
  trace configured the widget again, and the first `configure` then
  failed, `cget` read freed memory. The option now gets its old text
  back, as in `wish`. The error of a write trace of the `-variable` of a
  `scale` or a `ttk::scale` no longer reaches the script, as in `wish`.
