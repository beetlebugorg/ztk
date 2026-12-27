# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The tier 1 tests of the Linux desktop stacks (docs/dev/linux-stacks.md).
# Each stack of tests/stacks/stacks.tcl is a guest of ztcl::vm: a kernel
# of tests/stacks/kernel, a root disk made from the container image of
# the stack, and the folder of the run as the 9p share. The guest agent
# of ztcl::vm is the first process of the root. The tool starts the
# server of the stack headless in the guest, runs tests/stacks/app.tcl in
# ztk on it, and prints one line for each stack and a table.
#
# Containers are the build step only: docker (or podman) builds the root
# of a stack and the kernel. A root disk and the kernel stay in the
# cache, under a key of their inputs, so a change to one definition
# makes one new disk.
#
# Use:
#   ztcl --allow vm,file,channels,exec,env,clock,interp,event --tclsh tools/stacks.tcl \
#       ?build|run|list|clean? ?-ztk FILE? ?-only NAMES? ?-cache DIR? \
#       ?-out DIR? ?-golden? ?-ztcl DIR?
#
#   list    the stacks and their architectures
#   build   the kernel, the agent, and the root disk of each stack
#   run     build, then test each stack (the default)
#   clean   remove the cache and the images of the tool
#
#   -ztk FILE   the static ztk program to test (default zig-out/bin/ztk)
#   -only N,..  only these stacks
#   -cache DIR  the cache (default $XDG_CACHE_HOME/ztk-stacks)
#   -out DIR    the results: results.md, results.tsv, the pictures, and
#               the server logs (default zig-out/stacks)
#   -golden     write tests/stacks/golden/golden-SCALE.png from the
#               picture of the first stack of the run that has one
#   -ztcl DIR   a ztcl checkout for the guest agent (default: the
#               file at the commit of build.zig.zon, from GitHub)

set here [file dirname [file normalize [info script]]]
set repo [file dirname $here]
set sdir $repo/tests/stacks

# ---- The options ----

set cmd run
set opt(ztk) $repo/zig-out/bin/ztk
set opt(only) {}
set opt(out) $repo/zig-out/stacks
set opt(golden) 0
set opt(ztcl) {}
if {[info exists env(XDG_CACHE_HOME)]} {
    set opt(cache) $env(XDG_CACHE_HOME)/ztk-stacks
} else {
    set opt(cache) [file normalize ~/.cache/ztk-stacks]
}
for {set i 0} {$i < [llength $argv]} {incr i} {
    set a [lindex $argv $i]
    switch -- $a {
        list - build - run - clean {set cmd $a}
        -ztk - -only - -cache - -out - -ztcl {
            set opt([string range $a 1 end]) [lindex $argv [incr i]]
        }
        -golden {set opt(golden) 1}
        default {puts stderr "stacks: unknown argument $a"; exit 2}
    }
}
set opt(only) [split $opt(only) ,]
foreach k {ztk cache out} {set opt($k) [file normalize $opt($k)]}

# The architecture of the host is the architecture of the guests.
switch -glob -- [string tolower $tcl_platform(machine)] {
    x86_64 - amd64 {set arch x86_64}
    aarch64 - arm64 {set arch arm64}
    default {puts stderr "stacks: no guest for the machine $tcl_platform(machine)"; exit 2}
}
set platform [dict get {x86_64 linux/amd64 arm64 linux/arm64} $arch]

# The container tool: docker, else podman.
set ctool {}
foreach c {docker podman} {
    if {[auto_execok $c] ne ""} {set ctool $c; break}
}

proc say {text} {puts stderr "stacks: $text"}
proc run {args} {
    # A command with its output on stderr of the tool; an error ends the run.
    exec {*}$args >@stderr 2>@stderr
}
proc sha256 {text} {
    set f [file tempfile tmp]
    fconfigure $f -translation binary
    puts -nonewline $f $text
    close $f
    if {[auto_execok sha256sum] ne ""} {
        set h [lindex [exec sha256sum $tmp] 0]
    } else {
        set h [lindex [exec shasum -a 256 $tmp] 0]
    }
    file delete $tmp
    return $h
}
proc readfile {path} {
    set f [open $path rb]
    set d [read $f]
    close $f
    return $d
}
proc writefile {path data} {
    set f [open $path wb]
    puts -nonewline $f $data
    close $f
}

