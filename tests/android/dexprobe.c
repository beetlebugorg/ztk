// A native activity that checks the classes of classes.dex of ztk bundle
// (src/bundle/dexztk.zig) on a device: it loads org.ztk.Listener,
// org.ztk.Adapter, and org.ztk.Back through the class loader of the
// activity, registers the native methods of Listener, gives the window
// back to the views of Android (NativeActivity takes its surface), and
// shows a Button, a Switch, and a ListView of three rows with the
// listeners and the adapter. Each call of a native method goes to the
// log (tag ztk-dex), for tests/android-dex.sh.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <android/log.h>
#include <android/native_activity.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define LOG(...) __android_log_print(ANDROID_LOG_INFO, "ztk-dex", __VA_ARGS__)

static jclass listener_cls, adapter_cls;

static void fire(JNIEnv *env, jclass c, jlong id, jint what, jobject obj, jlong n) {
    (void)env; (void)c;
    LOG("fire id %lld what %d obj %s n %lld", (long long)id, what, obj ? "yes" : "null", (long long)n);
    // surfaceCreated (what 20): the surface of a SurfaceView, filled by
    // native code, as the Tk surface of a screen of native views would be.
    if (what == 20 && obj) {
        jclass hc = (*env)->GetObjectClass(env, obj);
        jobject surface = (*env)->CallObjectMethod(env, obj, (*env)->GetMethodID(env, hc, "getSurface", "()Landroid/view/Surface;"));
        ANativeWindow *w = ANativeWindow_fromSurface(env, surface);
        if (!w) return;
        ANativeWindow_setBuffersGeometry(w, 0, 0, WINDOW_FORMAT_RGBA_8888);
        ANativeWindow_Buffer buf;
        if (ANativeWindow_lock(w, &buf, NULL) == 0) {
            for (int y = 0; y < buf.height; y++) {
                uint32_t *row = (uint32_t *)buf.bits + y * buf.stride;
                for (int x = 0; x < buf.width; x++) row[x] = 0xff8a4b1e;
            }
            ANativeWindow_unlockAndPost(w);
            LOG("surface filled %dx%d", buf.width, buf.height);
        }
        ANativeWindow_release(w);
    }
}

static jboolean fireZ(JNIEnv *env, jclass c, jlong id, jint what, jobject obj, jlong n) {
    fire(env, c, id, what, obj, n);
    return JNI_TRUE;
}

static jint count(JNIEnv *env, jclass c, jlong id) {
    (void)env; (void)c;
    LOG("count id %lld", (long long)id);
    return 3;
}

static jobject activity_obj;

static jobject view(JNIEnv *env, jclass c, jlong id, jint pos, jobject convert, jobject parent) {
    (void)c; (void)parent;
    LOG("view id %lld pos %d convert %s", (long long)id, pos, convert ? "yes" : "null");
    jclass tv = (*env)->FindClass(env, "android/widget/TextView");
    jobject v = convert;
    if (!v) v = (*env)->NewObject(env, tv, (*env)->GetMethodID(env, tv, "<init>", "(Landroid/content/Context;)V"), activity_obj);
    char buf[32];
    snprintf(buf, sizeof buf, "Row %d", pos);
    (*env)->CallVoidMethod(env, v, (*env)->GetMethodID(env, tv, "setText", "(Ljava/lang/CharSequence;)V"), (*env)->NewStringUTF(env, buf));
    (*env)->CallVoidMethod(env, v, (*env)->GetMethodID(env, tv, "setTextSize", "(F)V"), 22.0f);
    (*env)->CallVoidMethod(env, v, (*env)->GetMethodID(env, tv, "setPadding", "(IIII)V"), 48, 32, 48, 32);
    return v;
}

static int failed(JNIEnv *env, const char *what) {
    if (!(*env)->ExceptionCheck(env)) return 0;
    LOG("FAIL %s", what);
    (*env)->ExceptionDescribe(env);
    (*env)->ExceptionClear(env);
    return 1;
}

