# Boot images for a Raspberry Pi and a VM

This is the design of a new kind of `ztk bundle` output: a disk image that boots a board or a virtual machine straight into one app. The image has a small Linux kernel, our own first process, the ztk or ztcl runtime, and the app. No desktop, shell, or package manager is in the image. The ztcl side (the kernel recipes, the first process, the VM hosts) is in ztcl `docs/dev/boot-images.md`.

The owner's requirements: a `pi` target for each Pi model, a GUI boot for a ztk app and a text boot for a ztcl app, the GPU, networking, and sound on each board, only the drivers that an app needs, an SD card writer with a TUI and a GUI, and a `vm` target for the common hypervisors, so that a person develops in a VM and then runs the same app on a Pi.

## 1. Goal and non-goals

Goal: `ztk bundle --target pi5 -o app.img main.tcl` writes one file. A person writes it to an SD card, and the board boots to the first frame of the app. The same command with `--target vm-x86_64` or `vm-aarch64` writes an image that `ztk run --vm` boots on the hypervisor of the host.

Non-goals:

- A general Linux distribution, a package manager, a login, or a shell on the device.
- 32-bit Arm. Each target is 64-bit (aarch64 or x86-64).
- QEMU, in the product and in any program of ours. A VM host uses only the hypervisor API of its system, as `ztcl::vm` does.
- GPL code in ztk or ztcl. The kernel is a separate work in the image (section 5).
- A board other than a Pi in the first version.

## 2. The user view

```text
ztk bundle --target pi5|pi4|pi3|pi-zero2|pi-generic -o app.img [--boot gui|text] [--allow CAPS] main.tcl [files ...]
ztk bundle --target vm-x86_64|vm-aarch64 -o app.img main.tcl [files ...]
ztcl build --target pi5 -o app.img main.tcl          # a ztcl app: always a text boot
ztk run --vm app.img [--cpus N] [--memory MB] [--net nat]
ztk image write app.img [DEVICE] [--yes]             # TUI in a terminal, GUI with --gui
ztk image info app.img                                # target, versions, hashes, signature
```

- `--boot` is `gui` by default for a ztk app. `text` boots to one full-screen `ztk::terminal` with the app as its program (section 7). `ztcl build` gives only the text boot.
- `--allow` and the key `allow` of `ztcl.project` set the capabilities of the app on the device. The default is none, as on each other target.
- `ztk image write` lists the removable disks only: a USB or SD reader with the removable flag in `/sys/block/*/removable` on Linux, an external disk of `diskutil` on macOS, a removable volume on Windows. It refuses a disk that has a mounted system volume or a size smaller than the image, shows the model, the size, and the partitions, and asks for the name of the device as the confirmation. After the write it reads the disk back and compares the SHA-256 with the image. The GUI is a ztk app in the ztk program, with the same steps.

```text
$ ztk bundle --target pi5 -o kiosk.img main.tcl assets
ztk bundle: runtime pi5 (aarch64, cortex_a76): installed 1.4.0
ztk bundle: kernel pi5-kernel 7.3.6-pi.2: installed, signature good
ztk bundle: kiosk.img: boot 64 MB, root 18 MB (verity), data on first boot
$ ztk run --vm kiosk.img
ztk run: kiosk.img is for aarch64; this host is x86_64. Build with --target vm-x86_64.
$ ztk bundle --target vm-x86_64 -o kiosk-vm.img main.tcl assets && ztk run --vm kiosk-vm.img
$ ztk image write kiosk.img
  1) /dev/sdb  SD reader  29.7 GB  (2 partitions)     type "sdb" to write: sdb
ztk image write: 82 MB written, verify: good
```

The numbers in the example show the form of the output only.

## 3. Targets and CPUs

