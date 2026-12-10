//! The Java classes of the Android runtime of ztk, as a dex file that
//! `ztk bundle` puts in each APK (`classes.dex`). They let a view of
//! Android call ztk: JNI makes the views and calls their methods, and a
//! view calls back through a listener, which must be an object of a
//! class that implements the interface of the listener.
//!
//! - `org.ztk.Listener` keeps an id (a `long` of ztk) and implements the
//!   listeners of the views of the framework that the native UI uses.
//!   Each method calls `Listener.fire(id, what, object, number)`, a
//!   native method of `libztk.so`, or `fireZ` for a method that returns
//!   a boolean. `what` names the method (`What`), `object` is its first
//!   object parameter or null, and `number` its first number (an int, a
//!   long, or a boolean as 0 or 1) or 0.
//! - `org.ztk.Adapter` extends `android.widget.BaseAdapter`, an abstract
//!   class, for a `ListView`: `getCount` and `getView` call the native
//!   methods `count` and `view` with the id.
//! - `org.ztk.Back` implements `android.window.OnBackInvokedCallback`.
//!   That interface came in Android 13, and a class with an interface
//!   that the system lacks does not load, so it is a class of its own.
//!
//! - `org.ztk.Playback` extends `android.app.Service`: the foreground
//!   service of the type `mediaPlayback` that keeps the sound of the audio
//!   engine in the background (ztcl#1141). `onCreate` calls the native
//!   method `started` with the service, which builds the notification and
//!   calls `startForeground`; `onDestroy` calls `stopped`. Its entry is in
//!   the manifest only with `--background audio`.
//!
//! - `org.ztk.Field` extends `android.view.View`: the view that has the
//!   focus while a Tk text widget has it, so the soft keyboard talks to
//!   it as a text editor (ztk#1538). `onCreateInputConnection` calls the
//!   native method `connect`, which fills the `EditorInfo` and gives an
//!   `org.ztk.Input`.
//! - `org.ztk.Input` extends `android.view.inputmethod.BaseInputConnection`.
//!   Each method of the keyboard that edits the text calls the native
//!   method `edit(what, text, a, b)`, and `getTextBeforeCursor` and
//!   `getTextAfterCursor` call `text(what, n)`
//!   (src/platform/android/ime.zig).
//!
//! The runtime finds the classes through the class loader of the
//! activity and registers the native methods with `RegisterNatives`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dex = @import("dex.zig");

/// The method of a listener that called `fire`: the `what` argument.
pub const What = enum(i16) {
    click = 1,
    long_click,
    checked,
    progress,
    track_start,
    track_stop,
    text_before,
    text_changed,
    text_after,
    editor_action,
    item_click,
    item_long_click,
    dialog_click,
    dialog_dismiss,
    query_change,
    query_submit,
    menu_item,
    run,
    back,
    surface_created,
    surface_changed,
    surface_destroyed,
    dialog_key,
    focus_change,
    date_changed,
    time_changed,
    /// `LocationListener` (ztcl::location): a fix, and the provider
    /// methods, which API 29 has with no default.
    location,
    provider_on,
    provider_off,
    provider_status,
    /// `PopupMenu.OnDismissListener`: a native menu closed.
    popup_dismiss,
    /// `AdapterView.OnItemSelectedListener`: the item of a `Spinner`.
    item_selected,
    nothing_selected,
    /// `View.OnTouchListener`: a touch of a web view of `ztk::webview`
    /// (src/webview/android.zig). The object is the `MotionEvent`.
    touch,
};

pub const listener = "Lorg/ztk/Listener;";
pub const adapter = "Lorg/ztk/Adapter;";
pub const back = "Lorg/ztk/Back;";
pub const picker = "Lorg/ztk/Picker;";
pub const permit = "Lorg/ztk/Permit;";
pub const playback = "Lorg/ztk/Playback;";
pub const web_client = "Lorg/ztk/WebClient;";
pub const web_chrome = "Lorg/ztk/WebChrome;";

const Obj = "Ljava/lang/Object;";

/// A method of an interface and how its parameters go to `fire`.
const Hook = struct {
    name: []const u8,
    ret: []const u8,
    params: []const []const u8,
    what: What,
    /// Which object parameter goes to `fire`: 0 for the first one.
    obj: u8 = 0,
};

