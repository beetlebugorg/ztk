// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The downloads of the mascot page (docs/mascot.md): each card has an SVG
// file, a list of sizes, and a button that makes a PNG of that size in the
// browser. The page draws the SVG on a canvas of N by N pixels with a clear
// background and saves it as NAME-N.png, so the repository keeps only the
// SVG files.
for (const card of document.querySelectorAll(".mascot-card")) {
  const src = card.dataset.svg;
  const name = card.dataset.name;
  const size = card.querySelector("select");
  card.querySelector("button").addEventListener("click", async () => {
    const n = Number(size.value);
    const img = new Image();
    img.src = src;
    await img.decode();
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = n;
    canvas.getContext("2d").drawImage(img, 0, 0, n, n);
    const blob = await new Promise((r) => canvas.toBlob(r, "image/png"));
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = `${name}-${n}.png`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  });
}
