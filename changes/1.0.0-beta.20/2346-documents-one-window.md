<!-- area: ztk::document -->
- **An app with one window keeps its document.** When `-opencommand` of `ztk::documents` gives a document that was open already, a cancel or an error of the open leaves it; before, ztk deleted it, and the app had no document.
