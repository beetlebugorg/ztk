// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The fragment shader of the solid pipeline: the premultiplied color of
// the quad (solid.vert). The blend is as in quad.frag.
#version 450

layout(location = 0) flat in vec4 f_color;
layout(location = 0) out vec4 out_color;

void main() {
    out_color = f_color;
}
