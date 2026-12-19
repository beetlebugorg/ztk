#!/usr/bin/env node
// Puts the files of the npm package in zig-out/npm. Run `zig build wasm`
// first. The name of the package is in npm/package.json only.
//
//   node npm/build.mjs [--version 0.2.0] [--out dir]
//
// The version is the --version value, or the tag on HEAD with no "v",
// or the version in npm/package.json.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
const arg = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const out = path.resolve(arg("--out") ?? path.join(root, "zig-out/npm"));
const pkg = JSON.parse(fs.readFileSync(path.join(root, "npm/package.json"), "utf8"));

function tagVersion() {
  try {
    const tag = execFileSync("git", ["describe", "--tags", "--exact-match", "HEAD"], { cwd: root, stdio: ["ignore", "pipe", "ignore"] });
    return String(tag).trim().replace(/^v/, "");
  } catch {
    return undefined;
  }
}

const version = (arg("--version") ?? tagVersion() ?? pkg.version).replace(/^v/, "");
if (!/^\d+\.\d+\.\d+(-(alpha|beta|rc)(\.\d+)?)?$/.test(version)) {
  console.error(`error: the version "${version}" is not X.Y.Z, X.Y.Z-alpha[.N], X.Y.Z-beta[.N], or X.Y.Z-rc.N`);
  process.exit(1);
}
pkg.version = version;

// [file in the package, file in the repository]
const copies = [
  ["ztk.js", "web/ztk.js"],
  ["webgpu.js", "web/webgpu.js"],
  // "Download your app": a native binary of a script, made in the page.
  ["download.js", "web/download.js"],
  ["ztcl-build.js", "web/ztcl-build.js"],
  ["ztk.wasm", "zig-out/web/ztk.wasm"],
  // The DomHost of ztcl, for the grant dom of Interp (ztk#1404).
  ["ztcl.mjs", "zig-out/web/ztcl.mjs"],
  // The bridge of web:: and its Web IDL table, for the grants "web:GROUP",
  // such as "web:websocket".
  ["ztcl-web.mjs", "zig-out/web/ztcl-web.mjs"],
  ["webidl-table.mjs", "zig-out/web/webidl-table.mjs"],
  // The threads of the grant "thread" (ztk#2262).
  ["ztcl-thread-worker.mjs", "zig-out/web/ztcl-thread-worker.mjs"],
  ["ztcl-async.wasm", "zig-out/web/ztcl-async.wasm"],
  // The module has no font of its own: ztk.js fetches these (ztk#845).
  ["fonts/InterVariable.ttf", "assets/fonts/InterVariable.ttf"],
  ["fonts/JetBrainsMonoVariable.ttf", "assets/fonts/JetBrainsMonoVariable.ttf"],
  ["ztk.d.ts", "npm/ztk.d.ts"],
  ["NOTICE", "npm/NOTICE"],
  ["LICENSE", "LICENSE"],
  ["licenses/LICENSE-Inter.txt", "assets/fonts/LICENSE-Inter.txt"],
  ["licenses/LICENSE-JetBrainsMono.txt", "assets/fonts/LICENSE-JetBrainsMono.txt"],
];

// ztk.wasm has ztcl in it. Its license files come from the ztcl package
// that `zig build` puts in zig-pkg.
const pkgDir = path.join(root, "zig-pkg");
const ztcl = fs.existsSync(pkgDir) ? fs.readdirSync(pkgDir).find((d) => d.startsWith("ztcl-")) : undefined;
if (!ztcl || !fs.existsSync(path.join(pkgDir, ztcl, "LICENSE"))) {
  console.error("error: the ztcl package has no LICENSE in zig-pkg. Run zig build wasm.");
  process.exit(1);
}
copies.push(["licenses/ztcl/LICENSE", `zig-pkg/${ztcl}/LICENSE`]);
for (const f of fs.readdirSync(path.join(pkgDir, ztcl, "licenses"))) copies.push([`licenses/ztcl/${f}`, `zig-pkg/${ztcl}/licenses/${f}`]);

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(path.join(out, "licenses/ztcl"), { recursive: true });
fs.mkdirSync(path.join(out, "fonts"), { recursive: true });
for (const [to, from] of copies) {
  const src = path.join(root, from);
  if (!fs.existsSync(src)) {
    console.error(`error: ${from} is missing${from.endsWith(".wasm") ? ". Run zig build wasm." : ""}`);
    process.exit(1);
  }
  fs.copyFileSync(src, path.join(out, to));
}
const readme = fs.readFileSync(path.join(root, "npm/README.md"), "utf8");
fs.writeFileSync(path.join(out, "README.md"), readme.replaceAll("{{name}}", pkg.name).replaceAll("{{version}}", version));
fs.writeFileSync(path.join(out, "package.json"), JSON.stringify(pkg, null, 2) + "\n");
console.log(`${pkg.name}@${version} in ${path.relative(process.cwd(), out) || "."}`);
