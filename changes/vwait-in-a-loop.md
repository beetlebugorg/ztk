<!-- area: Compatibility -->
- **`vwait` and `tkwait window` in a loop at the top of a script**: they
  wait in the body of `while`, `for`, and `foreach`. Before, they returned
  at once, and a loop that opened one dialog after another stopped with
  `window name "d" already exists in parent`.
