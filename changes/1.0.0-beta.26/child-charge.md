<!-- area: Platforms -->
- The heap work of the app of a child interpreter (its library at `load`, its events, its timers, and its frames) counts against that child and its memory limit, not against its parent: 10 safe children with Tk charged 449 KB each to the parent, and now 14 KB (ztk#2449).
