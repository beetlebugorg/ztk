// The game-frames example of docs/game-loop.md in C: one ball moves in
// each step of the game, the other in each frame of the display.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

// The step of the game in seconds: the loop runs 60 steps in each second.
#define DT (1.0 / 60.0)

static ztk_ui *ui;
static ztk_widget c;
static ztk_var scale;
// The left edges of the two balls; the program keeps them.
static double step_x, frame_x;

static double wrap(double x) { return x > 320 ? x - 336 : x; }

static void place(const char *tag, double x, double y) {
    char coords[96];
    snprintf(coords, sizeof coords, "%.17g %.17g %.17g %.17g", x, y, x + 16, y + 16);
    ztk_canvas_coords(ui, c, tag, coords);
}

// The value of a key of the dict of `game info`.
static void field(const char *info, size_t n, const char *key, char *out, size_t size) {
    char copy[256];
    snprintf(copy, sizeof copy, "%.*s", (int)n, info);
    out[0] = 0;
    for (char *k = strtok(copy, " "); k; k = strtok(NULL, " ")) {
        char *v = strtok(NULL, " ");
        if (!v) return;
        if (strcmp(k, key) == 0) {
            snprintf(out, size, "%s", v);
            return;
        }
    }
}

static void step(void *data, ztk_widget w) {
    step_x = wrap(step_x + 60 * DT);
    place("step", step_x, 34);
}

static void draw(void *data, ztk_widget w) {
    frame_x = wrap(frame_x + 1);
    place("frame", frame_x, 76);
    const char *info;
    size_t n;
    if (ztk_game_info(ui, &info, &n) != ZTK_OK) return;
    char frames[32], time[32], dropped[32], text[128];
    field(info, n, "frames", frames, sizeof frames);
    field(info, n, "time", time, sizeof time);
    field(info, n, "dropped", dropped, sizeof dropped);
    snprintf(text, sizeof text, "frame %s  step %s  dropped %s", frames, time, dropped);
    ztk_canvas_set_item(ui, c, "hud", "-text", text);
}

static void speed(void *data, ztk_widget w) {
    const char *s;
    size_t n;
    if (ztk_var_get(ui, scale, &s, &n) != ZTK_OK) return;
    char value[32];
    snprintf(value, sizeof value, "%.*s", (int)n, s);
    ztk_game_set_scale(ui, atof(value));
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, bar, r;
    const char *out;
    size_t len;
    ztk_widget_of(ui, ".", &root);
    ztk_canvas_create(ui, root, &(ztk_canvas_options){.set_width = true, .width = 320, .set_height = true, .height = 120,
        .background = "#101820", .set_highlightthickness = true, .highlightthickness = 0}, &c);
    ztk_pack(ui, c, &(ztk_pack_options){0});
    ztk_canvas_create_item(ui, c, "oval", "0 34 16 50", &(ztk_canvas_item_options){.fill = "#ffe27a", .set_width = true,
        .width = 0, .tags = "step"}, &out, &len);
    ztk_canvas_create_item(ui, c, "oval", "0 76 16 92", &(ztk_canvas_item_options){.fill = "#7ad7ff", .set_width = true,
        .width = 0, .tags = "frame"}, &out, &len);
    ztk_canvas_create_item(ui, c, "text", "8 8", &(ztk_canvas_item_options){.fill = "white", .tags = "hud"}, &out, &len);
    ztk_canvas_set_item(ui, c, "hud", "-anchor", "nw");
    ztk_ttk_frame_create(ui, root, &(ztk_ttk_frame_options){.padding = "6"}, &bar);
    ztk_pack(ui, bar, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_X});
    ztk_var_new(ui, "1", &scale);
    const char *speeds[][2] = {{"0", "Stop"}, {"0.5", "Half"}, {"1", "Normal"}, {"2", "Twice"}};
    for (int i = 0; i < 4; i++) {
        ztk_ttk_radiobutton_create(ui, bar, &(ztk_ttk_radiobutton_options){.text = speeds[i][1], .variable = scale,
            .value = speeds[i][0], .command = speed}, &r);
        ztk_pack(ui, r, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_padx = true, .padx = 4});
    }
    ztk_game_loop(ui, step, NULL, &(ztk_loop_options_options){.set_rate = true, .rate = 60});
    ztk_game_draw(ui, draw, NULL);
    Tk_MainLoop();
    return 0;
}
