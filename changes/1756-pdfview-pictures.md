- **`ztk::pdfview` shows a page with a picture** (#1756). Such a page
  stopped the program. The cause was the name of the picture, with four
  colons in a row, so `image create photo a::::b` stopped it too.
