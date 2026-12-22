<!-- area: Bindings -->
- **A sequence of events matches again after a match** (ztk#2504): a binding such as `gg` runs at each second press of g, as in Tk. It ran only once until another event ended the sequence. A sequence also matches in the other cases where Tk gives a match, such as `ab` for the keys a a a b.