# ---- The definitions ----

# The file runs in a safe interp. `stack NAME BODY` runs BODY in a second
# safe interp, where each command of the definition sets one field.
set fields {base packages setup display compositor version clipboard scales memory cpus arches note settle}
set defaults {memory 1024 cpus 2 scales {1 2} arches {x86_64 arm64} setup {} note {} clipboard {} packages {} settle 0}
set stacks {}
proc def_body {body} {
    set d [interp create -safe]
    set ::cur {}
    foreach f $::fields {$d alias $f def_field $f}
    $d alias unknown def_unknown
    $d eval $body
    interp delete $d
    return $::cur
}
proc def_field {name args} {
    if {$name in {packages scales arches}} {
        dict set ::cur $name [concat {*}$args]
    } elseif {$name eq "clipboard"} {
        dict set ::cur clipboard $args
    } else {
        dict set ::cur $name [join $args " "]
    }
}
proc def_unknown {name args} {
    if {[regexp {^base-(x86_64|arm64)$} $name -> a]} {
        dict set ::cur base-$a [lindex $args 0]
        return
    }
    error "unknown field \"$name\" in a stack definition"
}
proc def_stack {name body} {
    set s [dict merge $::defaults [def_body $body]]
    dict set s name $name
    dict set s text $body
    foreach k {display compositor version} {
        if {![dict exists $s $k]} {error "stack $name has no $k"}
    }
    if {![dict exists $s base] && ![dict exists $s base-$::arch]} {error "stack $name has no base"}
    dict lappend ::stacks order $name
    dict set ::stacks $name $s
}
proc def_defaults {body} {
    set ::defaults [dict merge $::defaults [def_body $body]]
}
set top [interp create -safe]
$top alias stack def_stack
$top alias defaults def_defaults
$top eval [readfile $sdir/stacks.tcl]
interp delete $top

proc stack_base {s} {
    if {[dict exists $s base-$::arch]} {return [dict get $s base-$::arch]}
    return [dict get $s base]
}
proc selected {} {
    set out {}
    foreach n [dict get $::stacks order] {
        if {[llength $::opt(only)] && $n ni $::opt(only)} continue
        lappend out $n
    }
    return $out
}

if {$cmd eq "list"} {
    foreach n [selected] {
        set s [dict get $stacks $n]
        set a [dict get $s arches]
        puts [format "%-12s %-18s %-8s %s" $n [stack_base $s] [join $a ,] [dict get $s note]]
    }
    exit 0
}

