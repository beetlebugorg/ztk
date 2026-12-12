<!-- area: ztk::document -->
- **Atomic saves.** With the file capability, `ztk::document` saves through a new file in the same folder and renames it over the old one, with the permissions of the old file. A failed `-write` leaves the old file whole (ztk#2346).
- **`NAME revert`.** Reads the file of a document again, after a question when the document is modified. The Zig, Go, and Rust APIs have `document_revert`.
