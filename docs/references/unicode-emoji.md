# Unicode emoji data

The emoji picker of the on-screen keyboard (`src/osk/emoji.zig`, ztk#2430) gets its emoji from the file `emoji-test.txt` of Unicode Technical Standard #51, Unicode Emoji, version 17.0.

`assets/unicode/emoji-test.txt` is the file of the Unicode Consortium with no change: `unicodetools/data/emoji/17.0/emoji-test.txt` of the repository `unicode-org/unicodetools` on GitHub, the same file as https://unicode.org/Public/emoji/17.0/emoji-test.txt. It has the Unicode License v3, a copy in `licenses/unicode-license.txt`.

| File | SHA-256 |
|---|---|
| `emoji-test.txt` | `1d8a944f88d7952f7ef7c5167fef3c67995bcae24543949710231b03a201acda` |

At build time, `tools/emoji-gen` reads the file and writes the table of the picker. It uses:

- the groups, in their order, with no group `Component`;
- the fully-qualified emoji of each group, in the order of the file, which UTS #51 gives as the order of a keyboard;
- the CLDR short name in the comment of each line, for the search;
- the lines with a skin tone modifier (U+1F3FB to U+1F3FF), as the five tones of their base emoji.

ztk has no code from another project for this. The search matches each word of the field with the start of a word of the name, with no case.
