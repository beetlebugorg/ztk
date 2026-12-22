# Contributor docs

These files are the plan, the task lists, the reviews, and the reports of ztk. The docs site does not publish them. The user docs are in [docs/](../) and on https://beetlebug.org/ztk/.

| File | What it has |
|---|---|
| [plan.md](plan.md) | The goal, the architecture, the decisions, the performance targets, the verification strategy, and the stages. |
| [architecture.md](architecture.md) | The module map of `src/` by area, the target layout by folder, the rules of the layers, file sizes, names, and the folder of a new feature (#304). |
| [generated.md](generated.md) | The files that the build, the docs build, or the release makes, which are not in git, and the files that stay in git with the reason for each (ztk#2327). |
| [api-style.md](api-style.md) | The one scheme of the names, verbs, arguments, values, errors, and handles of the native API, the breaks of today, and the check in `zig build bindings`. |
| [api-layers.md](api-layers.md) | The part of ztk of the audit and the plan of the API layers of ztcl: comptime wrappers over typed functions, with no Tcl words in the native API. |
| [tasks/](tasks/README.md) | The 22 tasks of Stage 1, the first demo. |
| [stage1-report.md](stage1-report.md), [stage1-limits.md](stage1-limits.md) | The test counts, the reviews, the measures, and the limits of Stage 1. |
| [stage2-tasks/](stage2-tasks/README.md) | The tasks of the widget stage. |
| [stage2-limits.md](stage2-limits.md) | What each widget of the widget stage lacks, with the bench results. |
| [review.md](review.md) | The checklist of a reviewer. |
| [image-write-check.md](image-write-check.md) | The steps that check `ztk image write` on a real machine with a spare USB stick, and the table of the results (#2446). No person has done them yet. |
| [security-plan.md](security-plan.md) | The recurring security review plan for the site, web build, dependencies, workflows, and releases. |
| [perf-review.md](perf-review.md) | A performance review: the slow paths, with a measure and a proposed change for each one. |
| [tk-size.md](tk-size.md) | The measured size of Tk. |
| [release.md](release.md), [npm.md](npm.md) | The release process and the npm package. |
| [windows.md](windows.md) | The plan of the Windows backend and the platform interface that it shares with macOS. |
| [android.md](android.md), [ios.md](ios.md) | The state, the tests, the measures, and the check list for a device of the Android and iOS backends. |
| [android-first-class.md](android-first-class.md) | The plan to make Android a first-class platform: what first-class means, the state, the changes of Android 16, and the work in six phases. |
| [android-selection.md](android-selection.md) | The native menubutton, option menu, combobox, and spinbox of Android (ztk#720): how they draw today, the native parts, `postList`, the styles shared with iOS, the fallbacks, and the PRs. |
| [native-apis.md](native-apis.md) | The survey of the native services of each platform for apps (#730): games, purchases, sign-in, sharing, sensors, media, cloud, and the desktop, with the form, the command, the capability, the reach from Objective-C, and the priority of each. |
| [wasm-apps.md](wasm-apps.md) | The runs behind the page of apps in Rust, Go, C, or JavaScript. |
| [widget-pages.md](widget-pages.md) | The shape of a widget page: the fixed size of its screenshot and its live snippet. |
| [widget-reference.md](widget-reference.md) | The reference page of each widget: the bindings, the states, and the pictures of each option, drawn at each build of the site. |
| [canvas-scene.md](canvas-scene.md) | The design of the canvas as the drawing of a vector app (#808): the state today, layers, groups, transforms, paths, paint, the view, snapping, the export, and the plan of tickets. |
| [tk-child-interp.md](tk-child-interp.md) | The plan of Tk in a child interpreter: where the state of an app lives, the hub of the apps of a process, one event loop for all, embedding between apps, safe Tk, and the order of the PRs. |
| [menus.md](menus.md) | The design of the menus: the native menus of macOS and Windows, and the drawn menus of Linux and the web. |
| [platform-features.md](platform-features.md) | The plan of the platform features in ztk and in ztcl: the rules of the namespaces and of `ztk::has`, the features by priority, and the platform interface for them. |
| [native-look.md](native-look.md) | The plan of a native look and feel on each platform (ztk#154): the native themes, the text of the system, the window chrome, the behavior, accessibility, and the pixel tests against native reference apps. |
| [ios-first-class.md](ios-first-class.md) | The plan to make iOS a first-class platform of ztk: what "first-class" means, the state, the changes of iOS 27, the APIs that need Swift, and the work in six phases. |
| [native-mobile-ui.md](native-mobile-ui.md) | The design of the native views of iOS and Android (`ztk::ios`, `ztk::android`): the object model, threads, lists, lifetime, the developer path of one app on five platforms, the outliner as the example, and the documentation plan. |
| [mobile-widgets.md](mobile-widgets.md) | The plan of the widgets of Tk on a phone (Q265): the look and the behavior of each widget by touch, what changes on a phone and a tablet, the five biggest gaps, and the names `ztk::mobile::ios` and `ztk::mobile::android` of the native views. |

The user page [Differences from Tk](../differences.md) has the short form of the limits.

## The status of Stage 1

Stage 1 is built. Four independent reviews said "do not merge" or "not yet". The fixes for the fourth review are in this code, and no review has checked them. Stage 1 has `frame`, `label`, `button`, `entry`, `grid`, `bind`, `event generate`, `focus`, `wm`, and `winfo` for `.`, a CSS subset with a modern theme, a font engine with no library, a CPU renderer, a Vulkan renderer (offscreen, checked against the CPU renderer on two GPUs), a render thread, and three backends: headless, Wayland (CPU renderer into shared memory), and direct (framebuffer and evdev). `examples/demo.tcl` runs in ztk and in `wish` 8.6.16. [The report](stage1-report.md) has the test counts.

What does not work: the Vulkan swapchain on a window and on a display, a window on the live desktop (not tried), the direct backend on a real device (not tried, and `--direct` needs the flag `--direct-unsafe-test-device`, because ztk does not own the VT), the other widgets and commands of Tk, and two rules of the `grid` solver (the oracle shows 11 differences in 600 random layouts). The unit tests run on Linux and Windows. The headless program compiles for macOS and Windows, and no run on these systems has checked it. [The report](stage1-report.md) has the numbers, and [the limits](stage1-limits.md) list what each widget lacks.

- [The plan](plan.md) has the goal, the architecture, the decisions, the performance targets, the verification strategy, and the stages.
- [The Stage 1 tasks](tasks/README.md) are the 22 small tasks of the first demo.
- [The widget stage](stage2-tasks/README.md) adds every widget of Tk 8.6. Done so far: `pack`, `place`, animation (`transition`, `@keyframes`, `ztk::animate`), `checkbutton`, `radiobutton`, `toplevel`, `labelframe`, `message`, `grab`, `ztk::tooltip`, and `scale`. [The limits](stage2-limits.md) list what these lack.
- [The review checklist](review.md) is what a reviewer checks for each task.
- [The size of Tk](tk-size.md) has the measured size of the job.
- [The docs site on Flight Manual](fm-site.md) has the files of the site, its build, and its compare with the old Python build.

Run it: `zig build`, then `zig-out/bin/ztk --headless examples/demo.tcl`, or `zig-out/bin/ztk examples/demo.tcl` in a Wayland session. On Linux the default build needs `glslc` for the shaders of the Vulkan renderer. The Wayland backend links no library. On macOS and Windows the default build has the headless backend only.

## The goal of the plan

A script that runs in `wish` 8.6 runs in ztk with no change. The test files of Tk 8.6.16 measure that.

- The default look is a modern theme from a stylesheet, with one more stylesheet for each platform. A classic theme has the sizes and the colors of Tk.
- A GPU draws each frame. The target is 60 frames in each second.
- ztk runs on Linux, macOS, Windows, and the web. On a Linux device with no display server, it draws directly on the display.
- ztk needs no library to install on any platform. It uses the interfaces of the platform, ztcl, and the Zig standard library, and it compiles in the decoders of JPEG and WebP (libjpeg-turbo and libwebp, the owner's decision of 2026-11-29).

## The size of the job

Measured on Tk 8.6.16 (2026-11-23):

| What | Count |
|---|---|
| Manual pages for script commands | 87 |
| Widget classes, classic and `ttk` | 18 and 18 |
| Options of these classes | 542 and 226 |
| Test files | 109 |
| Tests that a real `wish` counted | 10 221 |
| Source lines of Tk | 322 187 |

The plan estimates two and a quarter to three and a half years of work for one engineer, in nine stages after the plan. Stage 1 is the first demo: a Tcl script with `grid`, labels, buttons, and an entry in a styled window on Linux.

