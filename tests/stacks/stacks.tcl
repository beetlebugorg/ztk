# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The Linux desktop stacks of the tier 1 tests (docs/dev/linux-stacks.md).
# tools/stacks.tcl reads this file in a safe interp: each `stack` is a
# guest of ztcl::vm with its own root disk. A change to a definition
# makes a new root disk for that stack only.
#
# The commands of a definition:
#   base IMAGE             the container image of the root (a build step only)
#   base-ARCH IMAGE        the image for one architecture (x86_64, arm64)
#   packages NAME ...      the packages to install (apt, dnf, or pacman,
#                          from the base)
#   setup TEXT             a sh line of the build, after the packages
#   display wayland|x11    the kind of the server
#   compositor COMMAND     the server, a sh command line; $SCALE is the scale
#   version COMMAND        prints the version of the server
#   clipboard GET SET      the sh commands that read and set the clipboard
#   scales N ...           the scales to test (default 1 2)
#   memory MB, cpus N      the guest (default 1024 and 2)
#   arches ARCH ...        the architectures with the packages (default both)
#   note TEXT              a note for the table
#   settle MS              a wait before the check for the socket, for a
#                          server that starts a second server first

defaults {
    memory 1024
    cpus 2
    scales {1 2}
    arches {x86_64 arm64}
}

stack mutter-42 {
    base ubuntu:22.04
    packages mutter dbus mesa-vulkan-drivers libvulkan1 fonts-dejavu-core wl-clipboard
    display wayland
    compositor {mutter --headless --wayland --no-x11 --wayland-display=wayland-1 --virtual-monitor 1024x768}
    version {mutter --version | head -1}
    clipboard {wl-paste -n} {wl-copy}
    scales 1
    note "mutter has no scale option for a virtual monitor"
}

stack mutter-50 {
    base ubuntu:26.04
    packages mutter dbus mesa-vulkan-drivers libvulkan1 fonts-dejavu-core wl-clipboard
    display wayland
    compositor {mutter --headless --wayland --no-x11 --wayland-display=wayland-1 --virtual-monitor 1024x768}
    version {mutter --version | head -1}
    clipboard {wl-paste -n} {wl-copy}
    scales 1
    note "mutter has no scale option for a virtual monitor"
}

# KWin gives a virtual output the scale 1, whatever --scale says: that
# flag only makes the mode larger. The scale comes from the output config.
stack kwin {
    base fedora:latest
    packages kwin-wayland dbus-daemon mesa-dri-drivers libglvnd-gles mesa-vulkan-drivers vulkan-loader dejavu-sans-fonts wl-clipboard
    display wayland
    setup {mkdir -p /etc/ztk-stacks && for s in 1 2; do printf '[{"name":"outputs","data":[{"connectorName":"Virtual-0","scale":%d,"mode":{"width":%d,"height":%d,"refreshRate":60000}}]},{"name":"setups","data":[{"lidClosed":false,"outputs":[{"enabled":true,"outputIndex":0,"position":{"x":0,"y":0},"priority":0}]}]}]' $s $((1024 * s)) $((768 * s)) > /etc/ztk-stacks/kwin-$s.json; done}
    compositor {sh -c 'mkdir -p $HOME/.config && cp /etc/ztk-stacks/kwin-$SCALE.json $HOME/.config/kwinoutputconfig.json && exec kwin_wayland --virtual --no-lockscreen --no-global-shortcuts --width 1024 --height 768 --scale $SCALE --socket wayland-1'}
    version {kwin_wayland --version}
    clipboard {wl-paste -n} {wl-copy}
}

# The guest has no GPU, so sway needs the pixman renderer: with another
# one it gets no buffers, refuses the config of the output, and falls back
# to scale 1. The headless seat has no keyboard, so no client gets the
# focus: wtype gives it a virtual one, which stays while wtype sleeps.
stack sway {
    base ubuntu:26.04
    packages sway dbus mesa-vulkan-drivers libvulkan1 fonts-dejavu-core wl-clipboard wtype
    setup {mkdir -p /etc/ztk-stacks && for s in 1 2; do printf 'output HEADLESS-1 resolution 1024x768 scale %s\nexec wtype -s 600000 -k Shift_L\n' $s > /etc/ztk-stacks/sway-$s; done}
    display wayland
    compositor {WLR_RENDERER=pixman WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 sway -c /etc/ztk-stacks/sway-$SCALE}
    version {sway --version}
    clipboard {wl-paste -n} {wl-copy}
}

# The pixman renderer of weston has no linux-dmabuf: weston 9 tests the
# CPU path of ztk, and weston 14 runs the GL renderer on llvmpipe.
stack weston-9 {
    base ubuntu:22.04
    packages weston dbus mesa-vulkan-drivers libvulkan1 fonts-dejavu-core wl-clipboard
    display wayland
    compositor {weston --backend=headless-backend.so --width=1024 --height=768 --scale=$SCALE --socket=wayland-1 --idle-time=0}
    version {weston --version}
    clipboard {wl-paste -n} {wl-copy}
}

stack weston-14 {
    base ubuntu:26.04
    packages weston dbus libegl-mesa0 libgl1-mesa-dri mesa-vulkan-drivers libvulkan1 fonts-dejavu-core wl-clipboard
    display wayland
    compositor {weston --backend=headless --renderer=gl --width=1024 --height=768 --scale=$SCALE --socket=wayland-1 --idle-time=0}
    version {weston --version}
    clipboard {wl-paste -n} {wl-copy}
}

stack cosmic {
    base archlinux:latest
    packages cosmic-comp dbus mesa vulkan-swrast vulkan-icd-loader ttf-dejavu wl-clipboard sway
    display wayland
    compositor {sh -c 'WLR_RENDERER=pixman WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 sway -c /dev/null & sleep 1; WAYLAND_DISPLAY=$(cd $XDG_RUNTIME_DIR && ls wayland-? | head -1) exec cosmic-comp'}
    version {pacman -Q cosmic-comp}
    clipboard {wl-paste -n} {wl-copy}
    arches x86_64
    scales 1
    settle 3000
    note "cosmic-comp has no headless backend: it runs on its Wayland backend in a headless sway; Docker Hub has no Arch Linux image for arm64"
}

stack xvfb {
    base ubuntu:22.04
    packages xvfb dbus mesa-vulkan-drivers libvulkan1 fonts-dejavu-core xclip
    display x11
    compositor {Xvfb :1 -screen 0 1024x768x24 -nolisten tcp}
    version {dpkg-query -W -f 'Xvfb ${Version}' xvfb}
    clipboard {xclip -o -selection clipboard} {xclip -i -selection clipboard}
    scales 1
    note "X11 has no scale of the server; the X11 backend of ztk has the CPU renderer only"
}
