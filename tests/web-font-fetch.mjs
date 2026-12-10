// Checks that fontBytes of web/ztk.js tries a font fetch that fails in
// the network two more times (ztk#845): a server that closes the first
// connections with no answer, as a full queue on macOS does. A third
// failure is an error, and an HTTP error is not tried again.
//
//   node tests/web-font-fetch.mjs
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import http from "node:http";
import { fontBytes } from "../web/ztk.js";

let failed = 0;
const check = (ok, what) => { console.log(`${ok ? "ok" : "FAIL"}: ${what}`); if (!ok) failed++; };

// A server that drops the first `drop` requests of each path, and gives
// a 404 for /missing.
const seen = new Map();
const server = http.createServer((req, res) => {
  const n = seen.get(req.url) ?? 0;
  seen.set(req.url, n + 1);
  const drop = Number(new URL(req.url, "http://x").searchParams.get("drop"));
  if (n < drop) { req.socket.destroy(); return; }
  if (req.url.startsWith("/missing")) { res.writeHead(404); res.end(); return; }
  res.end(Buffer.from([1, 2, 3]));
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const base = `http://127.0.0.1:${server.address().port}`;

const two = await fontBytes(`${base}/font.ttf?drop=2`).catch((e) => e);
check(two instanceof Uint8Array && two.length === 3 && seen.get("/font.ttf?drop=2") === 3, "two dropped connections, then the bytes on the third try");
const three = await fontBytes(`${base}/font.ttf?drop=3`).catch((e) => e);
check(three instanceof Error && seen.get("/font.ttf?drop=3") === 3, "three dropped connections give an error");
const again = await fontBytes(`${base}/font.ttf?drop=3`).catch((e) => e);
check(again instanceof Uint8Array && seen.get("/font.ttf?drop=3") === 4, "a failed fetch is not kept: the next call fetches again");
const missing = await fontBytes(`${base}/missing?drop=0`).catch((e) => e);
check(missing instanceof Error && /404/.test(missing.message) && seen.get("/missing?drop=0") === 1, "an HTTP error is not tried again");

server.close();
process.exit(failed ? 1 : 0);
