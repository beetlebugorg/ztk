<!-- area: Speed -->
- **`update idletasks` draws no extra picture**: a script that asks for a
  size several times in a row, as a layout does, gets its geometry and
  the scripts of a redisplay each time, and one picture at the end. The
  picture is left to the loop when one came, or the script began, less
  than 50 ms ago. A script that works for longer still shows how far it
  is. On a desk, a report of Lookout shows after 21 to 28 ms and no
  longer after 45 to 56.
