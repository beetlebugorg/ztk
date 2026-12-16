<!-- area: Compatibility -->
- **`::tk::startOfCluster` and `::tk::endOfCluster` give whole grapheme clusters** (#2387), as Tk 9.1 with ICU does: a letter with a combining mark is one cluster, so the cursor of an entry and a spinbox in Tcl 9.1 mode moves over it as one character.
