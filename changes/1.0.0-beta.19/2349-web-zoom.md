<!-- area: Web -->
- **Sharp windows in a small place.** The playground showed a window larger than its place with a CSS transform, which blended each line of one device pixel into pale rows, so thin borders faded. The new `zoom(s)` of `web/ztk.js` draws the window at the scale `s * devicePixelRatio`, and the playground uses it (ztk#2349).
