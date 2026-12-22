<!-- area: Core -->
- **Fonts with CFF outlines** (ztk#1035): ztk now draws the `.otf` files and the `.ttc` collections that have cubic outlines, such as Noto Sans CJK and Source Han Sans. An installed family of such files no longer selects Inter, `font load` and `@font-face` read them, and on Linux the Chinese, Japanese, and Korean letters that no other face has come from an installed CJK font.