if {$cmd eq "clean"} {
    if {$ctool ne ""} {
        set ids [exec $ctool images -q --filter reference=ztk-stacks/*]
        if {$ids ne ""} {catch {exec $ctool rmi -f {*}[lsort -unique $ids]}}
    }
    file delete -force $opt(cache)
    say "removed $opt(cache)"
    exit 0
}

file mkdir $opt(cache) $opt(out)

# ---- The kernel ----

# The kernel of the guests: tinyconfig and the fragments of
# tests/stacks/kernel, built in a container, so the host needs no
# compiler. Its key is the version, the fragments, and the architecture.
set kversion 6.12.10
set ksha 4a516e5ed748537a73cb42ec47fbbeb6df8b1298e8892c29c0e91de79095b297
proc kernel {} {
    global arch kversion ksha sdir opt ctool platform
    set frags [list $sdir/kernel/common.fragment $sdir/kernel/$arch.fragment]
    set text "$kversion $arch"
    foreach f $frags {append text [readfile $f]}
    set key [string range [sha256 $text] 0 15]
    set dir $opt(cache)/kernel-$key
    set image [expr {$arch eq "x86_64" ? "bzImage" : "Image"}]
    if {[file exists $dir/$image]} {return $dir/$image}
    say "building the kernel $kversion ($key)"
    file mkdir $dir
    set boot [expr {$arch eq "x86_64" ? "arch/x86/boot/bzImage" : "arch/arm64/boot/Image"}]
    set target [expr {$arch eq "x86_64" ? "bzImage" : "Image"}]
    set script [join [list \
        "set -e" \
        "apt-get update -qq" \
        "apt-get install -y -qq --no-install-recommends gcc make flex bison bc libelf-dev libc6-dev lz4 xz-utils curl ca-certificates >/dev/null" \
        "cd /tmp" \
        "curl -fsSLO https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$kversion.tar.xz" \
        "echo '$ksha  linux-$kversion.tar.xz' | sha256sum -c -" \
        "tar xf linux-$kversion.tar.xz" \
        "cd linux-$kversion" \
        "export SOURCE_DATE_EPOCH=0 KBUILD_BUILD_USER=ztk KBUILD_BUILD_HOST=ztk KBUILD_BUILD_TIMESTAMP='1970-01-01 00:00:00 UTC'" \
        "make -s tinyconfig" \
        "scripts/kconfig/merge_config.sh -m .config /frag/common.fragment /frag/$arch.fragment >/dev/null" \
        "make -s olddefconfig" \
        "make -s -j\$(nproc) $target" \
        "cp $boot .config /out/" \
        "chown -R [exec id -u]:[exec id -g] /out" \
        ] "\n"]
    run $ctool run --rm --platform $platform -v $dir:/out -v $sdir/kernel:/frag:ro debian:12-slim sh -c $script
    file rename -force $dir/.config $dir/kernel.config
    # The options of the fragments that the merge dropped, for the log.
    set config [split [readfile $dir/kernel.config] \n]
    foreach f $frags {
        foreach line [split [readfile $f] \n] {
            set o [string trim $line]
            if {$o eq "" || [string index $o 0] eq "#"} continue
            if {$o ni $config} {say "kernel: missing $o"}
        }
    }
    return $dir/$image
}

# ---- The agent ----

# The guest agent of ztcl::vm: tools/vm-guest/agent.zig of ztcl at the
# commit of build.zig.zon (the package has no tools/), or of the checkout
# of -ztcl DIR. It uses no libc, so one Zig file builds for each
# architecture.
proc agent {} {
    global repo arch opt
    if {$opt(ztcl) ne ""} {
        set src $opt(ztcl)/tools/vm-guest/agent.zig
    } else {
        regexp {ztcl#([0-9a-f]{40})} [readfile $repo/build.zig.zon] -> commit
        set src $opt(cache)/agent-src-$commit.zig
        if {![file exists $src]} {
            run curl -fsSL -o $src.part https://raw.githubusercontent.com/beetlebugorg/ztcl/$commit/tools/vm-guest/agent.zig
            file rename -force $src.part $src
        }
    }
    set key [string range [sha256 "$arch[readfile $src]"] 0 15]
    set dir $opt(cache)/agent-$key
    if {[file exists $dir/ztcl-agent]} {return $dir}
    file mkdir $dir
    set t [expr {$arch eq "x86_64" ? "x86_64-linux-musl" : "aarch64-linux-musl"}]
    run zig build-exe -target $t -O ReleaseSmall -fstrip -femit-bin=$dir/ztcl-agent $src
    file delete {*}[glob -nocomplain $dir/ztcl-agent.o]
    return $dir
}

# ---- The root disks ----

# The install line of the package tool of a base.
proc install_line {base packages} {
    set p [join $packages " "]
    switch -glob -- $base {
        ubuntu* - debian* {
            return "export DEBIAN_FRONTEND=noninteractive && apt-get update -qq && apt-get install -y -qq --no-install-recommends $p && rm -rf /var/lib/apt/lists/*"
        }
        fedora* {
            return "dnf install -y -q --setopt=install_weak_deps=False $p && dnf clean all"
        }
        archlinux* - *archlinuxarm* {
            return "pacman -Syu --noconfirm --needed -q $p && pacman -Scc --noconfirm"
        }
        default {error "no package tool for the base $base"}
    }
}

# The image of the tool that makes an ext4 file from a tar stream.
proc mkfs_image {} {
    global ctool platform
    set tag ztk-stacks/mkfs:1
    if {[catch {exec $ctool image inspect $tag >/dev/null 2>@1}]} {
        set cid ztk-stacks-mkfs
        catch {exec $ctool rm -f $cid}
        run $ctool run --name $cid --platform $platform alpine:3.21 apk add --no-cache e2fsprogs
        run $ctool commit $cid $tag
        exec $ctool rm $cid
    }
    return $tag
}

# The root disk of one stack: the container image of its definition,
# exported, with the agent at /sbin/ztcl-agent, as a read-only ext4 file.
proc rootfs {name agentdir} {
    global stacks arch opt ctool platform
    set s [dict get $stacks $name]
    set base [stack_base $s]
    set key [string range [sha256 "$arch $base [dict get $s packages] [dict get $s setup] [readfile $agentdir/ztcl-agent]"] 0 15]
    set img $opt(cache)/root-$name-$key.ext4
    if {[file exists $img]} {return $img}
    foreach old [glob -nocomplain $opt(cache)/root-$name-*.ext4] {file delete $old}
    say "building the root of $name from $base ($key)"
    # A container of the base runs the install, and its file system is
    # the root: no image and no build cache stay behind.
    set sh "set -e\n[install_line $base [dict get $s packages]]\n"
    if {[dict get $s setup] ne ""} {append sh "[dict get $s setup]\n"}
    # The mount points of the agent and of the run, and a machine id for D-Bus.
    append sh "mkdir -p /mnt /run /tmp /var/tmp /root /etc\n"
    append sh "test -s /etc/machine-id || cat /proc/sys/kernel/random/uuid | tr -d - > /etc/machine-id\n"
    set cid ztk-stacks-$name-$key
    catch {exec $ctool rm -f $cid}
    run $ctool run --name $cid --platform $platform $base sh -c $sh
    set mk [mkfs_image]
    set script [join [list \
        "set -e" \
        "mkdir /r" \
        "tar -x -C /r" \
        "cp /agent/ztcl-agent /r/sbin/ztcl-agent" \
        "rm -rf /r/usr/share/doc/* /r/usr/share/man/* /r/var/cache/* /r/.dockerenv" \
        "size=\$(du -sm /r | cut -f1)" \
        "mkfs.ext4 -q -F -d /r -L root -m 0 -O ^has_journal -E root_owner=0:0 /out/new.ext4 \$((size * 11 / 10 + 128))M" \
        "chown [exec id -u]:[exec id -g] /out/new.ext4" \
        ] "\n"]
    try {
        exec $ctool export $cid | $ctool run --rm -i --platform $platform -v $opt(cache):/out -v $agentdir:/agent:ro $mk sh -c $script >@stderr 2>@stderr
    } finally {
        catch {exec $ctool rm $cid}
    }
    file rename -force $opt(cache)/new.ext4 $img
    return $img
}

set names {}
foreach n [selected] {
    if {$arch in [dict get $stacks $n arches]} {
        lappend names $n
    } else {
        say "$n: no packages for $arch ([dict get $stacks $n note])"
    }
}
if {$ctool eq ""} {say "no docker or podman: the build needs one"; exit 2}
set t0 [clock milliseconds]
set kernel [kernel]
set agentdir [agent]
set disks {}
foreach n $names {dict set disks $n [rootfs $n $agentdir]}
say "build: [expr {([clock milliseconds] - $t0) / 1000.0}] s"
if {$cmd eq "build"} exit

# ---- The runs ----

if {![file exists $opt(ztk)]} {say "no ztk program at $opt(ztk)"; exit 2}
# The share of each run: ztk, the app, the goldens, and the results.
set share $opt(out)/share
file delete -force $share
file mkdir $share/out
file copy -force $opt(ztk) $share/ztk
file copy -force $sdir/app.tcl $share/app.tcl
file mkdir $share/golden
foreach g [glob -nocomplain $sdir/golden/*.png] {file copy -force $g $share/golden/}

set path /usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
set baseenv [list PATH=$path HOME=/root XDG_RUNTIME_DIR=/tmp/xdg \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/tmp/xdg/bus LANG=C.UTF-8 \
    LIBGL_ALWAYS_SOFTWARE=1]

proc gx {vm cmdline {env {}} {timeout 30000}} {
    # A sh command line in the guest. It gives the dict of ztcl::vm exec.
    ztcl::vm exec $vm -env [concat $::baseenv $env] -timeout $timeout /bin/sh -c $cmdline
}
proc shq {s} {
    # A word of sh: single quotes, with each quote of the text closed and opened.
    return '[string map {' '\\''} $s]'
}
proc tailtext {text n} {
    return [join [lrange [split [string trim $text] \n] end-[expr {$n - 1}] end] " | "]
}

# Starts the server of a stack at one scale, and waits for its socket.
# It gives the environment of a client, or an error with the log.
proc server_start {vm s scale} {
    set comp [string map [list {$SCALE} $scale] [dict get $s compositor]]
    gx $vm "rm -rf /tmp/xdg/wayland-* /tmp/.X11-unix/X1 /tmp/.X1-lock; :"
    gx $vm "cd /tmp && (setsid sh -c [shq "exec env $comp"] > /tmp/server-$scale.log 2>&1 < /dev/null & echo \$! > /tmp/server.pid)"
    # A server that starts a second server waits `settle` ms first.
    after [dict get $s settle]
    for {set i 0} {$i < 400} {incr i} {
        if {[dict get $s display] eq "x11"} {
            set r [gx $vm "test -S /tmp/.X11-unix/X1 && echo :1"]
            if {[dict get $r exit] == 0} {return [server_alive $vm $scale [list DISPLAY=:1]]}
        } else {
            # The newest socket: a nested server has the last one.
            set r [gx $vm "cd /tmp/xdg && for f in \$(ls -t); do case \$f in wayland-*.lock) ;; wayland-*) test -S \$f && echo \$f && exit 0;; esac; done; exit 1"]
            if {[dict get $r exit] == 0} {return [server_alive $vm $scale [list WAYLAND_DISPLAY=[string trim [dict get $r stdout]]]]}
        }
        set r [gx $vm "kill -0 \$(cat /tmp/server.pid) 2>/dev/null"]
        if {[dict get $r exit] != 0} break
        after 50
    }
    set log [dict get [gx $vm "cat /tmp/server-$scale.log"] stdout]
    error "the server did not start: [tailtext $log 3]"
}
# A server that made its socket and then stopped is no server: wait a
# short time and check the process again.
proc server_alive {vm scale env} {
    after 300
    set r [gx $vm "kill -0 \$(cat /tmp/server.pid) 2>/dev/null"]
    if {[dict get $r exit] == 0} {return $env}
    set log [dict get [gx $vm "cat /tmp/server-$scale.log"] stdout]
    error "the server stopped: [tailtext $log 3]"
}
proc server_stop {vm} {
    gx $vm "p=\$(cat /tmp/server.pid); kill -TERM -\$p \$p 2>/dev/null; for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 \$p 2>/dev/null || exit 0; sleep 0.1; done; kill -KILL -\$p \$p 2>/dev/null; :"
}

# The limit of one run of the app, in seconds.
set app_limit 20

# A sh script that runs a command line and stops it after `secs` seconds.
# It needs only sh and sleep: `ztcl::vm exec` does not search the PATH,
# and a guest can have no `timeout`. The watcher holds no output, so the
# exec ends with the command.
proc limited {secs cmdline} {
    return [string map [list @S $secs @C $cmdline] {@C & p=$!
(i=0; while [ $i -lt @S ]; do sleep 1; kill -0 $p 2>/dev/null || exit; i=$((i+1)); done
 kill -TERM $p; sleep 2; kill -KILL $p) >/dev/null 2>&1 </dev/null &
wait $p}]
}

# One run of the app. It gives a dict: each check of the app with its
# state and detail, and `renderer` from the stderr of ztk.
proc app_run {vm s scale cenv tag extra} {
    lassign [dict get $s clipboard] get set
    set env [concat $cenv [list STACK_SCALE=$scale STACK_GOLDEN=/mnt/share/golden \
        STACK_OUT=/mnt/share/out STACK_TAG=$tag STACK_NAME=[dict get $s name] \
        STACK_CLIP_GET=$get STACK_CLIP_SET=$set ZTK_RENDER_DEBUG=1] $extra]
    # ztk waits as long as the compositor holds the connection, so the run
    # has a limit of its own, below the limit of the guest. The output of
    # a stopped run then says how far it came.
    set t0 [clock milliseconds]
    if {[catch {ztcl::vm exec $vm -env [concat $::baseenv $env] -timeout 60000 -cwd /tmp \
            /bin/sh -c [limited $::app_limit {/mnt/share/ztk --allow file,exec /mnt/share/app.tcl}]} r]} {
        return [dict create exit -1 fellback 0 renderer [list cpu ""] error $r]
    }
    writefile $::share/out/$tag.stderr [dict get $r stderr]
    writefile $::share/out/$tag.stdout [dict get $r stdout]
    set res [dict create exit [dict get $r exit]]
    foreach line [split [dict get $r stdout] \n] {
        if {[regexp {^result (\S+) (\S+) ?(.*)$} $line -> k st d]} {
            dict set res $k [list $st $d]
        }
    }
    set err [dict get $r stderr]
    if {[regexp {ztk: the GPU renderer: ([^\n]+)} $err -> dev]} {
        dict set res renderer [list gpu [string trim $dev]]
    } elseif {[regexp {ztk: the CPU renderer: ([^\n]+)} $err -> why]} {
        dict set res renderer [list cpu $why]
    } else {
        dict set res renderer [list cpu ""]
    }
    dict set res fellback [regexp {a Vulkan draw failed} $err]
    if {[dict get $r exit] != 0 || ![dict exists $res frames]} {
        set how "ztk exit [dict get $r exit]"
        if {[clock milliseconds] - $t0 >= $::app_limit * 1000} {set how "ztk stopped after $::app_limit s"}
        dict set res error "$how: [tailtext $err 2]"
    }
    return $res
}

# The state of one check over the runs: fail when a run fails, pass when
# a run passes, else skip.
proc merge_state {runs key} {
    set st skip
    set detail ""
    foreach r $runs {
        if {![dict exists $r $key]} continue
        lassign [dict get $r $key] s d
        if {$s eq "fail"} {return [list fail $d]}
        if {$s eq "pass"} {set st pass; set detail $d}
        if {$st eq "skip" && $detail eq ""} {set detail $d}
    }
    return [list $st $detail]
}

# Tests one stack. It gives the row of the table as a dict.
proc stack_test {name} {
    global stacks disks kernel share opt
    set s [dict get $stacks $name]
    set t0 [clock milliseconds]
    set row [dict create stack $name server ? result fail time 0]
    set vm [ztcl::vm create -kernel $kernel \
        -cmdline "root=/dev/vda ro rootfstype=ext4 init=/sbin/ztcl-agent console=hvc0 quiet" \
        -disk [list [dict get $disks $name]] -memory [dict get $s memory] -cpus [dict get $s cpus] \
        -share [list $share /mnt/share rw]]
    try {
        ztcl::vm start $vm
        # /dev of the guest is a devtmpfs with no shm folder. shm_open needs
        # one: with none, sway has no buffers and refuses its scale.
        gx $vm {mkdir -p /dev/shm && mount -t tmpfs -o mode=1777 shm /dev/shm && mount -t tmpfs run /run && mount -t tmpfs vtmp /var/tmp && mount -t tmpfs home /root && mkdir -p /tmp/xdg /run/dbus /tmp/.X11-unix && chmod 700 /tmp/xdg && chmod 1777 /tmp/.X11-unix}
        gx $vm {dbus-daemon --session --address=unix:path=/tmp/xdg/bus --fork --nopidfile >/dev/null 2>&1; :}
        dict set row server [string trim [dict get [gx $vm "[dict get $s version] 2>&1"] stdout]]
        set runs {}
        foreach scale [dict get $s scales] {
            if {[catch {server_start $vm $s $scale} cenv]} {
                catch {writefile $opt(out)/$name-server-$scale.log [dict get [gx $vm "cat /tmp/server-$scale.log"] stdout]}
                dict lappend row errors "scale $scale: $cenv"
                dict set row scale$scale [list fail $cenv]
                continue
            }
            set r [app_run $vm $s $scale $cenv $name-$scale {}]
            lappend runs $r
            dict set row scale$scale [merge_state [list $r] scale]
            if {[dict exists $r error]} {
                dict lappend row errors "scale $scale: [dict get $r error]"
                dict set row scale$scale [list fail [dict get $r error]]
            }
            if {$scale == 1} {
                dict set row renderer [dict get $r renderer]
                # The CPU fallback: each dma-buf fails as a refused import.
                if {[lindex [dict get $r renderer] 0] eq "gpu"} {
                    set f [app_run $vm $s 1 $cenv $name-fallback {ZTK_DMABUF_FAIL=1}]
                    set ok [expr {[dict get $f fellback] && [lindex [merge_state [list $f] frames] 0] eq "pass" && [lindex [merge_state [list $f] golden] 0] ne "fail"}]
                    dict set row fallback [expr {$ok ? "pass" : "fail"}]
                } else {
                    dict set row fallback skip
                }
            }
            catch {writefile $opt(out)/$name-server-$scale.log [dict get [gx $vm "cat /tmp/server-$scale.log"] stdout]}
            server_stop $vm
        }
        foreach k {frames golden clipboard cursor} {
            dict set row $k [merge_state $runs $k]
        }
        set fails {}
        foreach k {frames golden clipboard cursor} {
            if {[lindex [dict get $row $k] 0] eq "fail"} {lappend fails $k}
        }
        foreach scale {1 2} {
            if {[dict exists $row scale$scale] && [lindex [dict get $row scale$scale] 0] eq "fail"} {lappend fails scale$scale}
        }
        if {[dict exists $row fallback] && [dict get $row fallback] eq "fail"} {lappend fails fallback}
        if {[llength $runs] == 0} {lappend fails server}
        dict set row result [expr {[llength $fails] ? "fail: [join $fails ,]" : "pass"}]
    } on error {msg} {
        dict lappend row errors $msg
        dict set row result "fail: guest"
    } finally {
        catch {ztcl::vm delete $vm}
    }
    dict set row time [expr {([clock milliseconds] - $t0) / 1000.0}]
    return $row
}

set rows {}
foreach n $names {
    say "testing $n"
    set row [stack_test $n]
    lappend rows $row
    # One result line for each stack.
    set line "$n: [dict get $row result] in [dict get $row time] s"
    if {[dict exists $row errors]} {append line " -- [join [dict get $row errors] {; }]"}
    puts $line
    flush stdout
}

# Goldens from the pictures of the first stack.
if {$opt(golden) && [llength $names]} {
    file mkdir $sdir/golden
    foreach scale {1 2} {
        foreach n $names {
            set p $share/out/$n-$scale.png
            if {[file exists $p]} {
                file copy -force $p $sdir/golden/golden-$scale.png
                say "golden: $sdir/golden/golden-$scale.png from $n"
                break
            }
        }
    }
}

# The table: results.md and results.tsv in the out folder, and stdout.
proc cell {row key} {
    if {![dict exists $row $key]} {return "n/a"}
    set v [dict get $row $key]
    if {$key in {stack server result time}} {return $v}
    if {[llength $v] == 2 && [lindex $v 0] in {pass fail skip gpu cpu}} {
        lassign $v st d
        if {$st eq "pass"} {return pass}
        if {$st eq "gpu"} {return "gpu"}
        if {$st eq "cpu"} {return [expr {$d eq "" ? "cpu" : "cpu: $d"}]}
        return [expr {$d eq "" ? $st : "$st: $d"}]
    }
    return $v
}
set cols {stack server result frames golden clipboard cursor scale1 scale2 renderer fallback time}
set md "| [join $cols { | }] |\n|[string repeat ---| [llength $cols]]\n"
set tsv "[join $cols \t]\n"
foreach row $rows {
    set cells {}
    foreach c $cols {
        set v [cell $row $c]
        if {$c eq "time"} {set v "$v s"}
        lappend cells [string map {| / \n " "} $v]
    }
    append md "| [join $cells { | }] |\n"
    append tsv "[join $cells \t]\n"
}
writefile $opt(out)/results.md $md
writefile $opt(out)/results.tsv $tsv
# The copy of ztk is large: the results keep only the pictures and logs.
file delete $share/ztk
puts ""
puts -nonewline $md
say "total: [expr {([clock milliseconds] - $t0) / 1000.0}] s; results in $opt(out)"
foreach row $rows {
    if {[dict get $row result] ne "pass"} {exit 1}
}
