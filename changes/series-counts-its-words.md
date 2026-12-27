<!-- area: Widgets -->
- **Fix `series delete` and `series names` of a chart, which ignored more words** (ztk#2604): `.c series delete a b` deleted only `a` and gave no error. With a wrong number of words, both give an error now, and nothing changes.
