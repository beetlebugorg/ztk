// The game-jumper example of docs/game-loop.md in C: a ball that jumps on
// a key or a tap, with the best count of jumps in a save.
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
// The top left corner of the ball; the program keeps it.
static double x = 150, y = 60, vy = 0;
static long jumps = 0, best = 0;

// The value of a key of a dict with no spaces in its values.
static void field(const char *dict, size_t n, const char *key, char *out, size_t size) {
    char copy[256];
    snprintf(copy, sizeof copy, "%.*s", (int)n, dict);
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
    bool pressed = false;
    char text[96];
    ztk_game_pressed(ui, "jump", &pressed);
    if (pressed) {
        vy = -260;
        jumps++;
    }
    vy += 700 * DT;
    x += 40 * DT;
    y += vy * DT;
    if (y + 20 > 170) {
        y = 150;
        vy = 0;
    }
    if (x > 320) {
        x -= 340;
        if (jumps > best) {
            best = jumps;
            snprintf(text, sizeof text, "best %ld", best);
            ztk_game_save(ui, "jumper", text);
        }
        jumps = 0;
    }
    snprintf(text, sizeof text, "%.17g %.17g %.17g %.17g", x, y, x + 20, y + 20);
    ztk_canvas_coords(ui, c, "ball", text);
    snprintf(text, sizeof text, "jumps %ld  best %ld", jumps, best);
    ztk_canvas_set_item(ui, c, "score", "-text", text);
}

static void draw(void *data, ztk_widget w) {
    const char *info;
    size_t n;
    if (ztk_game_info(ui, &info, &n) != ZTK_OK) return;
    char frames[32], text[64];
    field(info, n, "frames", frames, sizeof frames);
    snprintf(text, sizeof text, "frame %s", frames);
    ztk_canvas_set_item(ui, c, "frames", "-text", text);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root;
    const char *out;
    size_t len;
    ztk_widget_of(ui, ".", &root);
    ztk_canvas_create(ui, root, &(ztk_canvas_options){.set_width = true, .width = 320, .set_height = true, .height = 180,
        .background = "#101820", .set_highlightthickness = true, .highlightthickness = 0}, &c);
    ztk_pack(ui, c, &(ztk_pack_options){0});
    ztk_canvas_create_item(ui, c, "rectangle", "0 170 320 180", &(ztk_canvas_item_options){.fill = "#3b4456",
        .set_width = true, .width = 0}, &out, &len);
    ztk_canvas_create_item(ui, c, "oval", "150 60 170 80", &(ztk_canvas_item_options){.fill = "#ffe27a", .set_width = true,
        .width = 0, .tags = "ball"}, &out, &len);
    ztk_canvas_create_item(ui, c, "text", "8 8", &(ztk_canvas_item_options){.fill = "white", .tags = "score"}, &out, &len);
    ztk_canvas_set_item(ui, c, "score", "-anchor", "nw");
    ztk_canvas_create_item(ui, c, "text", "312 8", &(ztk_canvas_item_options){.fill = "#8a93a6", .tags = "frames"}, &out, &len);
    ztk_canvas_set_item(ui, c, "frames", "-anchor", "ne");
    ztk_game_action(ui, "jump", &(ztk_action_sources_options){.keys = "space Up", .touch = "tap"});
    ztk_game_view(ui, root, &(ztk_game_view_options){.fit = "letterbox"});
    char value[32];
    if (ztk_game_load(ui, "jumper", "best 0", &out, &len) == ZTK_OK) {
        field(out, len, "best", value, sizeof value);
        best = atol(value);
    }
    ztk_game_loop(ui, step, NULL, &(ztk_loop_options_options){.set_rate = true, .rate = 60});
    ztk_game_draw(ui, draw, NULL);
    Tk_MainLoop();
    return 0;
}
