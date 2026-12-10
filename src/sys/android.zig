//! The C API of the Android NDK that the Android backend uses: the native
//! activity, the native window, the input queue and its events, the
//! looper, the asset manager, the configuration, and the log. Each
//! declaration follows the public headers of the NDK (android/*.h) and
//! the libraries of the system (libandroid.so, liblog.so). The structs
//! are the stable ABI of those headers; the opaque types are pointers.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

pub const ANativeWindow = opaque {};
pub const AInputQueue = opaque {};
pub const AInputEvent = opaque {};
pub const ALooper = opaque {};
pub const AAssetManager = opaque {};
pub const AAsset = opaque {};
pub const AConfiguration = opaque {};

pub const ARect = extern struct { left: i32, top: i32, right: i32, bottom: i32 };

pub const ANativeActivityCallbacks = extern struct {
    onStart: ?*const fn (*ANativeActivity) callconv(.c) void = null,
    onResume: ?*const fn (*ANativeActivity) callconv(.c) void = null,
    onSaveInstanceState: ?*const fn (*ANativeActivity, *usize) callconv(.c) ?*anyopaque = null,
    onPause: ?*const fn (*ANativeActivity) callconv(.c) void = null,
    onStop: ?*const fn (*ANativeActivity) callconv(.c) void = null,
    onDestroy: ?*const fn (*ANativeActivity) callconv(.c) void = null,
    onWindowFocusChanged: ?*const fn (*ANativeActivity, c_int) callconv(.c) void = null,
    onNativeWindowCreated: ?*const fn (*ANativeActivity, *ANativeWindow) callconv(.c) void = null,
    onNativeWindowResized: ?*const fn (*ANativeActivity, *ANativeWindow) callconv(.c) void = null,
    onNativeWindowRedrawNeeded: ?*const fn (*ANativeActivity, *ANativeWindow) callconv(.c) void = null,
    onNativeWindowDestroyed: ?*const fn (*ANativeActivity, *ANativeWindow) callconv(.c) void = null,
    onInputQueueCreated: ?*const fn (*ANativeActivity, *AInputQueue) callconv(.c) void = null,
    onInputQueueDestroyed: ?*const fn (*ANativeActivity, *AInputQueue) callconv(.c) void = null,
    onContentRectChanged: ?*const fn (*ANativeActivity, *const ARect) callconv(.c) void = null,
    onConfigurationChanged: ?*const fn (*ANativeActivity) callconv(.c) void = null,
    onLowMemory: ?*const fn (*ANativeActivity) callconv(.c) void = null,
};

pub const ANativeActivity = extern struct {
    callbacks: *ANativeActivityCallbacks,
    vm: ?*anyopaque,
    env: ?*anyopaque,
    clazz: ?*anyopaque,
    internalDataPath: ?[*:0]const u8,
    externalDataPath: ?[*:0]const u8,
    sdkVersion: i32,
    instance: ?*anyopaque,
    assetManager: *AAssetManager,
    obbPath: ?[*:0]const u8,
};

pub const ANativeWindow_Buffer = extern struct {
    width: i32,
    height: i32,
    stride: i32,
    format: i32,
    bits: ?*anyopaque,
    reserved: [6]u32,
};

pub const WINDOW_FORMAT_RGBA_8888 = 1;

pub extern fn ANativeWindow_acquire(w: *ANativeWindow) void;
pub extern fn ANativeWindow_release(w: *ANativeWindow) void;
pub extern fn ANativeWindow_getWidth(w: *ANativeWindow) i32;
pub extern fn ANativeWindow_getHeight(w: *ANativeWindow) i32;
pub extern fn ANativeWindow_setBuffersGeometry(w: *ANativeWindow, width: i32, height: i32, format: i32) i32;
pub extern fn ANativeWindow_lock(w: *ANativeWindow, out: *ANativeWindow_Buffer, dirty: ?*ARect) i32;
pub extern fn ANativeWindow_unlockAndPost(w: *ANativeWindow) i32;

pub extern fn ANativeActivity_finish(a: *ANativeActivity) void;
pub extern fn ANativeActivity_setWindowFlags(a: *ANativeActivity, add: u32, remove: u32) void;
pub extern fn ANativeActivity_showSoftInput(a: *ANativeActivity, flags: u32) void;
pub extern fn ANativeActivity_hideSoftInput(a: *ANativeActivity, flags: u32) void;