| Target | Boards | SoC | CPU | ISA | Crypto ext. | Zig target, `-Dcpu=` | Kernel | GPU | Vulkan |
|---|---|---|---|---|---|---|---|---|---|
| `pi5` | Pi 5, Pi 500, CM5 (CM5, Pi 500: to verify) | BCM2712 | Cortex-A76 | Armv8.2-A, NEON | present (to verify) | `aarch64-linux-musl`, `cortex_a76` | `pi5-kernel` | VideoCore VII, V3D 7.1 | Mesa `v3dv` (version to verify) |
| `pi4` | Pi 4, Pi 400, CM4 | BCM2711 | Cortex-A72 | Armv8.0-A, NEON | absent (to verify) | `aarch64-linux-musl`, `cortex_a72` | `pi4-kernel` | VideoCore VI, V3D 4.2 | Mesa `v3dv` (version to verify) |
| `pi3` | Pi 3 B, 3 B+, 3 A+ | BCM2837 | Cortex-A53 | Armv8.0-A, NEON | absent (to verify) | `aarch64-linux-musl`, `cortex_a53` | `pi3-kernel` | VideoCore IV | none: GL ES 2 only (`vc4`) |
| `pi-zero2` | Pi Zero 2 W | RP3A0 (BCM2710A1 die: to verify) | Cortex-A53 | Armv8.0-A, NEON | absent (to verify) | as `pi3` | `pi3-kernel` | VideoCore IV | none |
| `pi-generic` | each board above | | | Armv8.0-A, NEON | not used | `aarch64-linux-musl`, `generic` | per board | | |
| `vm-x86_64` | KVM, WHP | | | x86-64-v2 (open question 5) | | `x86_64-linux-musl`, `x86_64_v2` | `vm-kernel` | virtio-gpu (2D) | none |
| `vm-aarch64` | KVM on arm64, Virtualization.framework | | | Armv8.0-A, NEON | | `aarch64-linux-musl`, `generic` | `vm-kernel` | virtio-gpu (2D) | none |

Rules:

- A target picks its runtime. `pi5` uses the signed runtime of `pi5` from `ztk runtime`, built with `-Dcpu=cortex_a76`. `pi3` and `pi-zero2` share one runtime. Today `ztk runtime` has one generic `aarch64-linux` runtime (`src/bundle/runtimes.zig`, `docs/runtimes.md`); this design adds the runtimes of the table.
- `pi-generic` is the existing `aarch64-linux` runtime and runs on each board. It gives up the scheduling model of the CPU and, on `pi5`, the Armv8.2-A instructions (to measure in stage 3). The kernel and the boot files stay per board, so `pi-generic` still writes the boot partition of one board family, or of all of them with `--board any`.
- A Zig CPU model can turn on the crypto features of the core. When a SoC has no crypto extensions, the runtime adds `-aes-sha2` to the model (for example `cortex_a72-aes-sha2`). Which features each Zig model turns on: to verify per model.
- The JIT, the AOT code of `ztcl build`, and the byte-lane loops follow the target CPU, never the build host. `value.byteLanes()` in ztcl gives 16 lanes on each arm64 target, the width of NEON. A build that took the vector length of SVE from the standard library gave 32 lanes and wrong `string length` values (ztcl commit bfc41426). The JIT reads the CPU features at run time (`AT_HWCAP`) before it emits an optional instruction.
- Each target has a CI job that runs the unit tests of its runtime under user-mode emulation with the CPU model of the target (for example `-cpu cortex-a53`), so an instruction that the CPU does not have fails the job. ztcl CI already installs `qemu-user` on an Ubuntu runner and runs the arm64 binary of `ztcl build` under `qemu-aarch64` (ztcl `.github/workflows/ci.yml`, job `build-native`). This emulator is a test tool of the CI runner only. It is not in a repository of ours, in a release asset, or in an image, and no program of ours starts it. The CPU models that the installed emulator has: to verify per model.

## 4. Image layout