const hooks = [_]Hook{
    .{ .name = "onClick", .ret = "V", .params = &.{"Landroid/view/View;"}, .what = .click },
    .{ .name = "onLongClick", .ret = "Z", .params = &.{"Landroid/view/View;"}, .what = .long_click },
    .{ .name = "onCheckedChanged", .ret = "V", .params = &.{ "Landroid/widget/CompoundButton;", "Z" }, .what = .checked },
    .{ .name = "onProgressChanged", .ret = "V", .params = &.{ "Landroid/widget/SeekBar;", "I", "Z" }, .what = .progress },
    .{ .name = "onStartTrackingTouch", .ret = "V", .params = &.{"Landroid/widget/SeekBar;"}, .what = .track_start },
    .{ .name = "onStopTrackingTouch", .ret = "V", .params = &.{"Landroid/widget/SeekBar;"}, .what = .track_stop },
    .{ .name = "beforeTextChanged", .ret = "V", .params = &.{ "Ljava/lang/CharSequence;", "I", "I", "I" }, .what = .text_before },
    .{ .name = "onTextChanged", .ret = "V", .params = &.{ "Ljava/lang/CharSequence;", "I", "I", "I" }, .what = .text_changed },
    .{ .name = "afterTextChanged", .ret = "V", .params = &.{"Landroid/text/Editable;"}, .what = .text_after },
    .{ .name = "onEditorAction", .ret = "Z", .params = &.{ "Landroid/widget/TextView;", "I", "Landroid/view/KeyEvent;" }, .what = .editor_action },
    .{ .name = "onItemClick", .ret = "V", .params = &.{ "Landroid/widget/AdapterView;", "Landroid/view/View;", "I", "J" }, .what = .item_click },
    .{ .name = "onItemLongClick", .ret = "Z", .params = &.{ "Landroid/widget/AdapterView;", "Landroid/view/View;", "I", "J" }, .what = .item_long_click },
    .{ .name = "onClick", .ret = "V", .params = &.{ "Landroid/content/DialogInterface;", "I" }, .what = .dialog_click },
    .{ .name = "onDismiss", .ret = "V", .params = &.{"Landroid/content/DialogInterface;"}, .what = .dialog_dismiss },
    .{ .name = "onQueryTextChange", .ret = "Z", .params = &.{"Ljava/lang/String;"}, .what = .query_change },
    .{ .name = "onQueryTextSubmit", .ret = "Z", .params = &.{"Ljava/lang/String;"}, .what = .query_submit },
    .{ .name = "onMenuItemClick", .ret = "Z", .params = &.{"Landroid/view/MenuItem;"}, .what = .menu_item },
    .{ .name = "run", .ret = "V", .params = &.{}, .what = .run },
    .{ .name = "surfaceCreated", .ret = "V", .params = &.{"Landroid/view/SurfaceHolder;"}, .what = .surface_created },
    .{ .name = "surfaceChanged", .ret = "V", .params = &.{ "Landroid/view/SurfaceHolder;", "I", "I", "I" }, .what = .surface_changed },
    .{ .name = "surfaceDestroyed", .ret = "V", .params = &.{"Landroid/view/SurfaceHolder;"}, .what = .surface_destroyed },
    // The key of a dialog: its KeyEvent (the second object) and its key code.
    .{ .name = "onKey", .ret = "Z", .params = &.{ "Landroid/content/DialogInterface;", "I", "Landroid/view/KeyEvent;" }, .what = .dialog_key, .obj = 1 },
    .{ .name = "onFocusChange", .ret = "V", .params = &.{ "Landroid/view/View;", "Z" }, .what = .focus_change },
    .{ .name = "onDateChanged", .ret = "V", .params = &.{ "Landroid/widget/DatePicker;", "I", "I", "I" }, .what = .date_changed },
    .{ .name = "onTimeChanged", .ret = "V", .params = &.{ "Landroid/widget/TimePicker;", "I", "I" }, .what = .time_changed },
    .{ .name = "onLocationChanged", .ret = "V", .params = &.{"Landroid/location/Location;"}, .what = .location },
    .{ .name = "onProviderEnabled", .ret = "V", .params = &.{"Ljava/lang/String;"}, .what = .provider_on },
    .{ .name = "onProviderDisabled", .ret = "V", .params = &.{"Ljava/lang/String;"}, .what = .provider_off },
    .{ .name = "onStatusChanged", .ret = "V", .params = &.{ "Ljava/lang/String;", "I", "Landroid/os/Bundle;" }, .what = .provider_status },
    .{ .name = "onDismiss", .ret = "V", .params = &.{"Landroid/widget/PopupMenu;"}, .what = .popup_dismiss },
    .{ .name = "onItemSelected", .ret = "V", .params = &.{ "Landroid/widget/AdapterView;", "Landroid/view/View;", "I", "J" }, .what = .item_selected },
    .{ .name = "onNothingSelected", .ret = "V", .params = &.{"Landroid/widget/AdapterView;"}, .what = .nothing_selected },
    .{ .name = "onTouch", .ret = "Z", .params = &.{ "Landroid/view/View;", "Landroid/view/MotionEvent;" }, .what = .touch, .obj = 1 },
};