// The looper.
pub const ALOOPER_PREPARE_ALLOW_NON_CALLBACKS = 1;
pub const ALOOPER_POLL_WAKE = -1;
pub const ALOOPER_POLL_CALLBACK = -2;
pub const ALOOPER_POLL_TIMEOUT = -3;
pub const ALOOPER_POLL_ERROR = -4;
pub const ALOOPER_EVENT_INPUT = 1;
pub extern fn ALooper_prepare(opts: c_int) *ALooper;
pub extern fn ALooper_forThread() ?*ALooper;
pub extern fn ALooper_pollOnce(timeout_ms: c_int, out_fd: ?*c_int, out_events: ?*c_int, out_data: ?*?*anyopaque) c_int;
pub extern fn ALooper_addFd(l: *ALooper, fd: c_int, ident: c_int, events: c_int, callback: ?*const anyopaque, data: ?*anyopaque) c_int;
pub extern fn ALooper_wake(l: *ALooper) void;

// The sensors of the NDK (android/sensor.h).
pub const ASensorManager = opaque {};
pub const ASensor = opaque {};
pub const ASensorEventQueue = opaque {};
/// An event of a sensor: 104 bytes, with the values in `data`.
pub const ASensorEvent = extern struct {
    version: i32,
    sensor: i32,
    type: i32,
    reserved0: i32,
    /// Nanoseconds of the clock of `elapsedRealtimeNanos`.
    timestamp: i64,
    data: [16]f32,
    flags: u32,
    reserved1: [3]i32,
};
pub const ASENSOR_TYPE_ACCELEROMETER = 1;
pub const ASENSOR_TYPE_MAGNETIC_FIELD = 2;
pub const ASENSOR_TYPE_GYROSCOPE = 4;
pub const ASENSOR_TYPE_ROTATION_VECTOR = 11;
pub extern fn ASensorManager_getInstanceForPackage(package: ?[*:0]const u8) ?*ASensorManager;
pub extern fn ASensorManager_getDefaultSensor(m: *ASensorManager, kind: c_int) ?*const ASensor;
pub extern fn ASensorManager_createEventQueue(m: *ASensorManager, l: *ALooper, ident: c_int, callback: ?*const anyopaque, data: ?*anyopaque) ?*ASensorEventQueue;
pub extern fn ASensorManager_destroyEventQueue(m: *ASensorManager, q: *ASensorEventQueue) c_int;
pub extern fn ASensorEventQueue_enableSensor(q: *ASensorEventQueue, s: *const ASensor) c_int;
pub extern fn ASensorEventQueue_disableSensor(q: *ASensorEventQueue, s: *const ASensor) c_int;
pub extern fn ASensorEventQueue_setEventRate(q: *ASensorEventQueue, s: *const ASensor, usec: i32) c_int;
pub extern fn ASensorEventQueue_getEvents(q: *ASensorEventQueue, events: [*]ASensorEvent, count: usize) isize;

comptime {
    if (@sizeOf(ASensorEvent) != 104) @compileError("ASensorEvent is 104 bytes");
}

// The input queue and its events.
pub extern fn AInputQueue_attachLooper(q: *AInputQueue, l: *ALooper, ident: c_int, callback: ?*const anyopaque, data: ?*anyopaque) void;
pub extern fn AInputQueue_detachLooper(q: *AInputQueue) void;
pub extern fn AInputQueue_getEvent(q: *AInputQueue, out: *?*AInputEvent) i32;
pub extern fn AInputQueue_preDispatchEvent(q: *AInputQueue, e: *AInputEvent) i32;
pub extern fn AInputQueue_finishEvent(q: *AInputQueue, e: *AInputEvent, handled: c_int) void;

pub const AINPUT_EVENT_TYPE_KEY = 1;
pub const AINPUT_EVENT_TYPE_MOTION = 2;
pub extern fn AInputEvent_getType(e: *const AInputEvent) i32;

pub const AKEY_EVENT_ACTION_DOWN = 0;
pub const AKEY_EVENT_ACTION_UP = 1;
pub extern fn AKeyEvent_getAction(e: *const AInputEvent) i32;
pub extern fn AKeyEvent_getKeyCode(e: *const AInputEvent) i32;
pub extern fn AKeyEvent_getMetaState(e: *const AInputEvent) i32;
pub extern fn AKeyEvent_getRepeatCount(e: *const AInputEvent) i32;

pub const AMOTION_EVENT_ACTION_MASK = 0xff;
pub const AMOTION_EVENT_ACTION_POINTER_INDEX_MASK = 0xff00;
pub const AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT = 8;
pub const AMOTION_EVENT_ACTION_DOWN = 0;
pub const AMOTION_EVENT_ACTION_UP = 1;
pub const AMOTION_EVENT_ACTION_MOVE = 2;
pub const AMOTION_EVENT_ACTION_CANCEL = 3;
pub const AMOTION_EVENT_ACTION_POINTER_DOWN = 5;
pub const AMOTION_EVENT_ACTION_POINTER_UP = 6;
pub extern fn AMotionEvent_getAction(e: *const AInputEvent) i32;
pub extern fn AMotionEvent_getPointerCount(e: *const AInputEvent) usize;
pub extern fn AMotionEvent_getPointerId(e: *const AInputEvent, i: usize) i32;
pub extern fn AMotionEvent_getX(e: *const AInputEvent, i: usize) f32;
pub extern fn AMotionEvent_getY(e: *const AInputEvent, i: usize) f32;
pub extern fn AMotionEvent_getPressure(e: *const AInputEvent, i: usize) f32;
pub extern fn AMotionEvent_getEventTime(e: *const AInputEvent) i64;