- An MBR partition table, because the boot ROM of each Pi reads it (GPT support on Pi 4 and Pi 5: to verify, and not needed). The image has two partitions. The first boot adds the third.
  1. `boot`, FAT32: the firmware, `config.txt`, `cmdline.txt`, the kernel, the device trees, the overlays that the board needs, and the initramfs of the first process. Also `LICENSES/` and `SOURCE.txt` (section 5).
  2. `root`, read-only squashfs with a `dm-verity` hash tree: the runtime, the app payload, the fonts, the firmware of the Wi-Fi chip, and the Mesa driver on a Vulkan target. The root hash goes on the kernel command line, as the signed guest images of `ztcl::vm` do (ztcl `docs/dev/vm-image.md`). The format of the root (squashfs or erofs) is open question 6.
  3. `data`, ext4, read-write: the first process makes it in the free space of the card on the first boot. `tk appdata` and the `file` capability point at it.
- The boot files per board family. Pi 3 and Zero 2 W: `bootcode.bin`, `start.elf`, `fixup.dat`. Pi 4: `start4.elf`, `fixup4.dat` (the second-stage loader is in the EEPROM). Pi 5: no `start*.elf` on the card; the EEPROM has the loader and the firmware (to verify). Each gets its `.dtb` from the kernel artifact.
- `config.txt` per board: `arm_64bit=1`, `kernel=`, `initramfs`, `disable_splash=1`, `boot_delay=0`, `dtoverlay=vc4-kms-v3d`, and the HDMI and DSI lines of `--display`. The set of keys that shorten the firmware stage: to verify per board.
- The firmware files are binary files of the Raspberry Pi firmware repository (`github.com/raspberrypi/firmware`, folder `boot/`), under its file `LICENCE.broadcom`. That licence permits the redistribution of the files in binary form. The exact conditions (use only with the Pi, the copy of the licence text): to verify before stage 3. The image copies the licence into `boot/LICENSES/`.
- Reproducible: the same app, runtime, kernel artifact, and firmware give the same bytes. `ztk bundle` writes FAT32, squashfs, the verity tree, and the MBR in Zig, with fixed times (`SOURCE_DATE_EPOCH` or 0), sorted names, a fixed volume ID from the hash of the inputs, and no host data. A CI test builds each target two times and compares the hashes.

## 5. Kernel

- The kernels come from the repository `ztcl-guest-kernel`, which builds the kernel of `ztcl::vm` today. It is GPL-2.0 and is the wall between the kernel source and our permissive repositories: ztk and ztcl use only its built files, its config fragments, and its measured times. This design adds a Pi config per family there.
- Families: `pi3-kernel` (BCM2837 and RP3A0), `pi4-kernel` (BCM2711), `pi5-kernel` (BCM2712), and `vm-kernel` (the existing guest kernel, with the devices of section 9 added). Each is 64-bit, built in with no modules, and with 4 KiB pages. The vendor config of Pi 5 uses 16 KiB pages; that option comes only after the runtime passes its tests on 16 KiB pages (to verify).
- The source tree: a pinned tag of the vendor tree `raspberrypi/linux` for the Pi families, or upstream Linux where it supports the board (open question 1). The state of upstream support for Pi 5 (RP1, the display, the Wi-Fi): to verify.
- In scope: DRM and KMS (`vc4`, `v3d`), HDMI and DSI, USB HID and touch panels (evdev), the SD and USB storage, Ethernet and Wi-Fi (`brcmfmac`), sound (HDMI, I2S, USB audio), `dm-verity`, squashfs, ext4, the watchdog, the hardware RNG, and GPIO, I2C, and SPI as character devices for later device APIs. Bluetooth comes later. Each other option is off: no VT, no `fbcon`, no modules, no initrd tools, no debug file systems.
- The boot time budget comes from the measurement of stage 1. The first process writes a mark with the monotonic time to the serial port at each step: the start of PID 1, the root mounted, the runtime started, the first frame shown. On a Pi, the time before the kernel (the firmware) comes from a GPIO line or the serial output of the firmware, measured by a second board (to verify). The times go into `TIMES.md` of `ztcl-guest-kernel`, as for the VM kernel.
- Licensing: each kernel release is a set of release assets of `ztcl-guest-kernel`: the `Image`, the `.dtb` files, the config, `SHA256SUMS`, and the complete corresponding source (the kernel archive and the patches) in the same release. `boot/SOURCE.txt` in each image names the release URL and the kernel version. The kernel is never linked into ztk or ztcl: `ztk bundle` copies the files into the FAT partition as data. The legal form of the source offer: to verify.
- Signing: a kernel release has a manifest with the SHA-256 of each file and an Ed25519 signature, as the runtimes of ztk have (`src/bundle/runtimes.zig`). `ztk runtime install pi5-kernel` downloads, checks, and caches it. A manifest with a lower counter than the one in the cache is refused, as in ztcl `docs/dev/vm-image.md`.

