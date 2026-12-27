<!-- area: Tk commands -->
- **A child interpreter that is deleted in its own event** (ztk#2504): a handler of `interp bgerror`, a timer, or a binding of a child interpreter with Tk can delete that interpreter through an alias. The program crashed.
