# The pixels of a PDF page

`tools/pdf-pixels.tcl` draws each page of a set of PDF files with `ztk::draw pdfpage` and `ztk::draw render`, and with `pdftoppm` of Poppler, and prints the share of the pixels whose largest channel difference is more than 32 of 255 (ztk#1756). With no file it makes its set with `ztcl::pdf create`: paths and a clip, text at 6, 9, 12, and 24 points in Liberation Sans, text turned 30 degrees, an image of 8 by 4 texels, an axial and a radial shading, a group with an opacity of 0.5, and a page of text at 9 points.

```sh
zig-out/bin/ztk --headless --allow file,exec,package,channels,env tools/pdf-pixels.tcl
```

Measured on 2026-12-14 on Linux x86_64, a 4-core Xeon at 2.3 GHz (a debug build, pdftoppm 24.02.0):

| File | DPI | Pixels over 32 | Mean difference |
|---|---|---|---|
| paths | 72 | 0.93% | 1.63 |
| paths | 144 | 0.03% | 0.41 |
| text | 72 | 1.26% | 1.03 |
| text | 144 | 1.27% | 1.22 |
| turned | 72 | 1.03% | 0.96 |
| turned | 144 | 0.69% | 0.80 |
| image | 72 | 1.08% | 1.45 |
| image | 144 | 0.33% | 0.52 |
| shading | 72 | 0.00% | 1.11 |
| shading | 144 | 0.00% | 0.95 |
| group | 72 | 0.00% | 0.99 |
| group | 144 | 0.00% | 0.96 |
| page-of-text | 72 | 0.00% | 1.01 |
| page-of-text | 144 | 3.67% | 3.06 |

The differences are at the edges of shapes and glyphs: ztk puts a level glyph on a quarter pixel from the glyph atlas, and both programs anti-alias in their own way. The image page has hard texel edges in both, because ztk draws an image at 2 or more pixels for each texel with no filter. The display list of ztcl does not give `/Interpolate` yet.
