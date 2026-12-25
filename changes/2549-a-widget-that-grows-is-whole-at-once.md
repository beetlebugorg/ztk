- **A widget that grows is whole at once** (#2549): a label that got its
  picture, or another widget that changed its size and its place in one
  layout, moved to the new place over 120 ms with its new size. On the way
  its parent cut it, or it lay over the widget beside it. It is at its new
  place at once now. A widget that only moves still glides.
