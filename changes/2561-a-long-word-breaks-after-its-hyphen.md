- **A long word breaks after its hyphen** (#2561): with `-wraplength`, a
  word that is wider than the line broke at any letter. It breaks after a
  hyphen of it now, or at a zero-width space (U+200B), and only a part that
  is still too wide breaks at a letter. A word that fits stays whole.
