# Game APIs: the design

This page is the design of `ztk::game`: one ensemble for 2D games on the desktop, the web, iOS, and Android. It is for review before code. The three games of the site (Skate Pond, Lamplighter, Tin Moon) are the evidence and the acceptance test. The code comes in the stages of section 10.

## 1. Goal and non-goals

- Goal: a script writes a 2D game with a fixed-step loop, input as actions, a GPU sprite layer, tile maps, collision helpers, 2D rigid-body physics, sound, saves, and a screen that fits each device. The same script runs on each platform.
- The API reads as Tk: one ensemble, options with dashes, `configure` and `cget` on handles, `-command` callbacks that append a dict, lists and dicts that a person writes by hand, and Tcl errors with an errorCode.
- Non-goals: 3D, soft bodies, fluids, cloth, a scene editor, a general engine with its own asset pipeline, and network play.

## 2. Evidence

Each game has a copy of the same helpers. `docs/toys/native/toyhost.tcl` (327 lines) and `docs/site/toys.js` (441 lines) are the two private hosts.

| What each game does by hand today | Where | The API that replaces it |
|---|---|---|
| `proc tick {} {after 16 tick; ...}`, one step for each timer, with no fixed step and no catch-up | `tick` in each game | `game loop -update -draw -rate` (3a) |
| `toy_input NAME STATE`, a key map, a count of holders of each button, a d-pad of touch canvases | toyhost `key`, `press`, `finger`, `pad`; toys.js keys and Gamepad API | `game action`, `game pressed/held/released` (3b) |
| Taps on the thirds of the screen, swipes, and a drag of 110 pixels for the burner | Skate Pond `pickTap`, Tin Moon `ptrMove`, `tap` | `-touch left-third|swipe-up|drag-y` regions (3b) |
| The largest `wm attributes . -zoom` inside `tk insets`, a margin for buttons, a fit after each `<<Insets>>` and `<Configure>` | toyhost `fit`, `place`, `later` | `game view -size -fit` (3g) |
| A pause on Escape, on a tab in the background, and on the mark "II" | toys.js `visibilitychange`; Tin Moon `pause` | automatic pause, `game pause` (3a) |
| `toy(save)` as a string, written to `toy.save` of `tk appdata` or to `localStorage`, read back in `catch` | toyhost `save`; toys.js `get`, `set`; `toy_restore` | `game save/load` (3f) |
| Sound only on the web: names in `toy(sfx)` and `toy(music)`, synthesized with Web Audio | toys.js, toysound.js | `game sound` on `ztcl::audio` (3e) |
| Particles as a list `{x y vx vy life color}` moved and redrawn in `draw` | `burst` in each game | `game emit` (3c) |
| Screen shake from `rand()`, turned off by `toy(calm)` | `draw` in each game | `game camera -shake`, reduced motion (3c) |
| A camera through `xview moveto` and `move` on tags for parallax | Tin Moon `draw`, Lamplighter `draw` | `game camera`, layers with `-parallax` (3c) |
| Levels as lists of strings, drawn item by item | Skate Pond `pond`, Lamplighter `street` | `game tilemap` (3c) |
| Floors, walls, and the ground checked with `abs` and box tests | Lamplighter `floors`, Tin Moon `groundY` | `game hit`, `game query` (3d) |
| A seeded generator of its own (`gen::rnd`), next to `rand()` for effects | `gen::` in each game | `game random -seed` (3a) |

## 3. The surface

### 3a. The loop

- `game loop -update SCRIPT -draw SCRIPT -rate 60 ?-budget CU? ?-maxsteps 5?` starts the loop of the view. `-update` runs at a fixed step of `1/rate` s and appends the step in seconds. `-draw` runs once for each frame of the display and appends the interpolation factor (0 to 1). A sprite interpolates its own position, so most games need no `-draw`.
- The loop runs from the frame clock of the backend. It uses no `after` timer. When a frame comes late, the loop runs up to `-maxsteps` steps, drops the rest, and counts them in `game info`.
- `game pause`, `game resume`, `game time` (the steps since the start). A hidden window, a tab in the background, or an app in the background pauses the loop and gives `<<GamePause>>`; the return gives `<<GameResume>>` and stays paused until the script resumes.
- `game random ?MIN MAX?` and `game random -seed N`: one generator for the game, with the same numbers on each platform. With a seed and recorded input, a run is the same on each platform (3i).

### 3b. Input as actions

