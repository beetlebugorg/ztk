# Unihan pinyin data

The pinyin input method of the on-screen keyboard (`src/osk/pinyin.zig`, ztk#2431) gets its characters and their readings from the Unihan database of the Unicode Character Database, version 18.0.0.

`src/osk/data/pinyin.txt` comes from the files of `Unihan.zip` (https://www.unicode.org/Public/UCD/latest/ucd/Unihan.zip). The data has the Unicode License v3, a copy in `licenses/unicode-license.txt`.

| File | SHA-256 |
|---|---|
| `Unihan.zip` | `4c93ea9c1f636451729a840978f1667a53886af37ba854fdcce109721c63d43e` |

`tools/unihan-pinyin.tcl` reads two fields and writes the table:

- `kTGH`: the place of a character in the Table of General Standard Chinese Characters of 2013. The table keeps the 3500 characters of its level 1, the common characters, in the order of that list.
- `kMandarin`: the usual reading of a character in pinyin. The table keeps it with no tone mark, and with `v` for `ü`, as the keys type it.

Unihan has no count of the use of each character. The tool has a list by hand of about 500 of the commonest characters, the most common first: they come first in their syllable, so `shi` gives 是 first and `de` gives 的. The others of a syllable keep the order of the list of 2013, by stroke count.
