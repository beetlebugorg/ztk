<!-- area: Bindings -->
- **An error with no caller** (ztk#2504): `bgerror` gets the error of a binding, a timer, or a callback in the idle time, after the script that runs, as in Tk. The errors keep their order. It got the error of a binding inside `event generate`. A script that waits for the error calls `update` or `update idletasks` first.