## 6. Init

- PID 1 is a small static program of ours in Zig (`ztinit`), built from the code of the guest agent of `ztcl::vm` (ztcl `tools/vm-guest/agent.zig`, `docs/dev/vm-agent.md`). The runtime is not PID 1: a crash of the app must not panic the kernel.
- Steps: mount `proc`, `sys`, `devtmpfs`, and a `tmpfs` on `/tmp` and `/run`; open the verity device of the root and mount it read-only; make or mount `data`; start the watchdog; read `/app/boot.conf` (written by `ztk bundle` from the project file: the boot mode, the capabilities, the restart policy, the network); bring up the network in the background; start the runtime with `--allow` from that file.
- Network: a DHCP client of our own, from RFC 2131 and RFC 2132. The NAT of `ztcl::vm` (ztcl `src/vm/nat/nat.zig`) has the server side of DHCP and the packet code, which the client can share. Wi-Fi with WPA2 needs a supplicant (open question 3).
- Time: Pi 3 and Pi 4 have no RTC. Pi 5 has an RTC with an optional battery (to verify). `ztinit` sets the clock from SNTP only when the app has the `clock` capability and the network is up, and the app reads the state of the sync.
- Restart policy: `restart always|never|N` from the project file. After N crashes in a window, `ztinit` shows the last lines of the log on the display and waits.
- Logs: a ring in memory and a copy on the serial console. `data/log/` keeps the last boot when `data` exists.
- Power off: the app calls `exit` or a new `ztk::system poweroff` (capability `power`). `ztinit` stops the runtime, syncs and unmounts `data`, and calls `reboot(LINUX_REBOOT_CMD_POWER_OFF)`.

## 7. Graphics and input

- A new KMS backend (`src/platform/kms.zig`) beside the direct backend (`src/platform/direct.zig`): DRM dumb buffers for the CPU renderer, one plane, a page flip on the vblank event, and mode setting for HDMI and DSI. The direct backend draws to `fbdev` with a 16,666 microsecond timer and needs a VT. On the boot image there is no VT, so the KMS backend has no console check.
- The `fbdev` output of the direct backend works in stage 1 through the DRM `fbdev` emulation of the kernel (`CONFIG_DRM_FBDEV_EMULATION`), on `virtio-gpu` and on `vc4`.
- Vulkan: the Vulkan renderer (`src/render/vulkan.zig`) loads `libvulkan.so.1` with the ELF loader of a static program. The image then needs the Khronos loader (Apache-2.0) and the Mesa `v3dv` driver (MIT; the license of each part: to verify) in `root`. The swapchain on a display (`VK_KHR_display`, `src/platform/vkdisplay.zig`) is not written yet (`docs/dev/tasks/BLOCKED.md`, task 20). Vulkan comes after the CPU renderer works on each board, for Pi 4 and Pi 5 only.
- Input: the evdev reader (`src/platform/evdev.zig`) and touch (`src/platform/touch.zig`), as today. `--rotate` and `--touch-debounce` go into `boot.conf`. The DSI touch panel of the Pi: to verify on a device.
- Scale: from the size in mm of the connector (EDID), with `--scale` in `boot.conf` to override.
- A splash: the first frame of the app is the splash. `ztk bundle --splash image.png` puts an image in the boot partition, and the firmware or `ztinit` shows it before the runtime starts (the firmware method: to verify). The time to first frame is in `ztk::stats` (`first frame`).
- Text boot: the KMS backend shows one full-screen `ztk::terminal`, with no window frame, and the app runs as its program. A ztcl app in a ztcl image uses a smaller console renderer: the cell state of `ztcl::vt` and a built-in bitmap font, drawn to a dumb buffer, with the keyboard from evdev. The kernel needs no VT and no `fbcon` for either.

