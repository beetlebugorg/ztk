- **The tests "r3 init: App.init" fail at fewer allocations.** Each test fails at each of the first and last 32 allocations and at each 16th between them. The three tests took 29 s in a Debug build and now take 3 s, so a loaded host no longer runs them past their watchdog. The wake test of #827 waits 20 s.
<!-- area: Tests -->