- `game action jump -keys {space Up} -touch tap|swipe-up|REGION -pad a` names an action. REGION is `{x0 y0 x1 y1}` in logical pixels of the view, or `left-half`, `right-half`, `left-third`, `right-third`, `middle-third`.
- `game pressed jump`, `game held jump`, and `game released jump` read the state of the current step. A key, a finger, and a button on the same action give one press.
- `game axis move -keys {Left Right} -pad left-x -tilt x -drag x` gives a number from -1 to 1. `-tilt` reads `ztcl::motion` and needs the capability `sensors`.
- `game pointers` gives a list of dicts `{id x y state}` in view pixels. Text input stays with the Tk widgets.
- `game pad list` and `<<PadAdded>>`, `<<PadRemoved>>`. The names follow the standard layout of the Gamepad API of the web: `a b x y l1 r1 l2 r2 select start dpad-up ... left-x left-y right-x right-y`.

| Platform | Controller API | To verify |
|---|---|---|
| macOS, iOS | GameController framework (`GCController`, extended gamepad profile) | the profile of each common pad |
| Android | `InputDevice` with `SOURCE_GAMEPAD`, `KeyEvent` and `MotionEvent` axes through `NativeActivity` | axis numbers of common pads |
| Windows | XInput for pads of the XInput type; GameInput or raw HID for others | GameInput on each supported version |
| Linux | evdev through `/dev/input/event*`, no third-party library | read access of the seat for a user |
| Web | Gamepad API, standard mapping | mapping of pads with no standard mapping |

### 3c. The sprite layer

Decision: a widget `game view`. A canvas mode is the other choice. A canvas item is a node of the scene with its own tags and options, and the canvas rebuilds its quads from the items. A sprite layer keeps an instance buffer on the GPU and changes only the instances that moved. A widget also gives the loop, the fit, and the pause one owner.

- `game view .v -size {320 180} -fit letterbox -background COLOR` makes the widget. Tk widgets placed over it are the HUD: `place .score -in .v`. Each other widget works beside it.
- `game sheet NAME -file|-image PHOTO -grid {W H} ?-frames {NAME {x y w h} ...}?` makes an atlas from a photo, a PNG, or an SVG image of ztk. `game image` is the short form for one frame.
- `game sprite create -sheet -frame -x -y -scale -rotate -alpha -z -flip x|y|xy -layer -anim {frames {0 1 2} fps 8 loop 1}` gives `sprite1`; `configure`, `cget`, `move`, `delete`, `info`.
- `game layer NAME -z -parallax {px py}` orders sprites. Inside a layer, `-z` and then the order of creation give the draw order.
- `game tilemap NAME -sheet -tile {16 16} -layers {ground {"####" "#..#"}} -legend {# 0 . {}}` makes a map from lists of strings, as the levels of the site are today. `-file map.json` reads the JSON map format of a common open-source tile editor (to verify: the license of its spec). `game tile NAME X Y ?VALUE?` reads and writes a tile.
- `game camera -x -y -zoom -follow SPRITE -bounds {x0 y0 x1 y1} -shake N`. The shake is 0 under reduced motion (`ztk::animate reduce`).
- `game text` and `game rect|circle|line` are sprites with no sheet. `game emit -x -y -count -speed -angle -life -color -gravity` makes particles that live and fade on the render thread.
- Batching: one draw call for each pair of atlas and layer, with an instance buffer of position, frame, scale, angle, alpha, and color.
- Pixel art: `-filter nearest` is the default, and `-fit integer` scales by whole numbers only.

### 3d. Collision helpers

- `game hit A B` for two sprites or shapes: boxes (AABB), circles, and points. `game hit A -tilemap NAME -solid {#}` tests against tiles.
- `game query box|circle|point ... ?-mask M?` gives the sprites in an area. `game sweep A -dx -dy -tilemap NAME` gives the first contact on a move: `{t 0.42 normal {0 -1} tile {5 9}}`.
- Each sprite has `-group` and `-mask` (bit sets). The helpers find contacts and move no sprite. Section 4 has the solver.

### 3e to 3i. Sound, saves, screen, haptics, debug

- Sound: `game sound load NAME ...` and `game sound play NAME` are aliases of `ztcl::audio load` and `play`. A play from `-update` gets `-at FRAME` for the audio frame of that step. `game music NAME -loop 1` plays a pattern or a file. A pause mutes the game voices. It needs the capability `audio`.
- Saves: `game save NAME DICT` and `game load NAME ?DEFAULT?`. The store is a folder of `tk appdata` on a native platform and `localStorage` on the web. The write is atomic: a temporary file, then a rename. Each save has a version key, and `game load` merges the saved dict over DEFAULT. `game scores NAME ?SCORE?` keeps the 10 best.
- Screen: `-size` is the logical size of the game. `-fit letterbox|fill|integer` maps it into the view inside `tk insets`. `game view .v -orientation landscape|portrait|any` sets `wm attributes . -orientation`. `-fullscreen 1` uses `wm attributes . -fullscreen`. The view renders at device pixels on HiDPI screens.
- Haptics: `game rumble ?-pad N? -strength 0.5 -ms 120` and `game haptic light|medium|heavy` go to `ztcl::device` on a phone and to the pad motor where the platform API has one. It needs the capability `device`.
- Debug: `game debug -stats 1` draws the numbers of `ZTK_FRAME_STATS` over the view. `-hitboxes 1` draws boxes, shapes, and contacts. `game step` runs one step while paused. `game record FILE` and `game replay FILE` keep the actions of each step. A headless run (`ztk --headless game.tcl --frames N --hash`) gives a hash of the game state and of the scene for each step, for `ztk test`.