// The assets of the APK.
pub const AASSET_MODE_BUFFER = 3;
pub extern fn AAssetManager_open(m: *AAssetManager, name: [*:0]const u8, mode: c_int) ?*AAsset;
pub extern fn AAsset_getBuffer(a: *AAsset) ?*const anyopaque;
pub extern fn AAsset_getLength(a: *AAsset) i64;
pub extern fn AAsset_close(a: *AAsset) void;

// The configuration of the activity.
pub extern fn AConfiguration_new() *AConfiguration;
pub extern fn AConfiguration_delete(c: *AConfiguration) void;
pub extern fn AConfiguration_fromAssetManager(c: *AConfiguration, m: *AAssetManager) void;
pub extern fn AConfiguration_getDensity(c: *AConfiguration) i32;
pub extern fn AConfiguration_getUiModeNight(c: *AConfiguration) i32;
pub const ACONFIGURATION_UI_MODE_NIGHT_YES = 2;

// JNI: the function tables of a `JavaVM` and a `JNIEnv` (jni.h). An entry
// is an index into the table; the calls with a `jvalue` array (`...A`)
// are not variadic.
pub const jobject = ?*anyopaque;
pub const jmethodID = ?*anyopaque;
pub const jfieldID = ?*anyopaque;
pub const jvalue = extern union { i: i32, j: i64, f: f32, l: jobject };
pub const JNIEnv = *const [232]?*const anyopaque;
pub const JavaVM = *const [8]?*const anyopaque;

pub const jni = struct {
    pub const FindClass = 6;
    pub const ExceptionClear = 17;
    pub const DeleteLocalRef = 23;
    pub const GetObjectClass = 31;
    pub const GetMethodID = 33;
    pub const CallObjectMethodA = 36;
    pub const CallBooleanMethodA = 39;
    pub const CallIntMethodA = 51;
    pub const CallLongMethodA = 54;
    pub const CallVoidMethodA = 63;
    pub const GetFieldID = 94;
    pub const GetIntField = 100;
    pub const GetFloatField = 102;
    pub const GetStaticMethodID = 113;
    pub const CallStaticIntMethodA = 131;
    pub const CallStaticLongMethodA = 134;
    pub const NewStringUTF = 167;
    pub const ExceptionCheck = 228;
    pub const NewGlobalRef = 21;
    pub const DeleteGlobalRef = 22;
    pub const NewObjectA = 30;
    pub const IsInstanceOf = 32;
    pub const CallFloatMethodA = 57;
    pub const CallDoubleMethodA = 60;
    pub const GetObjectField = 95;
    pub const CallStaticObjectMethodA = 116;
    pub const CallStaticVoidMethodA = 143;
    pub const GetStaticFieldID = 144;
    pub const GetStaticObjectField = 145;
    pub const GetStaticIntField = 150;
    pub const GetStringUTFChars = 169;
    pub const ReleaseStringUTFChars = 170;
    pub const GetArrayLength = 171;
    pub const NewIntArray = 179;
    pub const GetByteArrayRegion = 200;
    pub const NewLongArray = 180;
    pub const SetLongArrayRegion = 212;
    pub const SetIntArrayRegion = 211;
    pub const RegisterNatives = 215;
    pub const NewString = 163;
    pub const GetStringLength = 164;
    pub const GetStringChars = 165;
    pub const ReleaseStringChars = 166;
    pub const PushLocalFrame = 19;
    pub const PopLocalFrame = 20;
    pub const SetIntField = 109;
    pub const NewObjectArray = 172;
    pub const SetObjectArrayElement = 174;
    // JavaVM
    pub const AttachCurrentThread = 4;
    pub const DetachCurrentThread = 5;
};

// The log of the system (logcat).
pub const ANDROID_LOG_INFO = 4;
pub const ANDROID_LOG_ERROR = 6;
pub extern fn __android_log_write(prio: c_int, tag: [*:0]const u8, text: [*:0]const u8) c_int;

/// The longest value of a system property, with its 0 byte.
pub const prop_value_max = 92;
/// Reads a system property of bionic into `value`; gives its length, 0 when it is not set.
pub extern fn __system_property_get(name: [*:0]const u8, value: *[prop_value_max]u8) c_int;
