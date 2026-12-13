<!-- area: Canvas -->
- **A smart guide on one axis leaves the other axis on the grid (#2342).** `snap -smart` with `-grid` used to keep the point as it was on the axis with no guide; that axis now snaps to the grid.
- **`ztk::canvas select` works from a namespace with its own `bind` (#2342).** The editor calls `::bind` and the other commands of Tk by their global names.