static jclass load(JNIEnv *env, jobject loader, const char *name) {
    jclass cl = (*env)->FindClass(env, "java/lang/ClassLoader");
    jmethodID lc = (*env)->GetMethodID(env, cl, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
    jobject c = (*env)->CallObjectMethod(env, loader, lc, (*env)->NewStringUTF(env, name));
    if (failed(env, name)) return NULL;
    LOG("loaded %s", name);
    return (jclass)(*env)->NewGlobalRef(env, c);
}

static jobject make(JNIEnv *env, const char *cls, jobject ctx) {
    jclass c = (*env)->FindClass(env, cls);
    return (*env)->NewObject(env, c, (*env)->GetMethodID(env, c, "<init>", "(Landroid/content/Context;)V"), ctx);
}

static jobject listen(JNIEnv *env, jclass c, jlong id) {
    return (*env)->NewObject(env, c, (*env)->GetMethodID(env, c, "<init>", "(J)V"), id);
}

static void call(JNIEnv *env, jobject o, const char *name, const char *sig, jobject arg) {
    jclass c = (*env)->GetObjectClass(env, o);
    (*env)->CallVoidMethod(env, o, (*env)->GetMethodID(env, c, name, sig), arg);
    failed(env, name);
}

void ANativeActivity_onCreate(ANativeActivity *activity, void *saved, size_t saved_size) {
    (void)saved; (void)saved_size;
    JNIEnv *env = activity->env;
    jobject act = activity->clazz;
    activity_obj = (*env)->NewGlobalRef(env, act);
    jclass ac = (*env)->GetObjectClass(env, act);
    jobject loader = (*env)->CallObjectMethod(env, act, (*env)->GetMethodID(env, ac, "getClassLoader", "()Ljava/lang/ClassLoader;"));
    listener_cls = load(env, loader, "org.ztk.Listener");
    adapter_cls = load(env, loader, "org.ztk.Adapter");
    jclass ver = (*env)->FindClass(env, "android/os/Build$VERSION");
    jint sdk = (*env)->GetStaticIntField(env, ver, (*env)->GetStaticFieldID(env, ver, "SDK_INT", "I"));
    if (sdk >= 33) load(env, loader, "org.ztk.Back");
    if (!listener_cls || !adapter_cls) return;
    JNINativeMethod lm[] = {
        {"fire", "(JILjava/lang/Object;J)V", (void *)fire},
        {"fireZ", "(JILjava/lang/Object;J)Z", (void *)fireZ},
    };
    JNINativeMethod am[] = {
        {"count", "(J)I", (void *)count},
        {"view", "(JILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;", (void *)view},
    };
    if ((*env)->RegisterNatives(env, listener_cls, lm, 2) != 0 || (*env)->RegisterNatives(env, adapter_cls, am, 2) != 0) {
        failed(env, "RegisterNatives");
        return;
    }
    LOG("registered");
    // NativeActivity took the surface and the input queue of its window;
    // the views get them back.
    jobject win = (*env)->CallObjectMethod(env, act, (*env)->GetMethodID(env, ac, "getWindow", "()Landroid/view/Window;"));
    jclass wc = (*env)->GetObjectClass(env, win);
    (*env)->CallVoidMethod(env, win, (*env)->GetMethodID(env, wc, "takeSurface", "(Landroid/view/SurfaceHolder$Callback2;)V"), NULL);
    (*env)->CallVoidMethod(env, win, (*env)->GetMethodID(env, wc, "takeInputQueue", "(Landroid/view/InputQueue$Callback;)V"), NULL);
    failed(env, "take");
    // The views take the theme of the device in light and dark (Android 10).
    jclass rs = (*env)->FindClass(env, "android/R$style");
    jint theme = (*env)->GetStaticIntField(env, rs, (*env)->GetStaticFieldID(env, rs, "Theme_DeviceDefault_DayNight", "I"));
    jclass tw = (*env)->FindClass(env, "android/view/ContextThemeWrapper");
    jobject ctx = (*env)->NewObject(env, tw, (*env)->GetMethodID(env, tw, "<init>", "(Landroid/content/Context;I)V"), act, theme);
    failed(env, "theme");
    LOG("theme DeviceDefault.DayNight 0x%08x", theme);
    activity_obj = (*env)->NewGlobalRef(env, ctx);
    jobject col = make(env, "android/widget/LinearLayout", ctx);
    jclass colc = (*env)->GetObjectClass(env, col);
    (*env)->CallVoidMethod(env, col, (*env)->GetMethodID(env, colc, "setOrientation", "(I)V"), 1);
    (*env)->CallVoidMethod(env, col, (*env)->GetMethodID(env, colc, "setPadding", "(IIII)V"), 48, 160, 48, 48);
    jobject b = make(env, "android/widget/Button", ctx);
    jclass bc = (*env)->GetObjectClass(env, b);
    (*env)->CallVoidMethod(env, b, (*env)->GetMethodID(env, bc, "setText", "(Ljava/lang/CharSequence;)V"), (*env)->NewStringUTF(env, "Tap me"));
    call(env, b, "setOnClickListener", "(Landroid/view/View$OnClickListener;)V", listen(env, listener_cls, 42));
    jobject s = make(env, "android/widget/Switch", ctx);
    jclass sc = (*env)->GetObjectClass(env, s);
    (*env)->CallVoidMethod(env, s, (*env)->GetMethodID(env, sc, "setText", "(Ljava/lang/CharSequence;)V"), (*env)->NewStringUTF(env, "Wi-Fi"));
    call(env, s, "setOnCheckedChangeListener", "(Landroid/widget/CompoundButton$OnCheckedChangeListener;)V", listen(env, listener_cls, 43));
    jobject lv = make(env, "android/widget/ListView", ctx);
    jobject ad = (*env)->NewObject(env, adapter_cls, (*env)->GetMethodID(env, adapter_cls, "<init>", "(J)V"), (jlong)44);
    failed(env, "new Adapter");
    call(env, lv, "setAdapter", "(Landroid/widget/ListAdapter;)V", ad);
    call(env, lv, "setOnItemClickListener", "(Landroid/widget/AdapterView$OnItemClickListener;)V", listen(env, listener_cls, 45));
    jmethodID add = (*env)->GetMethodID(env, colc, "addView", "(Landroid/view/View;)V");
    (*env)->CallVoidMethod(env, col, add, b);
    (*env)->CallVoidMethod(env, col, add, s);
    // A SurfaceView of 400 px, which native code fills.
    jobject sv = make(env, "android/view/SurfaceView", ctx);
    jclass svc = (*env)->GetObjectClass(env, sv);
    jobject holder = (*env)->CallObjectMethod(env, sv, (*env)->GetMethodID(env, svc, "getHolder", "()Landroid/view/SurfaceHolder;"));
    call(env, holder, "addCallback", "(Landroid/view/SurfaceHolder$Callback;)V", listen(env, listener_cls, 46));
    (*env)->CallVoidMethod(env, col, (*env)->GetMethodID(env, colc, "addView", "(Landroid/view/View;II)V"), sv, -1, 400);
    failed(env, "SurfaceView");
    (*env)->CallVoidMethod(env, col, add, lv);
    failed(env, "addView");
    (*env)->CallVoidMethod(env, act, (*env)->GetMethodID(env, ac, "setContentView", "(Landroid/view/View;)V"), col);
    failed(env, "setContentView");
    // The theme of an app with Java code has an action bar, and with the
    // edge-to-edge of targetSdk 35 and later it covers the top of the
    // content, where the Button is (ztk#1907). The views of ztk show in a
    // dialog with no title; the probe hides the bar.
    jobject bar = (*env)->CallObjectMethod(env, act, (*env)->GetMethodID(env, ac, "getActionBar", "()Landroid/app/ActionBar;"));
    if (!failed(env, "getActionBar") && bar) {
        jclass barc = (*env)->GetObjectClass(env, bar);
        (*env)->CallVoidMethod(env, bar, (*env)->GetMethodID(env, barc, "hide", "()V"));
    }
    if (!failed(env, "hide")) LOG("views shown");
}