## 4. Physics

Own code in Zig, with no dependency, written from published algorithms. `docs/references/physics.md` lists each source by title and year before the first commit, and no code is copied.

- Bodies: `static`, `kinematic`, `dynamic`. Shapes: `{circle R}`, `{box W H}`, `{poly x y ...}` (convex, 8 vertices or fewer), and `{compound SHAPE ...}`. Material: `-density`, `-friction`, `-restitution`. The world has `-gravity` and each body `-damping` and `-angulardamping`.
- Broad phase: sweep and prune on the x axis with an insertion sort. Most bodies move little in one step, so the sort is near linear. It needs no cell size, and its order of pairs is fixed.
- Narrow phase: closed forms for circles; the separating axis test and edge clipping for polygons. Each pair keeps a contact manifold of up to 2 points with feature ids, for warm starting.
- Solver: sequential impulses with fixed counts: 8 velocity iterations and 3 position iterations by default (`-iterations {8 3}`).
- Joints: `pin` (revolute, with optional limits and a motor), `distance`, `spring`, `weld`. Sensors: a shape with `-sensor 1` gives contacts and no response.
- Queries: `game ray X0 Y0 X1 Y1 ?-mask M?` and `game query` on shapes. Sleeping: a body at rest for 0.5 s sleeps, and a contact or a call wakes it. `-bullet 1` adds a swept test for a fast body.
- The physics step is the step of `game loop`, before `-update`.
- Determinism: the same seed and the same input give bit-equal state on each platform. The code uses f32 with `@setFloatMode(.strict)`, no FMA contraction, a fixed order of pairs and of operations, and its own `sin`, `cos`, and `atan2`, because the host libraries can differ. A golden test hashes the state of each step of a fixed scene on each CI platform, as the offline render of the audio engine does.
- Limits: `-maxbodies 2048`, `-maxcontacts 8192`, and the fixed iterations. Each step counts compute units, and the bodies and contacts count in the memory limit.

```text
game world configure -gravity {0 980} -iterations {8 3}
game body create -shape {box 32 32} -type dynamic -x -y -angle -density -friction -restitution -group -mask   -> body1
game body configure|cget|delete BODY ...      game body apply BODY -impulse {x y} ?-at {x y}?   (also -force, -torque)
game joint create pin|distance|spring|weld A B -at {x y} ?OPTION VALUE ...?   -> joint1
game contact -command SCRIPT   ;# appends {event begin|end a body1 b body2 normal {nx ny} impulse J}
game sprite configure $s -body body1   ;# the sprite follows the body
```

## 5. A complete game

Catch the falling stars. A missed star ends the run.

```tcl
interp alias {} game {} ztk::game
game view .v -size {320 180} -fit integer -background #101820
pack .v -fill both -expand 1
label .score -text 0 -fg white -bg #101820
place .score -in .v -x 8 -y 8
game sheet art -file art.png -grid {16 16}
game action start -keys {Return space} -touch tap -pad start
game axis move -keys {Left Right} -pad left-x -tilt x -drag x
game sound load pick -wave square -freq 880 -length 60 -decay 50
set best [dict get [game load catch {best 0}] best]
set player [game sprite create -sheet art -frame 0 -x 160 -y 164 -anim {frames {0 1 2 1} fps 8}]
set stars {}; set score 0; set over 0
proc update {dt} {
    global player stars score over best
    if {$over} {
        if {[game pressed start]} { foreach s $stars { game sprite delete $s }; set stars {}; set score 0; set over 0 }
        return
    }
    set x [expr {[game sprite cget $player -x] + [game axis move] * 140 * $dt}]
    game sprite configure $player -x [expr {max(8, min(312, $x))}]
    if {[game random] < 0.03} {
        lappend stars [game sprite create -sheet art -frame 4 -x [game random 8 312] -y -8]
    }
    set keep {}
    foreach s $stars {
        game sprite move $s 0 [expr {90 * $dt}]
        if {[game hit $s $player]} {
            .score configure -text [incr score]
            game sound play pick
            game emit -x [game sprite cget $s -x] -y 160 -count 12 -color #ffe27a -life 0.4
            game sprite delete $s
        } elseif {[game sprite cget $s -y] > 188} {
            set over 1; game camera -shake 6
            if {$score > $best} { set best $score; game save catch [dict create best $best] }
            .score configure -text "$score  best $best  (tap)"
        } else { lappend keep $s }
    }
    set stars $keep
}
game loop -update update -rate 60
```