## 8. Network, sound, time, storage, updates, devices

- Network: Ethernet and Wi-Fi, with DHCP or a static address from the project file. `socket` keeps the network policy of the embedder. Ethernet per board: Pi 3 B+ USB (LAN7515), Pi 4 GENET, Pi 5 through RP1, Zero 2 W none (to verify each).
- Sound: the audio engine (ztcl `docs/dev/audio-engine.md`) plans ALSA through `dlopen`. The image has no `libasound`, so the device host talks to the ALSA kernel interface (`/dev/snd/pcmC*D*p`) with its ioctls. Outputs: HDMI on each board, the 3.5 mm jack on Pi 3 and Pi 4 (Pi 5 has none: to verify), I2S and USB audio.
- Storage: `data` for `tk appdata`, and a USB disk under `/media` with the `file` capability. The size limits of `data` follow the card.
- Updates: an app update replaces the root (the runtime and the payload) and keeps `data`. The first version has two root slots (A and B), and `ztinit` boots the other slot after a signed update and falls back after a failed boot (open question 4). A full update of the kernel and the firmware is a new image.
- Device APIs: GPIO, I2C, SPI, PWM, and the camera come later as families of `ztcl::device`, each with its own capability (ztcl `docs/dev/device-apis.md`). The kernel exposes them as `/dev/gpiochip*`, `/dev/i2c-*`, and `/dev/spidev*`.

## 9. The `vm` target

- The image is the same root and boot files with `vm-kernel`. The architecture of the VM is the architecture of the host: no host emulates another CPU. An aarch64 Pi image boots under KVM on an aarch64 Linux host (for example a Pi 5 itself) or under Virtualization.framework on Apple silicon. An x86-64 host needs `vm-x86_64`.
- Devices: `virtio-gpu` 2D (one scanout), `virtio-input` (keyboard, pointer or tablet), `virtio-net` on the NAT of `ztcl::vm`, `virtio-snd`, `virtio-blk` for root and data, and the console.
- Linux KVM: `ztcl::vm` (ztcl `src/kvm.zig`, `src/vm/virtio/`) has the monitor, `virtio-net`, block, vsock, and the NAT. New: `virtio-gpu` 2D, `virtio-input`, and `virtio-snd` in `src/vm/virtio/`, shared by each host that has our own devices.
- macOS: Virtualization.framework (ztcl `src/vz.zig`) has its own devices: `VZVirtioGraphicsDeviceConfiguration`, USB keyboard and pointer, `VZVirtioSoundDeviceConfiguration`, and NAT (the macOS versions of each: to verify). The view goes into a ztk window. Hypervisor.framework is not needed.
- Windows: the Windows Hypervisor Platform (ztcl `src/whp.zig`) gives only the CPUs and the memory, so it uses the same devices of `src/vm/virtio/` as KVM. x86-64 only.
- `ztk run --vm` shows the scanout of `virtio-gpu` in a ztk window, sends the keys and the pointer to `virtio-input`, and plays `virtio-snd` through the audio engine.

## 10. Security on the device

