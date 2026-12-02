// SPDX-License-Identifier: BSD-2-Clause
// Checks the order of the renderers of "auto" in web/ztk.js for the user
// agents of each browser: Safari and the other WebKit browsers start with
// WebGL 2 (ztk issue 674), Chromium, Edge, and Firefox with WebGPU.
// Use: node tests/renderer-order.mjs
import { autoRenderers, renderers } from "../web/ztk.js";

const cases = [
  ["Safari on macOS", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15", "webgl2"],
  ["Safari on iOS", "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Mobile/15E148 Safari/604.1", "webgl2"],
  ["Chrome on iOS (WebKit)", "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/140.0 Mobile/15E148 Safari/604.1", "webgl2"],
  ["Chrome on macOS", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36", "webgpu"],
  ["Edge on Windows", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 Edg/140.0.0.0", "webgpu"],
  ["Chromium on Linux", "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chromium/140.0.0.0 Chrome/140.0.0.0 Safari/537.36", "webgpu"],
  ["Firefox", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:140.0) Gecko/20100101 Firefox/140.0", "webgpu"],
  ["no user agent (Node)", "", "webgpu"],
];
let fail = 0;
for (const [name, ua, first] of cases) {
  const order = autoRenderers(ua);
  const ok = order[0] === first && order.length === renderers.length && renderers.every((r) => order.includes(r));
  console.log(`${ok ? "ok" : "FAIL"}: ${name}: ${order.join(", ")}`);
  if (!ok) fail = 1;
}
process.exit(fail);
