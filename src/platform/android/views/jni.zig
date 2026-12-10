//! JNI for the native views of `ztk::android`, on the main thread of
//! Android. Each call clears a Java exception and gives null, false, or
//! 0 for it, so a wrong call of ztk ends in an error of the request and
//! never in an abort of the app. Text crosses as UTF-16 (`NewString`,
//! `GetStringChars`): the modified UTF-8 of JNI has no 4-byte form, and
//! the check of JNI in a debug app ends the app at such a byte.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a = @import("../../../sys/android.zig");

pub const Obj = a.jobject;

pub const J = struct {
    env: *a.JNIEnv,

    fn fun(j: J, comptime T: type, comptime index: usize) T {
        return @ptrCast(@alignCast(j.env.*[index].?));
    }

    /// True when the last call threw; the exception is cleared.
    pub fn failed(j: J) bool {
        if (j.fun(*const fn (*a.JNIEnv) callconv(.c) u8, a.jni.ExceptionCheck)(j.env) == 0) return false;
        j.fun(*const fn (*a.JNIEnv) callconv(.c) void, a.jni.ExceptionClear)(j.env);
        return true;
    }

    pub fn drop(j: J, o: Obj) void {
        if (o != null) j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) void, a.jni.DeleteLocalRef)(j.env, o);
    }

    /// A global reference to `o`, which outlives the call. The local
    /// reference goes.
    pub fn keep(j: J, o: Obj) Obj {
        if (o == null) return null;
        const g = j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) Obj, a.jni.NewGlobalRef)(j.env, o);
        j.drop(o);
        return g;
    }

    pub fn dropGlobal(j: J, o: Obj) void {
        if (o != null) j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) void, a.jni.DeleteGlobalRef)(j.env, o);
    }

    pub fn class(j: J, name: [*:0]const u8) Obj {
        const c = j.fun(*const fn (*a.JNIEnv, [*:0]const u8) callconv(.c) Obj, a.jni.FindClass)(j.env, name);
        if (j.failed()) return null;
        return c;
    }

    /// True when `obj` is an instance of the class `name`.
    pub fn isInstance(j: J, obj: Obj, name: [*:0]const u8) bool {
        const c = j.class(name);
        if (c == null) return false;
        defer j.drop(c);
        return j.fun(*const fn (*a.JNIEnv, Obj, Obj) callconv(.c) u8, a.jni.IsInstanceOf)(j.env, obj, c) != 0;
    }

    fn methodOf(j: J, cls: Obj, name: [*:0]const u8, sig: [*:0]const u8) a.jmethodID {
        if (cls == null) return null;
        const m = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetMethodID)(j.env, cls, name, sig);
        if (j.failed()) return null;
        return m;
    }

    fn method(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8) a.jmethodID {
        if (obj == null) return null;
        const cls = j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) Obj, a.jni.GetObjectClass)(j.env, obj);
        defer j.drop(cls);
        return j.methodOf(cls, name, sig);
    }

    /// `new CLASS(args)` with the constructor of `sig`, such as
    /// `(Landroid/content/Context;)V`.
    pub fn new(j: J, cls_name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) Obj {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        return j.newOf(cls, sig, args);
    }

    pub fn newOf(j: J, cls: Obj, sig: [*:0]const u8, args: []const a.jvalue) Obj {
        const m = j.methodOf(cls, "<init>", sig) orelse return null;
        const o = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) Obj, a.jni.NewObjectA)(j.env, cls, m, args.ptr);
        if (j.failed()) return null;
        return o;
    }

    pub fn call(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) void {
        const m = j.method(obj, name, sig) orelse return;
        j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) void, a.jni.CallVoidMethodA)(j.env, obj, m, args.ptr);
        _ = j.failed();
    }

    /// As `call`, and false when the method is missing or threw.
    pub fn tried(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) bool {
        const m = j.method(obj, name, sig) orelse return false;
        j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) void, a.jni.CallVoidMethodA)(j.env, obj, m, args.ptr);
        return !j.failed();
    }

    /// A Java `long[]` of `values`.
    pub fn longArray(j: J, values: []const i64) Obj {
        const arr = j.fun(*const fn (*a.JNIEnv, i32) callconv(.c) Obj, a.jni.NewLongArray)(j.env, @intCast(values.len));
        if (j.failed() or arr == null) return null;
        j.fun(*const fn (*a.JNIEnv, Obj, i32, i32, [*]const i64) callconv(.c) void, a.jni.SetLongArrayRegion)(j.env, arr, 0, @intCast(values.len), values.ptr);
        if (j.failed()) {
            j.drop(arr);
            return null;
        }
        return arr;
    }

    pub fn object(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) Obj {
        const m = j.method(obj, name, sig) orelse return null;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) Obj, a.jni.CallObjectMethodA)(j.env, obj, m, args.ptr);
        if (j.failed()) return null;
        return r;
    }

    pub fn boolean(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) bool {
        const m = j.method(obj, name, sig) orelse return false;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) u8, a.jni.CallBooleanMethodA)(j.env, obj, m, args.ptr);
        return !j.failed() and r != 0;
    }

    pub fn float(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) f32 {
        const m = j.method(obj, name, sig) orelse return 0;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) f32, a.jni.CallFloatMethodA)(j.env, obj, m, args.ptr);
        return if (j.failed()) 0 else r;
    }

    pub fn double(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) f64 {
        const m = j.method(obj, name, sig) orelse return 0;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) f64, a.jni.CallDoubleMethodA)(j.env, obj, m, args.ptr);
        return if (j.failed()) 0 else r;
    }

    pub fn long(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) i64 {
        const m = j.method(obj, name, sig) orelse return 0;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) i64, a.jni.CallLongMethodA)(j.env, obj, m, args.ptr);
        return if (j.failed()) 0 else r;
    }

    pub fn int(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) i32 {
        const m = j.method(obj, name, sig) orelse return 0;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) i32, a.jni.CallIntMethodA)(j.env, obj, m, args.ptr);
        return if (j.failed()) 0 else r;
    }

    /// A static method that gives an object, such as `ColorStateList.valueOf`.
    pub fn staticObject(j: J, cls_name: [*:0]const u8, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) Obj {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const m = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetStaticMethodID)(j.env, cls, name, sig);
        if (j.failed() or m == null) return null;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) Obj, a.jni.CallStaticObjectMethodA)(j.env, cls, m, args.ptr);
        if (j.failed()) return null;
        return r;
    }

    /// Calls a static method that gives no value.
    pub fn staticCall(j: J, cls_name: [*:0]const u8, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) void {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return;
        const m = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetStaticMethodID)(j.env, cls, name, sig);
        if (j.failed() or m == null) return;
        j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) void, a.jni.CallStaticVoidMethodA)(j.env, cls, m, args.ptr);
        _ = j.failed();
    }

    /// The int result of a static method.
    pub fn staticCallInt(j: J, cls_name: [*:0]const u8, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) ?i32 {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const m = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetStaticMethodID)(j.env, cls, name, sig);
        if (j.failed() or m == null) return null;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) i32, a.jni.CallStaticIntMethodA)(j.env, cls, m, args.ptr);
        if (j.failed()) return null;
        return r;
    }

    /// The long result of a static method.
    pub fn staticCallLong(j: J, cls_name: [*:0]const u8, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) ?i64 {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const m = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetStaticMethodID)(j.env, cls, name, sig);
        if (j.failed() or m == null) return null;
        const r = j.fun(*const fn (*a.JNIEnv, Obj, a.jmethodID, [*]const a.jvalue) callconv(.c) i64, a.jni.CallStaticLongMethodA)(j.env, cls, m, args.ptr);
        if (j.failed()) return null;
        return r;
    }

    /// A static object field, such as `Bitmap$CompressFormat.PNG`.
    pub fn staticField(j: J, cls_name: [*:0]const u8, name: [*:0]const u8, sig: [*:0]const u8) Obj {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const f = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jfieldID, a.jni.GetStaticFieldID)(j.env, cls, name, sig);
        if (j.failed() or f == null) return null;
        const v = j.fun(*const fn (*a.JNIEnv, Obj, a.jfieldID) callconv(.c) Obj, a.jni.GetStaticObjectField)(j.env, cls, f);
        if (j.failed()) return null;
        return v;
    }

    /// An empty array of the class `cls_name`, for a parameter of varargs.
    pub fn emptyArray(j: J, cls_name: [*:0]const u8) Obj {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const arr = j.fun(*const fn (*a.JNIEnv, i32, Obj, Obj) callconv(.c) Obj, a.jni.NewObjectArray)(j.env, 0, cls, null);
        if (j.failed()) return null;
        return arr;
    }

    /// An array of the class `cls_name` with the objects `items`.
    pub fn objectArray(j: J, cls_name: [*:0]const u8, items: []const Obj) Obj {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const arr = j.fun(*const fn (*a.JNIEnv, i32, Obj, Obj) callconv(.c) Obj, a.jni.NewObjectArray)(j.env, @intCast(items.len), cls, null);
        if (j.failed() or arr == null) return null;
        for (items, 0..) |x, i| j.setElement(arr, @intCast(i), x);
        return arr;
    }

    /// A static int field, such as `android.os.Build$VERSION.SDK_INT`.
    pub fn staticInt(j: J, cls_name: [*:0]const u8, name: [*:0]const u8) ?i32 {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const f = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jfieldID, a.jni.GetStaticFieldID)(j.env, cls, name, "I");
        if (j.failed() or f == null) return null;
        const v = j.fun(*const fn (*a.JNIEnv, Obj, a.jfieldID) callconv(.c) i32, a.jni.GetStaticIntField)(j.env, cls, f);
        if (j.failed()) return null;
        return v;
    }

    /// A Java string of UTF-8 text. Bytes that are not UTF-8 become U+FFFD.
    pub fn string(j: J, gpa: std.mem.Allocator, text: []const u8) Obj {
        var buf: std.ArrayListUnmanaged(u16) = .empty;
        defer buf.deinit(gpa);
        var i: usize = 0;
        while (i < text.len) {
            const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
            const cp: u21 = if (i + n <= text.len) std.unicode.utf8Decode(text[i .. i + n]) catch 0xfffd else 0xfffd;
            i += if (i + n <= text.len) n else 1;
            if (cp >= 0x10000) {
                const v = cp - 0x10000;
                buf.appendSlice(gpa, &.{ @intCast(0xd800 + (v >> 10)), @intCast(0xdc00 + (v & 0x3ff)) }) catch return null;
            } else buf.append(gpa, @intCast(cp)) catch return null;
        }
        const s = j.fun(*const fn (*a.JNIEnv, [*]const u16, i32) callconv(.c) Obj, a.jni.NewString)(j.env, buf.items.ptr, @intCast(buf.items.len));
        if (j.failed()) return null;
        return s;
    }

    /// A Java string of UTF-16 units, as a local reference, or null.
    pub fn string16(j: J, units: []const u16) Obj {
        const s = j.fun(*const fn (*a.JNIEnv, [*]const u16, i32) callconv(.c) Obj, a.jni.NewString)(j.env, units.ptr, @intCast(units.len));
        if (j.failed()) return null;
        return s;
    }

    /// The UTF-16 units of a Java string (a `CharSequence` gives its
    /// `toString` first), which the caller frees; empty for null.
    pub fn units16(j: J, gpa: std.mem.Allocator, seq: Obj) ![]u16 {
        if (seq == null) return gpa.alloc(u16, 0);
        const s = j.object(seq, "toString", "()Ljava/lang/String;", &.{});
        defer j.drop(s);
        if (s == null) return gpa.alloc(u16, 0);
        const len: usize = @intCast(@max(j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) i32, a.jni.GetStringLength)(j.env, s), 0));
        const chars = j.fun(*const fn (*a.JNIEnv, Obj, ?*u8) callconv(.c) ?[*]const u16, a.jni.GetStringChars)(j.env, s, null) orelse return gpa.alloc(u16, 0);
        defer j.fun(*const fn (*a.JNIEnv, Obj, [*]const u16) callconv(.c) void, a.jni.ReleaseStringChars)(j.env, s, chars);
        return gpa.dupe(u16, chars[0..len]);
    }

    /// Appends the UTF-8 form of a Java string (a `CharSequence` gives
    /// its `toString` first) to `out`.
    pub fn utf8(j: J, gpa: std.mem.Allocator, seq: Obj, out: *std.ArrayListUnmanaged(u8)) !void {
        if (seq == null) return;
        const s = j.object(seq, "toString", "()Ljava/lang/String;", &.{});
        defer j.drop(s);
        if (s == null) return;
        const len = j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) i32, a.jni.GetStringLength)(j.env, s);
        const chars = j.fun(*const fn (*a.JNIEnv, Obj, ?*u8) callconv(.c) ?[*]const u16, a.jni.GetStringChars)(j.env, s, null) orelse return;
        defer j.fun(*const fn (*a.JNIEnv, Obj, [*]const u16) callconv(.c) void, a.jni.ReleaseStringChars)(j.env, s, chars);
        var it = std.unicode.Utf16LeIterator.init(chars[0..@intCast(@max(len, 0))]);
        while (true) {
            const cp = (it.nextCodepoint() catch 0xfffd) orelse break;
            var b: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(cp, &b) catch std.unicode.utf8Encode(0xfffd, &b) catch unreachable;
            try out.appendSlice(gpa, b[0..n]);
        }
    }

    /// A new `int[]` with the values, as a local reference, or null.
    /// Appends the bytes of the Java `byte[]` `arr` to `out`.
    pub fn bytes(j: J, gpa: std.mem.Allocator, arr: Obj, out: *std.ArrayListUnmanaged(u8)) !void {
        if (arr == null) return;
        const n = j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) i32, a.jni.GetArrayLength)(j.env, arr);
        if (n <= 0) return;
        const start = out.items.len;
        try out.resize(gpa, start + @as(usize, @intCast(n)));
        j.fun(*const fn (*a.JNIEnv, Obj, i32, i32, [*]u8) callconv(.c) void, a.jni.GetByteArrayRegion)(j.env, arr, 0, n, out.items[start..].ptr);
        if (j.failed()) out.shrinkRetainingCapacity(start);
    }

    pub fn intArray(j: J, values: []const i32) Obj {
        const n: i32 = @intCast(values.len);
        const arr = j.fun(*const fn (*a.JNIEnv, i32) callconv(.c) Obj, a.jni.NewIntArray)(j.env, n);
        if (j.failed() or arr == null) return null;
        j.fun(*const fn (*a.JNIEnv, Obj, i32, i32, [*]const i32) callconv(.c) void, a.jni.SetIntArrayRegion)(j.env, arr, 0, n, values.ptr);
        if (j.failed()) {
            j.drop(arr);
            return null;
        }
        return arr;
    }

    /// The color of an attribute of the theme of `ctx`, such as
    /// `android.R.attr.colorAccent`, or `fallback`.
    pub fn themeColor(j: J, ctx: Obj, attr: i32, fallback: i32) i32 {
        const arr = j.fun(*const fn (*a.JNIEnv, i32) callconv(.c) Obj, a.jni.NewIntArray)(j.env, 1);
        if (j.failed() or arr == null) return fallback;
        defer j.drop(arr);
        j.fun(*const fn (*a.JNIEnv, Obj, i32, i32, [*]const i32) callconv(.c) void, a.jni.SetIntArrayRegion)(j.env, arr, 0, 1, &[_]i32{attr});
        const ta = j.object(ctx, "obtainStyledAttributes", "([I)Landroid/content/res/TypedArray;", &.{.{ .l = arr }});
        if (ta == null) return fallback;
        defer j.drop(ta);
        defer j.call(ta, "recycle", "()V", &.{});
        return j.int(ta, "getColor", "(II)I", &.{ .{ .i = 0 }, .{ .i = fallback } });
    }

    /// The drawable of an attribute of the theme, such as the arrow of
    /// `android.R.attr.homeAsUpIndicator`, or null.
    pub fn themeDrawable(j: J, ctx: Obj, attr: i32) Obj {
        const arr = j.fun(*const fn (*a.JNIEnv, i32) callconv(.c) Obj, a.jni.NewIntArray)(j.env, 1);
        if (j.failed() or arr == null) return null;
        defer j.drop(arr);
        j.fun(*const fn (*a.JNIEnv, Obj, i32, i32, [*]const i32) callconv(.c) void, a.jni.SetIntArrayRegion)(j.env, arr, 0, 1, &[_]i32{attr});
        const ta = j.object(ctx, "obtainStyledAttributes", "([I)Landroid/content/res/TypedArray;", &.{.{ .l = arr }});
        if (ta == null) return null;
        defer j.drop(ta);
        defer j.call(ta, "recycle", "()V", &.{});
        return j.object(ta, "getDrawable", "(I)Landroid/graphics/drawable/Drawable;", &.{.{ .i = 0 }});
    }

    /// A frame of local references: `popFrame` frees each local reference
    /// made after `pushFrame`. A callback of the looper of the main thread
    /// is no JNI call, so its local references stay until a pop.
    pub fn pushFrame(j: J, n: i32) bool {
        const r = j.fun(*const fn (*a.JNIEnv, i32) callconv(.c) i32, a.jni.PushLocalFrame)(j.env, n);
        return !j.failed() and r == 0;
    }

    pub fn popFrame(j: J) void {
        _ = j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) Obj, a.jni.PopLocalFrame)(j.env, null);
    }

    fn fieldOf(j: J, obj: Obj, name: [*:0]const u8, sig: [*:0]const u8) a.jfieldID {
        if (obj == null) return null;
        const cls = j.fun(*const fn (*a.JNIEnv, Obj) callconv(.c) Obj, a.jni.GetObjectClass)(j.env, obj);
        defer j.drop(cls);
        const f = j.fun(*const fn (*a.JNIEnv, Obj, [*:0]const u8, [*:0]const u8) callconv(.c) a.jfieldID, a.jni.GetFieldID)(j.env, cls, name, sig);
        if (j.failed()) return null;
        return f;
    }

    /// An int field of an object, such as `gravity` of `LayoutParams`.
    pub fn setField(j: J, obj: Obj, name: [*:0]const u8, value: i32) void {
        const f = j.fieldOf(obj, name, "I") orelse return;
        j.fun(*const fn (*a.JNIEnv, Obj, a.jfieldID, i32) callconv(.c) void, a.jni.SetIntField)(j.env, obj, f, value);
        _ = j.failed();
    }

    /// A float field of an object, such as `density` of `DisplayMetrics`, or 0.
    pub fn floatField(j: J, obj: Obj, name: [*:0]const u8) f32 {
        const f = j.fieldOf(obj, name, "F") orelse return 0;
        const v = j.fun(*const fn (*a.JNIEnv, Obj, a.jfieldID) callconv(.c) f32, a.jni.GetFloatField)(j.env, obj, f);
        return if (j.failed()) 0 else v;
    }

    /// A `CharSequence[]` of the texts, such as the items of a dialog.
    /// Puts `obj` at `index` of the array `arr`.
    pub fn setElement(j: J, arr: Obj, index: i32, obj: Obj) void {
        j.fun(*const fn (*a.JNIEnv, Obj, i32, Obj) callconv(.c) void, a.jni.SetObjectArrayElement)(j.env, arr, index, obj);
        _ = j.failed();
    }

    pub fn stringArray(j: J, gpa: std.mem.Allocator, texts: []const []const u8) Obj {
        return j.textArray(gpa, "java/lang/CharSequence", texts);
    }

    /// A `String[]` of the texts, such as the permissions of a request.
    pub fn strings(j: J, gpa: std.mem.Allocator, texts: []const []const u8) Obj {
        return j.textArray(gpa, "java/lang/String", texts);
    }

    fn textArray(j: J, gpa: std.mem.Allocator, cls_name: [*:0]const u8, texts: []const []const u8) Obj {
        const cls = j.class(cls_name);
        defer j.drop(cls);
        if (cls == null) return null;
        const arr = j.fun(*const fn (*a.JNIEnv, i32, Obj, Obj) callconv(.c) Obj, a.jni.NewObjectArray)(j.env, @intCast(texts.len), cls, null);
        if (j.failed() or arr == null) return null;
        for (texts, 0..) |t, i| {
            const s = j.string(gpa, t);
            defer j.drop(s);
            j.fun(*const fn (*a.JNIEnv, Obj, i32, Obj) callconv(.c) void, a.jni.SetObjectArrayElement)(j.env, arr, @intCast(i), s);
            if (j.failed()) return null;
        }
        return arr;
    }

    /// Registers native methods on a class.
    pub fn register(j: J, cls: Obj, methods: []const Native) bool {
        const r = j.fun(*const fn (*a.JNIEnv, Obj, [*]const Native, i32) callconv(.c) i32, a.jni.RegisterNatives)(j.env, cls, methods.ptr, @intCast(methods.len));
        return !j.failed() and r == 0;
    }
};

/// A JNINativeMethod.
pub const Native = extern struct { name: [*:0]const u8, sig: [*:0]const u8, f: *const anyopaque };
