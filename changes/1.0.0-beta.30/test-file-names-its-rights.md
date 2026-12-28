<!-- area: Fixes -->
- **Breaking: `ztk test` gives a test file no capability that you did not name.** A line `#: allow exec` at the top of a test file gave it `exec` when the project allowed it, with no question, so the tests of a foreign project could start programs. The line now only says what the file needs. Give it with `ztk test --allow exec`.
