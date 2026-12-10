/*
 * A native activity for tests/android-apk.sh: it fills its window with
 * one color (red 0x1e, green 0x4b, blue 0x8a) at each window and each
 * redraw, and writes assets/ztk.conf to the log, read through the asset
 * manager of the activity. It checks the APK of `ztk bundle -o Name.apk`
 * before ztk has an Android runtime.
 *
 * Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include <android/asset_manager.h>
#include <android/log.h>
#include <android/native_activity.h>
#include <android/native_window.h>
#include <stdint.h>

#define TAG "ztk-apk-test"

static void
fill(ANativeWindow *w)
{
    ANativeWindow_Buffer b;
    ANativeWindow_setBuffersGeometry(w, 0, 0, WINDOW_FORMAT_RGBA_8888);
    if (ANativeWindow_lock(w, &b, NULL) != 0) {
	__android_log_print(ANDROID_LOG_ERROR, TAG, "lock failed");
	return;
    }
    uint32_t *p = b.bits;
    for (int32_t y = 0; y < b.height; y++) {
	for (int32_t x = 0; x < b.width; x++) {
	    p[y * b.stride + x] = 0xff8a4b1eu; /* A B G R in memory order R G B A */
	}
    }
    ANativeWindow_unlockAndPost(w);
    __android_log_print(ANDROID_LOG_INFO, TAG, "filled %dx%d", b.width, b.height);
}

static void
onWindow(ANativeActivity *a, ANativeWindow *w)
{
    (void)a;
    fill(w);
}

void
ANativeActivity_onCreate(ANativeActivity *a, void *state, size_t len)
{
    (void)state;
    (void)len;
    a->callbacks->onNativeWindowCreated = onWindow;
    a->callbacks->onNativeWindowRedrawNeeded = onWindow;
    AAsset *conf = AAssetManager_open(a->assetManager, "ztk.conf", AASSET_MODE_BUFFER);
    if (conf == NULL) {
	__android_log_print(ANDROID_LOG_ERROR, TAG, "no assets/ztk.conf");
	return;
    }
    __android_log_print(ANDROID_LOG_INFO, TAG, "conf: %.*s", (int)AAsset_getLength(conf), (const char *)AAsset_getBuffer(conf));
    AAsset_close(conf);
}
