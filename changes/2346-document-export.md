<!-- area: ztk::document -->
- **Document types.** The new option `-type` of `ztk::document` names the type of a document. A document with a type passes it to `-read` and `-write` after the path, and `open` and `saveas` set it from the extension. A document with no type works as before.
- **Save as another type.** With no `-filetypes`, `saveas` lists the `editor` types of `ztk::documents -types`, the type of the document first.
- **Export.** `NAME export ?TYPE? ?PATH?` writes a copy in a type with no change of the path, the type, or the modified state. The Zig, Go, and Rust APIs have `document_export` and the option `type`. In Zig, the commands of `-read` and `-write` take the event `Path`, the first word, in place of `Data`.
