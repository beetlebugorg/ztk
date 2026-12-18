# Loads the parts of the Workshop that need no window.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set dir [file dirname [info script]]
foreach f {proto icon art qr pair pairscreen store ai runner session} { source [file join $dir $f.tcl] }
unset dir f
