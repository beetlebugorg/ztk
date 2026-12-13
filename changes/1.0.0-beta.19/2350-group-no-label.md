<!-- area: Accessibility -->
- **A frame gets no name from a label next to it (#2350):** a `frame`, a `ttk::frame`, or a `panedwindow` next to a label got its text since #2337, and VoiceOver showed it as a group with that name. A group keeps only its own name, and with none it is no element, as before.
