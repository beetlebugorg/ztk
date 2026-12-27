<!-- area: Text -->
- **Broken bytes before an Arabic letter stop no program** (#2526). The code that joins the letters read the bytes before a letter as one code point without a check of their count. With bytes that are not UTF-8, a debug build stopped. The letter joins nothing now.
