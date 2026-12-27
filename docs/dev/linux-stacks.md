# Linux desktop stacks

The tier 1 tests of ztk on Linux check ztk against the parts of a desktop that change from one distribution to the next: the compositor or X server, Mesa and its Vulkan driver, the loader of Vulkan, and the fonts. The tests do not test a whole system. Each stack is a small Linux guest of `ztcl::vm` with a headless server.

## The design

- **One guest for each stack.** `tools/stacks.tcl` starts each stack as a guest of [`ztcl::vm`](https://github.com/beetlebugorg/ztcl/blob/main/docs/modules/vm.md): the KVM monitor of ztcl on Linux. The host side uses only `ztcl::vm`, so the same tool can run later on macOS (Virtualization.framework, arm64 guests) and on Windows (the Windows Hypervisor Platform).
- **A root disk for each stack.** The root of a guest is a read-only ext4 file, made from the container image of the stack. The container tool (`docker` or `podman`) is the build step only: no test runs in a container.
- **The kernel.** One kernel for all stacks: Linux 6.12.10 with `tinyconfig` and the options of `tests/stacks/kernel/`. The base is the guest kernel of `ztcl::vm`. The additions are ext4, System V IPC, inotify, dma-bufs with udmabuf for lavapipe, and the virtual DRM devices vgem and vkms. A container builds it, so the host needs no compiler.
- **The agent.** The guest agent of `ztcl::vm` (`tools/vm-guest/agent.zig` of the ztcl package of `build.zig.zon`) is the first process of the guest, at `/sbin/ztcl-agent`. The kernel boots the root disk directly with `init=/sbin/ztcl-agent`, with no initramfs.
- **The share.** The folder of the run is the 9p share of the guest at `/mnt/share`: the static ztk program, `tests/stacks/app.tcl`, the goldens, and the pictures and logs of the run.
- **Vulkan.** Each stack has Mesa lavapipe and the Vulkan loader, so ztk can open Vulkan and try the dma-buf path. On Linux, ztk loads only `libvulkan.so.1` (`src/render/vulkan.zig`). The Wayland and X11 backends speak the protocols with no library.
- **The cache.** The kernel, the agent, and each root disk have a key of their inputs. A change to one definition makes one new disk. The tool removes the container image after it makes the disk, so the cache holds only the disks.

## The stack file

`tests/stacks/stacks.tcl` defines the stacks. The tool reads it in a safe interp. A new distribution or a new compositor is a few lines:

```tcl
stack mutter-42 {
    base ubuntu:22.04
    packages mutter dbus mesa-vulkan-drivers libvulkan1 fonts-dejavu-core wl-clipboard
    display wayland
    compositor {mutter --headless --wayland --no-x11 --wayland-display=wayland-1 --virtual-monitor 1024x768}
    version {mutter --version | head -1}
    clipboard {wl-paste -n} {wl-copy}
    scales 1
}
```

| Command | Meaning | Default |
|---|---|---|
| `base IMAGE` | The container image of the root. The package tool comes from its name: apt for `ubuntu` and `debian`, dnf for `fedora`, pacman for `archlinux`. | none |
| `base-ARCH IMAGE` | The image for one architecture, `x86_64` or `arm64`, in place of `base`. | none |
| `packages NAME ...` | The packages to install. | none |
| `setup TEXT` | A `sh` line of the build, after the packages. | none |
| `display wayland\|x11` | The kind of the server. | none |
| `compositor COMMAND` | The `sh` command of the server. `$SCALE` is the scale of the run. | none |
| `version COMMAND` | A command that prints the version of the server. | none |
| `clipboard GET SET` | The commands that print the clipboard and set it from their input. | none |
| `scales N ...` | The scales to test. | `1 2` |
| `memory MB`, `cpus N` | The guest. | `1024`, `2` |
| `arches ARCH ...` | The architectures that have the packages. | `x86_64 arm64` |
| `note TEXT` | A note for the list. | none |

`defaults { ... }` sets a default for each stack after it.

The tool takes the architecture of the host. A stack whose `arches` do not have it gets a line in the log and no run.

## The run

```sh
zig build -Dtarget=x86_64-linux-musl -Doptimize=ReleaseFast
ztcl --allow vm,file,channels,exec,env,clock,interp,event --tclsh tools/stacks.tcl run
```

The host needs read and write access to `/dev/kvm` and `/dev/vhost-vsock`, `docker` or `podman`, and Zig for the agent. `list` gives the stacks, `build` makes only the disks, and `clean` removes the cache and the images. `-only A,B` selects stacks. `-ztk FILE` selects the ztk program. `-golden` writes the goldens from the first stack of the run.

For each stack the tool:

1. Boots the guest with 1 GB and 2 CPUs, and mounts tmpfs at `/dev/shm`, `/run`, `/var/tmp`, and `/root`. The `/dev` of the guest has no `shm` folder, and wlroots needs one for its buffers and its keymap.
2. Starts a D-Bus session bus, then the server of each scale, headless. It waits for the socket of the server.
3. Runs `tests/stacks/app.tcl` in ztk, with `ZTK_RENDER_DEBUG=1`.
4. When ztk used the GPU path, runs the app again with `ZTK_DMABUF_FAIL=1`. Each dma-buf then fails as a refused import, and the app must draw on the CPU renderer.
5. Prints one result line, and adds the stack to the table (`zig-out/stacks/results.md` and `results.tsv`, with the pictures and the server logs).

The checks of `app.tcl`:

| Check | Pass |
|---|---|
| frames | Each of 20 changes of the scene gives a new picture of the canvas. |
| golden | The picture of the canvas (`ztk::snapshot`) against `tests/stacks/golden/golden-SCALE.png`: at most 1% of the pixels differ by more than 48 in a channel. The scene has no text, so the fonts of the stack do not change it. |
| scale | The picture has 200 × 120 device pixels for each unit of the scale. |
| cursor | `watch`, then `none`, then the default cursor, with no error. |
| clipboard | A text of ztk reaches the clipboard tool of the stack (`wl-paste`, `xclip`), and a text of the tool reaches `clipboard get`. |
| renderer | `gpu` when ztk draws with Vulkan into dma-bufs, else `cpu` and the reason of ztk. |
| fallback | With `ZTK_DMABUF_FAIL=1`, ztk stops the GPU path and draws the frames on the CPU. |

## CI

`.github/workflows/stacks.yml` runs the tool by hand and each night, never on a pull request. The runner opens `/dev/kvm` and `/dev/vhost-vsock`, builds the static ztk, and keeps the cache of the tool between runs. The table goes to the summary of the run, and the folder of the results is an artifact.

## Other hosts

The definitions have no architecture. On an arm64 host the tool builds arm64 disks and an arm64 kernel. Ubuntu and Fedora have arm64 images. Docker Hub has no Arch Linux image for arm64, so `cosmic` is for x86-64 only. On macOS the host side needs the hypervisor of Virtualization.framework, which gives PCI devices and virtio-fs in place of 9p. On Windows a guest has one CPU.

## Results

The first run, on 2026-12-11, on an x86-64 Linux host with KVM (8 cores, a host with a heavy load of builds). The ztk program is the static musl build of the branch. Each stack boots, starts its server, and runs the app two or three times. The time is the time of the stack from `create` to `delete`, with the disks in the cache. All 8 stacks took 50 s.

| Stack | Server | Result | Renderer | Fallback | Clipboard | Scale 2 | Time |
|---|---|---|---|---|---|---|---|
| mutter-42 | mutter 42.9 (Ubuntu 22.04) | pass | CPU: `Vulkan: VulkanFailed` | n/a | skip: no keyboard | n/a | 6.1 s |
| mutter-50 | mutter 50.1 (Ubuntu 26.04) | pass | GPU (lavapipe) | pass | skip: no keyboard | n/a | 6.9 s |
| kwin | kwin 6.8.4 (Fedora) | fail: scale 2 | GPU (lavapipe) | pass | pass | fail | 12.0 s |
| sway | sway 1.11 (Ubuntu 26.04) | fail: clipboard, scale 2 | CPU: no linux-dmabuf (pixman) | n/a | fail: "Nothing is copied" | fail | 4.8 s |
| weston-9 | weston 9.0.0 (Ubuntu 22.04) | fail: scale 2 | CPU: no linux-dmabuf (pixman) | n/a | skip: no seat | fail | 2.8 s |
| weston-14 | weston 14.0.2 (Ubuntu 26.04, GL on llvmpipe) | fail: scale 2 | GPU (lavapipe) | pass | skip: no seat | fail | 6.6 s |
| cosmic | cosmic-comp 1.12.0 (Arch Linux, in sway) | fail: ztk gets no configure (`WaylandTimeout`) | n/a | n/a | n/a | n/a | 8.9 s |
| xvfb | Xvfb 21.1.4 (Ubuntu 22.04) | pass | CPU (the X11 backend) | n/a | pass | n/a | 1.3 s |

The frames, the golden, the cursor, and scale 1 pass on each stack where ztk starts. The golden passes on the GPU path and on the CPU path with the same picture.

The state on 2026-12-22 (ztk#2511), with kwin 6.6 and sway 1.11 of Ubuntu 26.04 in a chroot, from the definitions of `tests/stacks/stacks.tcl`:

- **Scale 2 on kwin and sway** was a fault of the test. KWin gives a virtual output the scale 1, whatever `--scale` says, so the definition writes the config of the output. sway had no buffers without a GPU, refused its config, and ran at scale 1, so it uses the pixman renderer now. In the guest it also had no `/dev/shm`, so its buffers failed with pixman too. The same run in the chroot fails in the same way when `/dev/shm` is not writable, with the same lines in the log.
- **The clipboard on sway** was a fault of ztk: it did not keep the serial of the keyboard focus, so a text before the first key had no serial. The headless seat also has no keyboard, so the definition starts `wtype`.
- **cosmic-comp** did not answer in 5 s. ztk now waits for it. The surface of cosmic-comp in a sway with no GPU can still fail.

The findings of the first run:

- **Scale 2** (ztk#2303). On kwin, sway, and both westons, the picture stays at 200 × 120 at scale 2. On kwin, ztk gets the preferred fractional scale.
- **The dma-buf path** runs on lavapipe with mutter 50, kwin 6.8, and weston 14 with its GL renderer. The forced import failure moves ztk to the CPU renderer, and the frames and the golden still pass.
- **mutter 42** has the lavapipe of Ubuntu 22.04, and ztk gets `VulkanFailed` there. ztk falls back to the CPU and draws.
- **The clipboard.** A Wayland client sets the selection only with the serial of an input event. A headless mutter or weston has no keyboard, so `wl-copy` and `wl-paste` cannot work, and the check is a skip. On sway, `wl-paste` reads through the data-control protocol, but the selection of ztk is not set: ztk has no keyboard focus. On kwin and Xvfb the round trip passes both ways.
- **cosmic-comp** has no headless backend. In a headless sway it starts on its Wayland backend, but its EGL surface fails on llvmpipe, and ztk gets no first configure.

The gaps of `ztcl::vm` are in ztcl#2341: the agent is not in the Zig package of ztcl, and a root of a distribution needs a kernel with more options than the guest kernel of ztcl.

The first build of the cache took about 40 minutes on the loaded host: the kernel about 8 minutes, and each root disk 1 to 5 minutes. The disks take 365 MB (weston 9, Xvfb) to 1.4 GB (kwin).
