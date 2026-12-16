- **A Go app keeps its thread (#2408).** `ztk.New` locks the calling goroutine to its thread, and `Close` unlocks it. Before, the scheduler could move the goroutine to another thread between two calls, where libztk found no Go command and the program stopped with a signal.
<!-- area: Bindings -->