const interfaces = [_][]const u8{
    "Landroid/view/View$OnClickListener;",
    "Landroid/view/View$OnLongClickListener;",
    "Landroid/widget/CompoundButton$OnCheckedChangeListener;",
    "Landroid/widget/SeekBar$OnSeekBarChangeListener;",
    "Landroid/text/TextWatcher;",
    "Landroid/widget/TextView$OnEditorActionListener;",
    "Landroid/widget/AdapterView$OnItemClickListener;",
    "Landroid/widget/AdapterView$OnItemLongClickListener;",
    "Landroid/content/DialogInterface$OnClickListener;",
    "Landroid/content/DialogInterface$OnDismissListener;",
    "Landroid/widget/SearchView$OnQueryTextListener;",
    "Landroid/view/MenuItem$OnMenuItemClickListener;",
    "Landroid/widget/Toolbar$OnMenuItemClickListener;",
    "Ljava/lang/Runnable;",
    "Landroid/view/SurfaceHolder$Callback;",
    "Landroid/content/DialogInterface$OnKeyListener;",
    "Landroid/view/View$OnFocusChangeListener;",
    "Landroid/widget/DatePicker$OnDateChangedListener;",
    "Landroid/widget/TimePicker$OnTimeChangedListener;",
    "Landroid/location/LocationListener;",
    // The native menus: `onMenuItemClick` of the other menus serves both.
    "Landroid/widget/PopupMenu$OnMenuItemClickListener;",
    "Landroid/widget/PopupMenu$OnDismissListener;",
    "Landroid/widget/AdapterView$OnItemSelectedListener;",
    "Landroid/view/View$OnTouchListener;",
};

/// The parameters of `fire` and `fireZ`: the id, what, an object, and a number.
const fire_params = [_][]const u8{ "J", "I", Obj, "J" };

fn idField(class: []const u8) dex.FieldRef {
    return .{ .class = class, .name = "id", .type = "J" };
}

/// The words of the parameters of a method: 2 for a long or a double.
fn words(params: []const []const u8) u16 {
    var n: u16 = 0;
    for (params) |p| n += if (p[0] == 'J' or p[0] == 'D') 2 else 1;
    return n;
}

/// The constructor `<init>(J)V` that keeps the id.
fn constructor(comptime class: []const u8, comptime super: []const u8) dex.MethodDef {
    return .{ .name = "<init>", .ret = "V", .params = &.{"J"}, .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 3, .ins = 3, .outs = 1, .insns = &.{
        .{ .invoke_direct = .{ .m = .{ .class = super, .name = "<init>", .ret = "V" }, .regs = &.{0} } },
        .{ .iput_wide = .{ .a = 1, .b = 0, .f = idField(class) } },
        .return_void,
    } } };
}

/// The code of a listener method: v0-v1 the id, v2 what, v3 the first
/// object parameter, v4-v5 the first number, then the call of `fire`.
/// The parameters are the registers from 6 on, `this` first.
fn hookCode(comptime h: Hook) dex.Code {
    const ins = 1 + comptime words(h.params);
    const insns = comptime blk: {
        var list: []const dex.Insn = &.{};
        list = list ++ [_]dex.Insn{
            .{ .iget_wide = .{ .a = 0, .b = 6, .f = idField(listener) } },
            .{ .const16 = .{ .a = 2, .v = @backingInt(h.what) } },
        };
        var obj: ?u16 = null;
        var objs: u8 = 0;
        var num: ?struct { reg: u16, wide: bool } = null;
        var reg: u16 = 7;
        for (h.params) |p| {
            if (p[0] == 'L' or p[0] == '[') {
                if (objs == h.obj) obj = reg;
                objs += 1;
                reg += 1;
            } else {
                const wide = p[0] == 'J' or p[0] == 'D';
                if (num == null) num = .{ .reg = reg, .wide = wide };
                reg += if (wide) 2 else 1;
            }
        }
        list = list ++ [_]dex.Insn{if (obj) |r| .{ .move_object_from16 = .{ .a = 3, .b = r } } else .{ .const4 = .{ .a = 3, .v = 0 } }};
        if (num) |n| {
            list = list ++ [_]dex.Insn{if (n.wide) .{ .move_wide_from16 = .{ .a = 4, .b = n.reg } } else .{ .int_to_long = .{ .a = 4, .b = @intCast(n.reg) } }};
        } else {
            list = list ++ [_]dex.Insn{.{ .const_wide16 = .{ .a = 4, .v = 0 } }};
        }
        const z = h.ret[0] == 'Z';
        list = list ++ [_]dex.Insn{.{ .invoke_static_range = .{ .m = .{ .class = listener, .name = if (z) "fireZ" else "fire", .ret = if (z) "Z" else "V", .params = &fire_params }, .first = 0, .count = 6 } }};
        list = list ++ if (z) [_]dex.Insn{ .{ .move_result = 0 }, .{ .@"return" = 0 } } else [_]dex.Insn{.return_void};
        break :blk list;
    };
    return .{ .registers = 6 + ins, .ins = ins, .outs = 6, .insns = insns };
}