## 6. Performance, limits, and the sandbox

- These numbers are goals. No run measured them yet: 10,000 sprites at 60 fps with Vulkan, Metal, D3D12, and WebGPU on a desktop GPU; 5,000 with WebGL 2; 3,000 on a phone; 1,000 with the CPU renderer; 500 dynamic bodies at 60 steps a second. `bench/game-sprites.tcl` and `bench/game-bodies.tcl` measure them with `ZTK_FRAME_STATS=1`, and the result gives the p95 frame time with the command and the machine class.
- Each step of `-update` has `-budget` compute units. A step over its budget stops the loop with the errorCode `ZTK GAME BUDGET` through `bgerror`, and the host stays live. `-maxsteps` bounds the work of one frame.
- Atlases, sprites, maps, particles, and bodies count in the memory limit of the interpreter.
- The game API needs no new capability. Sound needs `audio`, tilt needs `sensors`, and haptics need `device`, as today. A game with none of them runs with no sound, tilt, or haptics, and `game info` says so.

## 7. Platforms

| Feature | Desktop | Web | iOS | Android |
|---|---|---|---|---|
| Loop on the frame clock, auto pause | yes | yes (`requestAnimationFrame`, `visibilitychange`) | yes | yes |
| Keys, touch regions, pointers | yes | yes | yes | yes |
| Controllers | section 3b | Gamepad API | GameController | `InputDevice` |
| Sprite layer | Vulkan, Metal, D3D12, CPU | WebGPU, WebGL 2, CPU | Metal | Vulkan, CPU |
| Sound | `ztcl::audio` host of the `ztcl` program | to verify: a Web Audio host of `ztcl::audio` | `ztcl::audio` | `ztcl::audio` |
| Saves | `tk appdata` | `localStorage` | `tk appdata` | `tk appdata` |
| Tilt | none | to verify: device orientation events | CoreMotion | sensors of `ztcl::motion` |
| Haptics, rumble | pad only | Gamepad vibration (to verify) | `ztcl::device`, pad | `ztcl::device`, pad |

## 8. The wasm side

A Rust or Go game reaches the API through `tk.call` of the `tk` interface today. Stage 5 adds typed calls to `tk.wit`: `game_sprite_create`, `game_sprite_set` (x, y, frame, angle as one call), `game_pressed`, `game_axis`, `game_body_create`, `game_body_apply`, and an export `game_update(dt)` that the loop calls in the place of a script. A sprite handle is an `i32`, as a canvas item handle is.

## 9. Migration

- Each game of the site moves to the API in the stage that names it. When the three moved, `toyhost.tcl` goes away, and `toys.js` keeps only the frame of the page. This is the acceptance test of the design.
- The "Learn with games" pages lose the parts on the hand-written loop, the key map, the fit, and the save string, and link to the page of `ztk::game`.

## 10. Stages

1. Loop, actions, `-fit`, auto pause, `game random`, saves. Result: Skate Pond runs on the API with no toyhost, and its tests in `tests/toys.sh` pass.
2. Sprite layer, sheets, tile maps, camera, collision helpers. Result: Lamplighter runs on the API with sprites and a tile map, and the sprite bench gives its numbers.
3. Controllers, sound, particles, haptics, record and replay. Result: Tin Moon runs on the API, the three games share no private helper, and a replay test passes on each platform.
4. Physics. Result: a sample of stacked boxes and a marble run, and the golden hash of the state of each step is equal on each CI platform.
5. Wasm typed calls, the user pages, and a new sample game in Rust. Result: the sample runs in a browser and as a native app.

## 11. Open questions

1. A widget or a canvas mode for the sprite layer? Recommended: the widget `game view` (3c).
2. The name: `ztk::game` or `game` in the global namespace? Recommended: `ztk::game`, with `interp alias` in the examples.
3. f32 with strict float rules or fixed point for physics? Recommended: f32 with strict mode, no FMA, and own transcendental functions. Fixed point needs a range per game and more code. The golden hash proves f32 on each platform, and stage 4 falls back to fixed point if it fails.
4. Does `game save` need the capability `file`? Recommended: no. It writes only to its own folder of `tk appdata`, with names of `[a-z0-9_-]`, and a cap of 1 MB.
5. Pause on focus loss on the desktop, or only on a hidden window? Recommended: only on a hidden window, with `-pauseonblur 1` as an option.
6. Particles on the render thread or in the script step? Recommended: the render thread, with a seed from `game random`, so a replay gives the same particles.
7. Which tile map file format, if any, in stage 2? Recommended: lists of strings first, and the JSON format after its license check.
8. Should the sound of the site games stay synthesized? Recommended: yes, through `-wave` sounds of `ztcl::audio`, so no sample files go in the repository.