- No shell, no SSH, no login, and no `exec` program in the image. `ztinit` and the runtime are the only programs.
- The capabilities of the app come from the project file, and each capability is off by default, as on each other target (ztcl `AGENTS.md`, rule 3). `exec` stays off unless the project asks for it, and the image then has no programs for it to run.
- The root is read-only and checked by `dm-verity`. A changed card fails at the read of the changed block.
- Signed boot on Pi 4 and Pi 5 with a customer key in OTP through the EEPROM: to verify, and a later stage. Pi 3 and Zero 2 W have no signed boot (to verify).
- A debug image (`--debug`) adds a ztcl shell on the serial console and the marks of section 5. `ztk image info` shows the debug flag.

## 11. Build and CI

- Kernels: CI of `ztcl-guest-kernel` on arm64 and x86-64 runners, as today. Each release is signed with the key of the ztk runtimes.
- Runtimes: the `runtimes-linux` job of `release.yml` builds `pi5`, `pi4`, `pi3`, and `vm-x86_64` beside the existing targets, and `publish` signs them in the same manifest.
- Tests without hardware, on the x86-64 Linux runner with `/dev/kvm` (as the job `Unikernel` of ztcl does): boot `vm-x86_64` headless with a test app, then check the hash of the first frame from the `virtio-gpu` scanout, an HTTP fetch through the NAT, the `data` partition after a reboot, the restart policy after a crash, and a clean power off. The arm64 runner boots `vm-aarch64` if it has KVM (to verify).
- Image tests: two builds give the same bytes; `ztk image info` reads each partition; the FAT, squashfs, and verity writers pass the checks of the kernel in the VM boot.
- CPU tests: the unit tests of each runtime under the CPU model of its target (section 3).
- Tests that need a real board (each Pi model, by hand, with a check list): the firmware stage time, HDMI and DSI, the touch panel, Wi-Fi, the sound outputs, the watchdog, a power cut during a write of `data`, and Vulkan on Pi 4 and Pi 5.

## 12. Stages

1. `vm-x86_64`: `ztinit`, the image writers, the `fbdev` output on `virtio-gpu`, `virtio-input`, and `ztk run --vm` on Linux KVM. Test: a ztk app boots to its first frame in CI and powers off.
2. The text boot: a ztcl app with `ztcl build --target vm-x86_64`, and `ztk::terminal` full screen. Test: the hash of a screen of text.
3. Pi 4 and Pi 5: kernels, runtimes, the boot partition, the KMS backend, network, sound. Test: CPU tests in CI, the check list on a board.
4. `ztk image write`, TUI and GUI. Test: a write to a disk image file and to a loop device, with each refusal.
5. Pi 3 and Zero 2 W, `pi-generic`, and Vulkan on Pi 4 and Pi 5.
6. `vm-aarch64` and the macOS host, then the Windows host.
7. A and B slots, signed updates, GPIO, I2C, and SPI.

## 13. Open questions

1. Kernel tree for the Pi: vendor or upstream? Recommended: a pinned tag of `raspberrypi/linux` for the Pi families and upstream for `vm-kernel`, both in `ztcl-guest-kernel`.
2. Pi 3 and Zero 2 W (512 MB, no Vulkan): in scope? Recommended: yes, with the CPU renderer and the text boot, in stage 5.
3. WPA for Wi-Fi: our own supplicant, or a separate supplicant program in the image? Recommended: Ethernet first, then a BSD-licensed supplicant as a separate program in `root` (its license: to verify).
4. Updates: A and B root slots, or a new image only? Recommended: a new image only until stage 7, then A and B slots.
5. Baseline of `vm-x86_64`: x86-64-v2 or v3? Recommended: v2, for the most hosts; the speed of the VM is less important than on a Pi.
6. Root format: squashfs or erofs? Recommended: squashfs, which `vm-kernel` and the `ztcl::vm` images already use.
7. Debug access: a serial shell in a `--debug` image only? Recommended: yes, and `ztk image info` and the splash show the debug flag.
8. Command name for ztcl: `ztcl build --target pi5`, or a new `ztcl bundle`? Recommended: `ztcl build`, the existing command for targets.