const listener_methods = blk: {
    var list: []const dex.MethodDef = &.{
        constructor(listener, Obj),
        .{ .name = "fire", .ret = "V", .params = &fire_params, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
        .{ .name = "fireZ", .ret = "Z", .params = &fire_params, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    };
    for (hooks) |h| list = list ++ [_]dex.MethodDef{.{ .name = h.name, .ret = h.ret, .params = h.params, .flags = dex.acc_public, .code = hookCode(h) }};
    break :blk list;
};

const adapter_methods = [_]dex.MethodDef{
    constructor(adapter, "Landroid/widget/BaseAdapter;"),
    .{ .name = "count", .ret = "I", .params = &.{"J"}, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "view", .ret = "Landroid/view/View;", .params = &.{ "J", "I", "Landroid/view/View;", "Landroid/view/ViewGroup;" }, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    // getCount: count(id).
    .{ .name = "getCount", .ret = "I", .flags = dex.acc_public, .code = .{ .registers = 3, .ins = 1, .outs = 2, .insns = &.{
        .{ .iget_wide = .{ .a = 0, .b = 2, .f = idField(adapter) } },
        .{ .invoke_static_range = .{ .m = .{ .class = adapter, .name = "count", .ret = "I", .params = &.{"J"} }, .first = 0, .count = 2 } },
        .{ .move_result = 0 },
        .{ .@"return" = 0 },
    } } },
    // getItem: null; the script keeps the data.
    .{ .name = "getItem", .ret = Obj, .params = &.{"I"}, .flags = dex.acc_public, .code = .{ .registers = 3, .ins = 2, .outs = 0, .insns = &.{
        .{ .const4 = .{ .a = 0, .v = 0 } },
        .{ .return_object = 0 },
    } } },
    // getItemId: the position.
    .{ .name = "getItemId", .ret = "J", .params = &.{"I"}, .flags = dex.acc_public, .code = .{ .registers = 4, .ins = 2, .outs = 0, .insns = &.{
        .{ .int_to_long = .{ .a = 0, .b = 3 } },
        .{ .return_wide = 0 },
    } } },
    // getView: view(id, position, convertView, parent).
    .{ .name = "getView", .ret = "Landroid/view/View;", .params = &.{ "I", "Landroid/view/View;", "Landroid/view/ViewGroup;" }, .flags = dex.acc_public, .code = .{ .registers = 9, .ins = 4, .outs = 5, .insns = &.{
        .{ .iget_wide = .{ .a = 0, .b = 5, .f = idField(adapter) } },
        .{ .move_from16 = .{ .a = 2, .b = 6 } },
        .{ .move_object_from16 = .{ .a = 3, .b = 7 } },
        .{ .move_object_from16 = .{ .a = 4, .b = 8 } },
        .{ .invoke_static_range = .{ .m = .{ .class = adapter, .name = "view", .ret = "Landroid/view/View;", .params = &.{ "J", "I", "Landroid/view/View;", "Landroid/view/ViewGroup;" } }, .first = 0, .count = 5 } },
        .{ .move_result_object = 0 },
        .{ .return_object = 0 },
    } } },
};

const back_methods = [_]dex.MethodDef{
    constructor(back, Obj),
    // onBackInvoked: Listener.fire(id, back, null, 0).
    .{ .name = "onBackInvoked", .ret = "V", .flags = dex.acc_public, .code = .{ .registers = 7, .ins = 1, .outs = 6, .insns = &.{
        .{ .iget_wide = .{ .a = 0, .b = 6, .f = idField(back) } },
        .{ .const16 = .{ .a = 2, .v = @backingInt(What.back) } },
        .{ .const4 = .{ .a = 3, .v = 0 } },
        .{ .const_wide16 = .{ .a = 4, .v = 0 } },
        .{ .invoke_static_range = .{ .m = .{ .class = listener, .name = "fire", .ret = "V", .params = &fire_params }, .first = 0, .count = 6 } },
        .return_void,
    } } },
};

/// The activity of the photo picker: the picker of the system gives its
/// result to `onActivityResult` of an activity, which NativeActivity does
/// not give to native code. Picker starts with the theme
/// Theme.Translucent.NoTitleBar, so the app shows under it; native code
/// does the rest: `start` opens the picker of the system, and `result`
/// reads the items and ends the activity.
const picker_methods = [_]dex.MethodDef{
    .{ .name = "<init>", .ret = "V", .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 1, .ins = 1, .outs = 1, .insns = &.{
        .{ .invoke_direct = .{ .m = .{ .class = "Landroid/app/Activity;", .name = "<init>", .ret = "V" }, .regs = &.{0} } },
        .return_void,
    } } },
    .{ .name = "start", .ret = "V", .params = &.{"Landroid/app/Activity;"}, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "result", .ret = "V", .params = &.{ "Landroid/app/Activity;", "I", "I", "Landroid/content/Intent;" }, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    // onCreate: super.onCreate(bundle), then start(this).
    .{ .name = "onCreate", .ret = "V", .params = &.{"Landroid/os/Bundle;"}, .flags = dex.acc_protected, .code = .{ .registers = 2, .ins = 2, .outs = 2, .insns = &.{
        .{ .invoke_super = .{ .m = .{ .class = "Landroid/app/Activity;", .name = "onCreate", .ret = "V", .params = &.{"Landroid/os/Bundle;"} }, .regs = &.{ 0, 1 } } },
        .{ .invoke_static_range = .{ .m = .{ .class = picker, .name = "start", .ret = "V", .params = &.{"Landroid/app/Activity;"} }, .first = 0, .count = 1 } },
        .return_void,
    } } },
    // onActivityResult: result(this, request, code, data).
    .{ .name = "onActivityResult", .ret = "V", .params = &.{ "I", "I", "Landroid/content/Intent;" }, .flags = dex.acc_protected, .code = .{ .registers = 4, .ins = 4, .outs = 4, .insns = &.{
        .{ .invoke_static_range = .{ .m = .{ .class = picker, .name = "result", .ret = "V", .params = &.{ "Landroid/app/Activity;", "I", "I", "Landroid/content/Intent;" } }, .first = 0, .count = 4 } },
        .return_void,
    } } },
};

/// The activity of a request of a permission: the system gives the
/// answer to `onRequestPermissionsResult` of an activity, which
/// NativeActivity does not give to native code. Permit starts with the
/// translucent theme, as Picker: `start` asks for the permissions, and
/// `result` reads them and ends the activity.
const permit_methods = [_]dex.MethodDef{
    .{ .name = "<init>", .ret = "V", .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 1, .ins = 1, .outs = 1, .insns = &.{
        .{ .invoke_direct = .{ .m = .{ .class = "Landroid/app/Activity;", .name = "<init>", .ret = "V" }, .regs = &.{0} } },
        .return_void,
    } } },
    .{ .name = "start", .ret = "V", .params = &.{"Landroid/app/Activity;"}, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "result", .ret = "V", .params = &.{"Landroid/app/Activity;"}, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    // onCreate: super.onCreate(bundle), then start(this).
    .{ .name = "onCreate", .ret = "V", .params = &.{"Landroid/os/Bundle;"}, .flags = dex.acc_protected, .code = .{ .registers = 2, .ins = 2, .outs = 2, .insns = &.{
        .{ .invoke_super = .{ .m = .{ .class = "Landroid/app/Activity;", .name = "onCreate", .ret = "V", .params = &.{"Landroid/os/Bundle;"} }, .regs = &.{ 0, 1 } } },
        .{ .invoke_static_range = .{ .m = .{ .class = permit, .name = "start", .ret = "V", .params = &.{"Landroid/app/Activity;"} }, .first = 0, .count = 1 } },
        .return_void,
    } } },
    // onRequestPermissionsResult: result(this).
    .{ .name = "onRequestPermissionsResult", .ret = "V", .params = &.{ "I", "[Ljava/lang/String;", "[I" }, .flags = dex.acc_public, .code = .{ .registers = 4, .ins = 4, .outs = 1, .insns = &.{
        .{ .invoke_static_range = .{ .m = .{ .class = permit, .name = "result", .ret = "V", .params = &.{"Landroid/app/Activity;"} }, .first = 0, .count = 1 } },
        .return_void,
    } } },
};

/// The activity of an app with URL schemes or file types (ztk#904): a
/// `NativeActivity` that keeps the intent of `onNewIntent`, which the
/// launch mode `singleTask` gives to a running app, so the native code
/// reads it at the next resume (`platform/android/opened.zig`).
/// The foreground service of the sound in the background: native code
/// does the work in `started` and `stopped`.
const playback_methods = [_]dex.MethodDef{
    .{ .name = "<init>", .ret = "V", .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 1, .ins = 1, .outs = 1, .insns = &.{
        .{ .invoke_direct = .{ .m = .{ .class = "Landroid/app/Service;", .name = "<init>", .ret = "V" }, .regs = &.{0} } },
        .return_void,
    } } },
    .{ .name = "started", .ret = "V", .params = &.{"Landroid/app/Service;"}, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "stopped", .ret = "V", .params = &.{"Landroid/app/Service;"}, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    // onCreate: super.onCreate(), then started(this).
    .{ .name = "onCreate", .ret = "V", .flags = dex.acc_public, .code = .{ .registers = 1, .ins = 1, .outs = 1, .insns = &.{
        .{ .invoke_super = .{ .m = .{ .class = "Landroid/app/Service;", .name = "onCreate", .ret = "V" }, .regs = &.{0} } },
        .{ .invoke_static_range = .{ .m = .{ .class = playback, .name = "started", .ret = "V", .params = &.{"Landroid/app/Service;"} }, .first = 0, .count = 1 } },
        .return_void,
    } } },
    // onDestroy: stopped(this), then super.onDestroy().
    .{ .name = "onDestroy", .ret = "V", .flags = dex.acc_public, .code = .{ .registers = 1, .ins = 1, .outs = 1, .insns = &.{
        .{ .invoke_static_range = .{ .m = .{ .class = playback, .name = "stopped", .ret = "V", .params = &.{"Landroid/app/Service;"} }, .first = 0, .count = 1 } },
        .{ .invoke_super = .{ .m = .{ .class = "Landroid/app/Service;", .name = "onDestroy", .ret = "V" }, .regs = &.{0} } },
        .return_void,
    } } },
    // onBind: null, a service that no other app binds.
    .{ .name = "onBind", .ret = "Landroid/os/IBinder;", .params = &.{"Landroid/content/Intent;"}, .flags = dex.acc_public, .code = .{ .registers = 3, .ins = 2, .outs = 0, .insns = &.{
        .{ .const4 = .{ .a = 0, .v = 0 } },
        .{ .return_object = 0 },
    } } },
};

pub const main_activity = "Lorg/ztk/Main;";
const native_activity = "Landroid/app/NativeActivity;";

const main_methods = [_]dex.MethodDef{
    .{ .name = "<init>", .ret = "V", .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 1, .ins = 1, .outs = 1, .insns = &.{
        .{ .invoke_direct = .{ .m = .{ .class = native_activity, .name = "<init>", .ret = "V" }, .regs = &.{0} } },
        .return_void,
    } } },
    // onNewIntent: super.onNewIntent(intent), then setIntent(intent).
    .{ .name = "onNewIntent", .ret = "V", .params = &.{"Landroid/content/Intent;"}, .flags = dex.acc_protected, .code = .{ .registers = 2, .ins = 2, .outs = 2, .insns = &.{
        .{ .invoke_super = .{ .m = .{ .class = native_activity, .name = "onNewIntent", .ret = "V", .params = &.{"Landroid/content/Intent;"} }, .regs = &.{ 0, 1 } } },
        .{ .invoke_virtual_range = .{ .m = .{ .class = "Landroid/app/Activity;", .name = "setIntent", .ret = "V", .params = &.{"Landroid/content/Intent;"} }, .first = 0, .count = 2 } },
        .return_void,
    } } },
};

pub const field = "Lorg/ztk/Field;";
pub const input = "Lorg/ztk/Input;";
const view_cls = "Landroid/view/View;";
const base_input = "Landroid/view/inputmethod/BaseInputConnection;";
const char_seq = "Ljava/lang/CharSequence;";

const field_methods = [_]dex.MethodDef{
    .{ .name = "<init>", .ret = "V", .params = &.{"Landroid/content/Context;"}, .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 2, .ins = 2, .outs = 2, .insns = &.{
        .{ .invoke_direct = .{ .m = .{ .class = view_cls, .name = "<init>", .ret = "V", .params = &.{"Landroid/content/Context;"} }, .regs = &.{ 0, 1 } } },
        .return_void,
    } } },
    .{ .name = "onCheckIsTextEditor", .ret = "Z", .flags = dex.acc_public, .code = .{ .registers = 2, .ins = 1, .outs = 0, .insns = &.{
        .{ .const4 = .{ .a = 0, .v = 1 } },
        .{ .@"return" = 0 },
    } } },
    .{ .name = "onCreateInputConnection", .ret = "Landroid/view/inputmethod/InputConnection;", .params = &.{"Landroid/view/inputmethod/EditorInfo;"}, .flags = dex.acc_public, .code = .{ .registers = 2, .ins = 2, .outs = 2, .insns = &.{
        .{ .invoke_static_range = .{ .m = .{ .class = field, .name = "connect", .ret = "Landroid/view/inputmethod/InputConnection;", .params = &.{ view_cls, "Landroid/view/inputmethod/EditorInfo;" } }, .first = 0, .count = 2 } },
        .{ .move_result_object = 0 },
        .{ .return_object = 0 },
    } } },
    .{ .name = "connect", .ret = "Landroid/view/inputmethod/InputConnection;", .params = &.{ view_cls, "Landroid/view/inputmethod/EditorInfo;" }, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
};

/// The kind of a parameter of a method of `Input`: the text, the first
/// number, the second number, or a parameter that the native method does
/// not get.
const P = enum { text, a, b, skip };

/// A method of `Input` that returns a boolean: it calls the native
/// `edit(what, text, a, b)` with its parameters in that order and gives
/// its result. Registers: v0 to v3 are the arguments of `edit`, then
/// `this`, then the parameters.
fn editMethod(comptime name: []const u8, comptime params: []const []const u8, comptime kinds: []const P, comptime what: i16) dex.MethodDef {
    const ins: u16 = 1 + params.len;
    const first: u16 = 4 + 1;
    var list: []const dex.Insn = &.{
        .{ .const16 = .{ .a = 0, .v = what } },
        .{ .const4 = .{ .a = 1, .v = 0 } },
        .{ .const4 = .{ .a = 2, .v = 0 } },
        .{ .const4 = .{ .a = 3, .v = 0 } },
    };
    for (kinds, 0..) |k, i| {
        const reg: u16 = first + i;
        list = list ++ switch (k) {
            .text => [_]dex.Insn{.{ .move_object_from16 = .{ .a = 1, .b = reg } }},
            .a => [_]dex.Insn{.{ .move_from16 = .{ .a = 2, .b = reg } }},
            .b => [_]dex.Insn{.{ .move_from16 = .{ .a = 3, .b = reg } }},
            .skip => [_]dex.Insn{},
        };
    }
    list = list ++ [_]dex.Insn{
        .{ .invoke_static_range = .{ .m = .{ .class = input, .name = "edit", .ret = "Z", .params = &.{ "I", char_seq, "I", "I" } }, .first = 0, .count = 4 } },
        .{ .move_result = 0 },
        .{ .@"return" = 0 },
    };
    return .{ .name = name, .ret = "Z", .params = params, .flags = dex.acc_public, .code = .{ .registers = 4 + ins, .ins = ins, .outs = 4, .insns = list } };
}

/// A method of `Input` that returns text: it calls the native
/// `text(what, n)` with its first parameter.
fn textMethod(comptime name: []const u8, comptime params: []const []const u8, comptime what: i16) dex.MethodDef {
    const ins: u16 = 1 + params.len;
    return .{ .name = name, .ret = char_seq, .params = params, .flags = dex.acc_public, .code = .{ .registers = 2 + ins, .ins = ins, .outs = 2, .insns = &.{
        .{ .const16 = .{ .a = 0, .v = what } },
        .{ .move_from16 = .{ .a = 1, .b = 3 } },
        .{ .invoke_static_range = .{ .m = .{ .class = input, .name = "text", .ret = char_seq, .params = &.{ "I", "I" } }, .first = 0, .count = 2 } },
        .{ .move_result_object = 0 },
        .{ .return_object = 0 },
    } } };
}

const input_methods = [_]dex.MethodDef{
    // Input(View v): super(v, true), a full editor.
    .{ .name = "<init>", .ret = "V", .params = &.{view_cls}, .flags = dex.acc_public | dex.acc_constructor, .code = .{ .registers = 3, .ins = 2, .outs = 3, .insns = &.{
        .{ .const4 = .{ .a = 0, .v = 1 } },
        .{ .invoke_direct = .{ .m = .{ .class = base_input, .name = "<init>", .ret = "V", .params = &.{ view_cls, "Z" } }, .regs = &.{ 1, 2, 0 } } },
        .return_void,
    } } },
    editMethod("commitText", &.{ char_seq, "I" }, &.{ .text, .a }, 1),
    editMethod("setComposingText", &.{ char_seq, "I" }, &.{ .text, .a }, 2),
    editMethod("finishComposingText", &.{}, &.{}, 3),
    editMethod("deleteSurroundingText", &.{ "I", "I" }, &.{ .a, .b }, 4),
    editMethod("deleteSurroundingTextInCodePoints", &.{ "I", "I" }, &.{ .a, .b }, 5),
    editMethod("setSelection", &.{ "I", "I" }, &.{ .a, .b }, 6),
    editMethod("setComposingRegion", &.{ "I", "I" }, &.{ .a, .b }, 7),
    editMethod("performEditorAction", &.{"I"}, &.{.a}, 8),
    textMethod("getTextBeforeCursor", &.{ "I", "I" }, 1),
    textMethod("getTextAfterCursor", &.{ "I", "I" }, 2),
    textMethod("getSelectedText", &.{"I"}, 3),
    .{ .name = "edit", .ret = "Z", .params = &.{ "I", char_seq, "I", "I" }, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "text", .ret = char_seq, .params = &.{ "I", "I" }, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
};

/// The web views of `ztk::webview` (src/webview/android.zig). `WebClient`
/// extends `WebViewClient` and `WebChrome` extends `WebChromeClient`; each
/// keeps the id of its view, and each method calls a native method of
/// `WebClient`:
///
///   page(id, what, text)            a page started (0) or ended (1) its
///                                   load, the URL changed (2), the web
///                                   process ended (3), the title changed (4)
///   nav(id, url)                    shouldOverrideUrlLoading: true blocks it
///   prompt(id, message, value, r)   onJsPrompt: the message channel of the
///                                   bridge; true when the native method
///                                   answered `r`
const web_view = "Landroid/webkit/WebView;";
const string = "Ljava/lang/String;";
const page_params = [_][]const u8{ "J", "I", string };
const prompt_params = [_][]const u8{ "J", string, string, "Landroid/webkit/JsPromptResult;" };

/// A method that calls `page(id, what, URL)` with the parameter of the
/// URL at `url` (a register after `this`), or null with `url` 0. `this`
/// is the register 4. A method that returns a boolean gives true.
fn pageMethod(comptime class: []const u8, comptime name: []const u8, comptime ret: []const u8, comptime params: []const []const u8, comptime what: i16, comptime url: u16) dex.MethodDef {
    const ins: u16 = 1 + comptime words(params);
    const z = ret[0] == 'Z';
    const tail: []const dex.Insn = if (z) &.{ .{ .const4 = .{ .a = 0, .v = 1 } }, .{ .@"return" = 0 } } else &.{.return_void};
    return .{ .name = name, .ret = ret, .params = params, .flags = dex.acc_public, .code = .{ .registers = 4 + ins, .ins = ins, .outs = 4, .insns = &[_]dex.Insn{
        .{ .iget_wide = .{ .a = 0, .b = 4, .f = idField(class) } },
        .{ .const16 = .{ .a = 2, .v = what } },
        if (url == 0) .{ .const4 = .{ .a = 3, .v = 0 } } else .{ .move_object_from16 = .{ .a = 3, .b = 4 + url } },
        .{ .invoke_static_range = .{ .m = .{ .class = web_client, .name = "page", .ret = "V", .params = &page_params }, .first = 0, .count = 4 } },
    } ++ tail } };
}

const web_client_methods = [_]dex.MethodDef{
    constructor(web_client, "Landroid/webkit/WebViewClient;"),
    .{ .name = "page", .ret = "V", .params = &page_params, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "nav", .ret = "Z", .params = &.{ "J", string }, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    .{ .name = "prompt", .ret = "Z", .params = &prompt_params, .flags = dex.acc_public | dex.acc_static | dex.acc_native },
    pageMethod(web_client, "onPageStarted", "V", &.{ web_view, string, "Landroid/graphics/Bitmap;" }, 0, 2),
    pageMethod(web_client, "onPageFinished", "V", &.{ web_view, string }, 1, 2),
    pageMethod(web_client, "doUpdateVisitedHistory", "V", &.{ web_view, string, "Z" }, 2, 2),
    pageMethod(web_client, "onRenderProcessGone", "Z", &.{ web_view, "Landroid/webkit/RenderProcessGoneDetail;" }, 3, 0),
    // shouldOverrideUrlLoading(view, url): nav(id, url). The default of
    // the variant with a WebResourceRequest calls this one.
    .{ .name = "shouldOverrideUrlLoading", .ret = "Z", .params = &.{ web_view, string }, .flags = dex.acc_public, .code = .{ .registers = 6, .ins = 3, .outs = 3, .insns = &.{
        .{ .iget_wide = .{ .a = 0, .b = 3, .f = idField(web_client) } },
        .{ .move_object_from16 = .{ .a = 2, .b = 5 } },
        .{ .invoke_static_range = .{ .m = .{ .class = web_client, .name = "nav", .ret = "Z", .params = &.{ "J", string } }, .first = 0, .count = 3 } },
        .{ .move_result = 0 },
        .{ .@"return" = 0 },
    } } },
};

const web_chrome_methods = [_]dex.MethodDef{
    constructor(web_chrome, "Landroid/webkit/WebChromeClient;"),
    pageMethod(web_chrome, "onReceivedTitle", "V", &.{ web_view, string }, 4, 2),
    // onJsPrompt(view, url, message, value, result): prompt(id, message, value, result).
    .{ .name = "onJsPrompt", .ret = "Z", .params = &.{ web_view, string, string, string, "Landroid/webkit/JsPromptResult;" }, .flags = dex.acc_public, .code = .{ .registers = 11, .ins = 6, .outs = 5, .insns = &.{
        .{ .iget_wide = .{ .a = 0, .b = 5, .f = idField(web_chrome) } },
        .{ .move_object_from16 = .{ .a = 2, .b = 8 } },
        .{ .move_object_from16 = .{ .a = 3, .b = 9 } },
        .{ .move_object_from16 = .{ .a = 4, .b = 10 } },
        .{ .invoke_static_range = .{ .m = .{ .class = web_client, .name = "prompt", .ret = "Z", .params = &prompt_params }, .first = 0, .count = 5 } },
        .{ .move_result = 0 },
        .{ .@"return" = 0 },
    } } },
};

const private_final = dex.acc_private | dex.acc_final;

pub const classes = [_]dex.ClassDef{
    .{ .name = listener, .interfaces = &interfaces, .fields = &.{.{ .name = "id", .type = "J", .flags = private_final }}, .methods = listener_methods },
    .{ .name = adapter, .super = "Landroid/widget/BaseAdapter;", .fields = &.{.{ .name = "id", .type = "J", .flags = private_final }}, .methods = &adapter_methods },
    .{ .name = back, .interfaces = &.{"Landroid/window/OnBackInvokedCallback;"}, .fields = &.{.{ .name = "id", .type = "J", .flags = private_final }}, .methods = &back_methods },
    .{ .name = picker, .super = "Landroid/app/Activity;", .flags = dex.acc_public, .methods = &picker_methods },
    .{ .name = permit, .super = "Landroid/app/Activity;", .flags = dex.acc_public, .methods = &permit_methods },
    .{ .name = main_activity, .super = native_activity, .flags = dex.acc_public, .methods = &main_methods },
    .{ .name = playback, .super = "Landroid/app/Service;", .flags = dex.acc_public, .methods = &playback_methods },
    .{ .name = field, .super = view_cls, .flags = dex.acc_public, .methods = &field_methods },
    .{ .name = input, .super = base_input, .flags = dex.acc_public, .methods = &input_methods },
    .{ .name = web_client, .super = "Landroid/webkit/WebViewClient;", .flags = dex.acc_public, .fields = &.{.{ .name = "id", .type = "J", .flags = private_final }}, .methods = &web_client_methods },
    .{ .name = web_chrome, .super = "Landroid/webkit/WebChromeClient;", .flags = dex.acc_public, .fields = &.{.{ .name = "id", .type = "J", .flags = private_final }}, .methods = &web_chrome_methods },
};

/// The bytes of `classes.dex`.
pub fn bytes(a: std.mem.Allocator) dex.Error![]u8 {
    return dex.write(a, &classes);
}

test "dexztk: the classes make a dex file, the same bytes each time" {
    const a = std.testing.allocator;
    const x = try bytes(a);
    defer a.free(x);
    const y = try bytes(a);
    defer a.free(y);
    try std.testing.expectEqualSlices(u8, x, y);
    try std.testing.expectEqual(@as(u32, 11), std.mem.readInt(u32, x[96..100], .little));
    try std.testing.expect(x.len < 12288);
}
