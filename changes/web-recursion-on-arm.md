<!-- area: Web -->
- **Fix a web app that ended with "Maximum call stack size exceeded" on ARM** when a button pressed itself without an end. The script gets the error "too many nested evaluations" now, as on x86-64. Endless recursion of each kind stops an eighth earlier in a web app.
