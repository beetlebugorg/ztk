/* The C part of the Android commands of the package `demo`: it calls
 * snprintf of the C library of the NDK, so a build of the package shows
 * that its C code finds the headers and the library of Android.
 * Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause */
#include <stdio.h>

int demo_format(char *buf, size_t len, int n) {
    return snprintf(buf, len, "c%d", n * 2);
}
