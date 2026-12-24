<!-- area: Speed -->
- **A photo takes binary data without a text between.** `-data` and `put` with a byte array, such as the bytes of a PPM or PNG file, made a text of it and read the bytes back from the text. Now a photo keeps the bytes, and `cget -data` gives the same value as before. This helps a program that makes its own pictures and shows each one.
