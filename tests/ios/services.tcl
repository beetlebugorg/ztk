# The test app of tests/ios-services.sh: the clipboard of iOS
# (src/platform/ios/clipboard.zig) and ztcl::open
# (src/platform/ios/openurl.zig). It writes each result, then
# "services: done". The script checks the pasteboard of the Simulator.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

ttk::label .l -text "Services"
pack .l -padx 20 -pady 60
after 500 {
    clipboard clear
    clipboard append "from ztk"
    puts "services: own [clipboard get]"
    puts "services: open-file [catch {ztcl::open /missing.txt}]"
    puts "services: open-scheme [catch {ztcl::open ftp://example.com} m] $m"
    puts "services: open-url [catch {ztcl::open https://example.com} m]$m"
    puts "services: done"
}
