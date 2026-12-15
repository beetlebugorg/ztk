- **ttk::notebook gives the message of Tk 9.1 for an index past the last tab.** At Tk 9.1 the message is `Managed window index "3" out of bounds`, as ttk::panedwindow already gives it. Tk 8.6 keeps `Slave index 3 out of bounds`.
<!-- area: Compatibility -->
