//! The types of the C API of CEF (API version 15600) for Linux, for
//! the Chromium engine of `ztk::webview` (`cef.zig`, ztk#1871). Do not
//! edit: `tools/cef-capi.tcl` writes it from the headers of a minimal
//! distribution of CEF with `zig translate-c`, keeps the types, the
//! structs, and the constants of CEF, and drops the functions, which
//! `cef.zig` loads with `dlopen`.
//!
//! The headers are Copyright (c) 2008-2020 Marshall A. Greenblatt, and portions
//! Copyright (c) 2006-2009 Google Inc., under the BSD 3-Clause license
//! (licenses/cef-license.txt).
//! SPDX-License-Identifier: BSD-3-Clause

const wchar_t = c_int;
const char16_t = u16;
const XEvent = anyopaque;

pub const struct__cef_string_wide_t = extern struct {
    str: [*c]wchar_t = null,
    length: usize = 0,
    dtor: ?*const fn (str: [*c]wchar_t) callconv(.c) void = null,
};

pub const cef_string_wide_t = struct__cef_string_wide_t;

pub const struct__cef_string_utf8_t = extern struct {
    str: [*c]u8 = null,
    length: usize = 0,
    dtor: ?*const fn (str: [*c]u8) callconv(.c) void = null,
};

pub const cef_string_utf8_t = struct__cef_string_utf8_t;

pub const struct__cef_string_utf16_t = extern struct {
    str: [*c]char16_t = null,
    length: usize = 0,
    dtor: ?*const fn (str: [*c]char16_t) callconv(.c) void = null,
};

pub const cef_string_utf16_t = struct__cef_string_utf16_t;

pub const cef_string_userfree_wide_t = [*c]cef_string_wide_t;

pub const cef_string_userfree_utf8_t = [*c]cef_string_utf8_t;

pub const cef_string_userfree_utf16_t = [*c]cef_string_utf16_t;

pub const cef_char_t = char16_t;

pub const cef_string_userfree_t = cef_string_userfree_utf16_t;

pub const cef_string_t = cef_string_utf16_t;

pub const struct__cef_string_list_t = opaque {
};

pub const cef_string_list_t = ?*struct__cef_string_list_t;

pub const struct__cef_string_map_t = opaque {
};

pub const cef_string_map_t = ?*struct__cef_string_map_t;

pub const struct__cef_string_multimap_t = opaque {
};

pub const cef_string_multimap_t = ?*struct__cef_string_multimap_t;

pub const struct__cef_basetime_t = extern struct {
    val: i64 = 0,
};

pub const cef_basetime_t = struct__cef_basetime_t;

pub const struct__cef_time_t = extern struct {
    year: c_int = 0,
    month: c_int = 0,
    day_of_week: c_int = 0,
    day_of_month: c_int = 0,
    hour: c_int = 0,
    minute: c_int = 0,
    second: c_int = 0,
    millisecond: c_int = 0,
};

pub const cef_time_t = struct__cef_time_t;

pub const CEF_CONTENT_SETTING_TYPE_COOKIES: c_int = 0;

pub const CEF_CONTENT_SETTING_TYPE_IMAGES: c_int = 1;

pub const CEF_CONTENT_SETTING_TYPE_JAVASCRIPT: c_int = 2;

pub const CEF_CONTENT_SETTING_TYPE_POPUPS: c_int = 3;

pub const CEF_CONTENT_SETTING_TYPE_GEOLOCATION: c_int = 4;

pub const CEF_CONTENT_SETTING_TYPE_NOTIFICATIONS: c_int = 5;

pub const CEF_CONTENT_SETTING_TYPE_AUTO_SELECT_CERTIFICATE: c_int = 6;

pub const CEF_CONTENT_SETTING_TYPE_MIXEDSCRIPT: c_int = 7;

pub const CEF_CONTENT_SETTING_TYPE_MEDIASTREAM_MIC: c_int = 8;

pub const CEF_CONTENT_SETTING_TYPE_MEDIASTREAM_CAMERA: c_int = 9;

pub const CEF_CONTENT_SETTING_TYPE_PROTOCOL_HANDLERS: c_int = 10;

pub const CEF_CONTENT_SETTING_TYPE_DEPRECATED_PPAPI_BROKER: c_int = 11;

pub const CEF_CONTENT_SETTING_TYPE_AUTOMATIC_DOWNLOADS: c_int = 12;

pub const CEF_CONTENT_SETTING_TYPE_MIDI_SYSEX: c_int = 13;

pub const CEF_CONTENT_SETTING_TYPE_SSL_CERT_DECISIONS: c_int = 14;

pub const CEF_CONTENT_SETTING_TYPE_PROTECTED_MEDIA_IDENTIFIER: c_int = 15;

pub const CEF_CONTENT_SETTING_TYPE_APP_BANNER: c_int = 16;

pub const CEF_CONTENT_SETTING_TYPE_SITE_ENGAGEMENT: c_int = 17;

pub const CEF_CONTENT_SETTING_TYPE_PERSISTENT_STORAGE: c_int = 18;

pub const CEF_CONTENT_SETTING_TYPE_USB_CHOOSER_DATA: c_int = 19;

pub const CEF_CONTENT_SETTING_TYPE_BLUETOOTH_GUARD: c_int = 20;

pub const CEF_CONTENT_SETTING_TYPE_BACKGROUND_SYNC: c_int = 21;

pub const CEF_CONTENT_SETTING_TYPE_AUTOPLAY: c_int = 22;

pub const CEF_CONTENT_SETTING_TYPE_IMPORTANT_SITE_INFO: c_int = 23;

pub const CEF_CONTENT_SETTING_TYPE_PERMISSION_AUTOBLOCKER_DATA: c_int = 24;

pub const CEF_CONTENT_SETTING_TYPE_ADS: c_int = 25;

pub const CEF_CONTENT_SETTING_TYPE_ADS_DATA: c_int = 26;

pub const CEF_CONTENT_SETTING_TYPE_MIDI: c_int = 27;

pub const CEF_CONTENT_SETTING_TYPE_PASSWORD_PROTECTION: c_int = 28;

pub const CEF_CONTENT_SETTING_TYPE_MEDIA_ENGAGEMENT: c_int = 29;

pub const CEF_CONTENT_SETTING_TYPE_SOUND: c_int = 30;

pub const CEF_CONTENT_SETTING_TYPE_CLIENT_HINTS: c_int = 31;

pub const CEF_CONTENT_SETTING_TYPE_SENSORS: c_int = 32;

pub const CEF_CONTENT_SETTING_TYPE_DEPRECATED_ACCESSIBILITY_EVENTS: c_int = 33;

pub const CEF_CONTENT_SETTING_TYPE_PAYMENT_HANDLER: c_int = 34;

pub const CEF_CONTENT_SETTING_TYPE_USB_GUARD: c_int = 35;

pub const CEF_CONTENT_SETTING_TYPE_BACKGROUND_FETCH: c_int = 36;

pub const CEF_CONTENT_SETTING_TYPE_INTENT_PICKER_DISPLAY: c_int = 37;

pub const CEF_CONTENT_SETTING_TYPE_IDLE_DETECTION: c_int = 38;

pub const CEF_CONTENT_SETTING_TYPE_SERIAL_GUARD: c_int = 39;

pub const CEF_CONTENT_SETTING_TYPE_SERIAL_CHOOSER_DATA: c_int = 40;

pub const CEF_CONTENT_SETTING_TYPE_PERIODIC_BACKGROUND_SYNC: c_int = 41;

pub const CEF_CONTENT_SETTING_TYPE_BLUETOOTH_SCANNING: c_int = 42;

pub const CEF_CONTENT_SETTING_TYPE_HID_GUARD: c_int = 43;

pub const CEF_CONTENT_SETTING_TYPE_HID_CHOOSER_DATA: c_int = 44;

pub const CEF_CONTENT_SETTING_TYPE_WAKE_LOCK_SCREEN: c_int = 45;

pub const CEF_CONTENT_SETTING_TYPE_WAKE_LOCK_SYSTEM: c_int = 46;

pub const CEF_CONTENT_SETTING_TYPE_LEGACY_COOKIE_ACCESS: c_int = 47;

pub const CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_WRITE_GUARD: c_int = 48;

pub const CEF_CONTENT_SETTING_TYPE_NFC: c_int = 49;

pub const CEF_CONTENT_SETTING_TYPE_BLUETOOTH_CHOOSER_DATA: c_int = 50;

pub const CEF_CONTENT_SETTING_TYPE_CLIPBOARD_READ_WRITE: c_int = 51;

pub const CEF_CONTENT_SETTING_TYPE_CLIPBOARD_SANITIZED_WRITE: c_int = 52;

pub const CEF_CONTENT_SETTING_TYPE_SAFE_BROWSING_URL_CHECK_DATA: c_int = 53;

pub const CEF_CONTENT_SETTING_TYPE_VR: c_int = 54;

pub const CEF_CONTENT_SETTING_TYPE_AR: c_int = 55;

pub const CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_READ_GUARD: c_int = 56;

pub const CEF_CONTENT_SETTING_TYPE_STORAGE_ACCESS: c_int = 57;

pub const CEF_CONTENT_SETTING_TYPE_CAMERA_PAN_TILT_ZOOM: c_int = 58;

pub const CEF_CONTENT_SETTING_TYPE_WINDOW_MANAGEMENT: c_int = 59;

pub const CEF_CONTENT_SETTING_TYPE_INSECURE_PRIVATE_NETWORK_DEPRECATED: c_int = 60;

pub const CEF_CONTENT_SETTING_TYPE_LOCAL_FONTS: c_int = 61;

pub const CEF_CONTENT_SETTING_TYPE_PERMISSION_AUTOREVOCATION_DATA: c_int = 62;

pub const CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_LAST_PICKED_DIRECTORY: c_int = 63;

pub const CEF_CONTENT_SETTING_TYPE_DISPLAY_CAPTURE: c_int = 64;

pub const CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_ACCESS_CHOOSER_DATA: c_int = 65;

pub const CEF_CONTENT_SETTING_TYPE_FEDERATED_IDENTITY_SHARING: c_int = 66;

pub const CEF_CONTENT_SETTING_TYPE_JAVASCRIPT_JIT: c_int = 67;

pub const CEF_CONTENT_SETTING_TYPE_HTTP_ALLOWED: c_int = 68;

pub const CEF_CONTENT_SETTING_TYPE_FORMFILL_METADATA: c_int = 69;

pub const CEF_CONTENT_SETTING_TYPE_DEPRECATED_FEDERATED_IDENTITY_ACTIVE_SESSION: c_int = 70;

pub const CEF_CONTENT_SETTING_TYPE_AUTO_DARK_WEB_CONTENT: c_int = 71;

pub const CEF_CONTENT_SETTING_TYPE_REQUEST_DESKTOP_SITE: c_int = 72;

pub const CEF_CONTENT_SETTING_TYPE_FEDERATED_IDENTITY_API: c_int = 73;

pub const CEF_CONTENT_SETTING_TYPE_NOTIFICATION_INTERACTIONS: c_int = 74;

pub const CEF_CONTENT_SETTING_TYPE_REDUCED_ACCEPT_LANGUAGE: c_int = 75;

pub const CEF_CONTENT_SETTING_TYPE_NOTIFICATION_PERMISSION_REVIEW: c_int = 76;

pub const CEF_CONTENT_SETTING_TYPE_PRIVATE_NETWORK_GUARD_DEPRECATED: c_int = 77;

pub const CEF_CONTENT_SETTING_TYPE_PRIVATE_NETWORK_CHOOSER_DATA_DEPRECATED: c_int = 78;

pub const CEF_CONTENT_SETTING_TYPE_FEDERATED_IDENTITY_IDENTITY_PROVIDER_SIGNIN_STATUS: c_int = 79;

pub const CEF_CONTENT_SETTING_TYPE_REVOKED_UNUSED_SITE_PERMISSIONS: c_int = 80;

pub const CEF_CONTENT_SETTING_TYPE_TOP_LEVEL_STORAGE_ACCESS: c_int = 81;

pub const CEF_CONTENT_SETTING_TYPE_FEDERATED_IDENTITY_AUTO_REAUTHN_PERMISSION: c_int = 82;

pub const CEF_CONTENT_SETTING_TYPE_FEDERATED_IDENTITY_IDENTITY_PROVIDER_REGISTRATION: c_int = 83;

pub const CEF_CONTENT_SETTING_TYPE_ANTI_ABUSE: c_int = 84;

pub const CEF_CONTENT_SETTING_TYPE_THIRD_PARTY_STORAGE_PARTITIONING_DEPRECATED: c_int = 85;

pub const CEF_CONTENT_SETTING_TYPE_HTTPS_ENFORCED: c_int = 86;

pub const CEF_CONTENT_SETTING_TYPE_ALL_SCREEN_CAPTURE: c_int = 87;

pub const CEF_CONTENT_SETTING_TYPE_COOKIE_CONTROLS_METADATA: c_int = 88;

pub const CEF_CONTENT_SETTING_TYPE_TPCD_HEURISTICS_GRANTS_DEPRECATED: c_int = 89;

pub const CEF_CONTENT_SETTING_TYPE_TPCD_METADATA_GRANTS_DEPRECATED: c_int = 90;

pub const CEF_CONTENT_SETTING_TYPE_TPCD_TRIAL_DEPRECATED: c_int = 91;

pub const CEF_CONTENT_SETTING_TYPE_TOP_LEVEL_TPCD_TRIAL_DEPRECATED: c_int = 92;

pub const CEF_CONTENT_SETTING_TYPE_TOP_LEVEL_TPCD_ORIGIN_TRIAL_DEPRECATED: c_int = 93;

pub const CEF_CONTENT_SETTING_TYPE_AUTO_PICTURE_IN_PICTURE: c_int = 94;

pub const CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_ACCESS_EXTENDED_PERMISSION: c_int = 95;

pub const CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_ACCESS_RESTORE_PERMISSION: c_int = 96;

pub const CEF_CONTENT_SETTING_TYPE_CAPTURED_SURFACE_CONTROL: c_int = 97;

pub const CEF_CONTENT_SETTING_TYPE_SMART_CARD_GUARD: c_int = 98;

pub const CEF_CONTENT_SETTING_TYPE_SMART_CARD_DATA: c_int = 99;

pub const CEF_CONTENT_SETTING_TYPE_WEB_PRINTING: c_int = 100;

pub const CEF_CONTENT_SETTING_TYPE_AUTOMATIC_FULLSCREEN: c_int = 101;

pub const CEF_CONTENT_SETTING_TYPE_SUB_APP_INSTALLATION_PROMPTS: c_int = 102;

pub const CEF_CONTENT_SETTING_TYPE_SPEAKER_SELECTION: c_int = 103;

pub const CEF_CONTENT_SETTING_TYPE_DIRECT_SOCKETS: c_int = 104;

pub const CEF_CONTENT_SETTING_TYPE_KEYBOARD_LOCK: c_int = 105;

pub const CEF_CONTENT_SETTING_TYPE_POINTER_LOCK: c_int = 106;

pub const CEF_CONTENT_SETTING_TYPE_REVOKED_ABUSIVE_NOTIFICATION_PERMISSIONS: c_int = 107;

pub const CEF_CONTENT_SETTING_TYPE_TRACKING_PROTECTION_DEPRECATED: c_int = 108;

pub const CEF_CONTENT_SETTING_TYPE_DISPLAY_MEDIA_SYSTEM_AUDIO: c_int = 109;

pub const CEF_CONTENT_SETTING_TYPE_JAVASCRIPT_OPTIMIZER: c_int = 110;

pub const CEF_CONTENT_SETTING_TYPE_STORAGE_ACCESS_HEADER_ORIGIN_TRIAL_DEPRECATED: c_int = 111;

pub const CEF_CONTENT_SETTING_TYPE_HAND_TRACKING: c_int = 112;

pub const CEF_CONTENT_SETTING_TYPE_WEB_APP_INSTALLATION: c_int = 113;

pub const CEF_CONTENT_SETTING_TYPE_DIRECT_SOCKETS_PRIVATE_NETWORK_ACCESS_DEPRECATED: c_int = 114;

pub const CEF_CONTENT_SETTING_TYPE_LEGACY_COOKIE_SCOPE: c_int = 115;

pub const CEF_CONTENT_SETTING_TYPE_ARE_SUSPICIOUS_NOTIFICATIONS_ALLOWLISTED_BY_USER: c_int = 116;

pub const CEF_CONTENT_SETTING_TYPE_CONTROLLED_FRAME: c_int = 117;

pub const CEF_CONTENT_SETTING_TYPE_REVOKED_DISRUPTIVE_NOTIFICATION_PERMISSIONS: c_int = 118;

pub const CEF_CONTENT_SETTING_TYPE_LOCAL_NETWORK_ACCESS: c_int = 119;

pub const CEF_CONTENT_SETTING_TYPE_ON_DEVICE_SPEECH_RECOGNITION_LANGUAGES_DOWNLOADED: c_int = 120;

pub const CEF_CONTENT_SETTING_TYPE_INITIALIZED_TRANSLATIONS: c_int = 121;

pub const CEF_CONTENT_SETTING_TYPE_SUSPICIOUS_NOTIFICATION_IDS: c_int = 122;

pub const CEF_CONTENT_SETTING_TYPE_GEOLOCATION_WITH_OPTIONS: c_int = 123;

pub const CEF_CONTENT_SETTING_TYPE_DEVICE_ATTRIBUTES: c_int = 124;

pub const CEF_CONTENT_SETTING_TYPE_PERMISSION_ACTIONS_HISTORY: c_int = 125;

pub const CEF_CONTENT_SETTING_TYPE_SUSPICIOUS_NOTIFICATION_SHOW_ORIGINAL: c_int = 126;

pub const CEF_CONTENT_SETTING_TYPE_LOCAL_NETWORK: c_int = 127;

pub const CEF_CONTENT_SETTING_TYPE_LOOPBACK_NETWORK: c_int = 128;

pub const CEF_CONTENT_SETTING_TYPE_SUB_APPS_WITHOUT_PROMPTS: c_int = 129;

pub const CEF_CONTENT_SETTING_TYPE_INLINE_CUE_MENU: c_int = 130;

pub const CEF_CONTENT_SETTING_TYPE_SUSPICIOUS_SITE_WARNING_DATA: c_int = 131;

pub const CEF_CONTENT_SETTING_TYPE_NUM_VALUES: c_int = 132;

pub const cef_content_setting_types_t = c_uint;

pub const CEF_CONTENT_SETTING_VALUE_DEFAULT: c_int = 0;

pub const CEF_CONTENT_SETTING_VALUE_ALLOW: c_int = 1;

pub const CEF_CONTENT_SETTING_VALUE_BLOCK: c_int = 2;

pub const CEF_CONTENT_SETTING_VALUE_ASK: c_int = 3;

pub const CEF_CONTENT_SETTING_VALUE_SESSION_ONLY: c_int = 4;

pub const CEF_CONTENT_SETTING_VALUE_DETECT_IMPORTANT_CONTENT_DEPRECATED: c_int = 5;

pub const CEF_CONTENT_SETTING_VALUE_NUM_VALUES: c_int = 6;

pub const cef_content_setting_values_t = c_uint;

pub const struct__cef_point_t = extern struct {
    x: c_int = 0,
    y: c_int = 0,
};

pub const cef_point_t = struct__cef_point_t;

pub const struct__cef_rect_t = extern struct {
    x: c_int = 0,
    y: c_int = 0,
    width: c_int = 0,
    height: c_int = 0,
};

pub const cef_rect_t = struct__cef_rect_t;

pub const struct__cef_size_t = extern struct {
    width: c_int = 0,
    height: c_int = 0,
};

pub const cef_size_t = struct__cef_size_t;

pub const struct__cef_insets_t = extern struct {
    top: c_int = 0,
    left: c_int = 0,
    bottom: c_int = 0,
    right: c_int = 0,
};

pub const cef_insets_t = struct__cef_insets_t;

pub const CEF_COLOR_TYPE_RGBA_8888: c_int = 0;

pub const CEF_COLOR_TYPE_BGRA_8888: c_int = 1;

pub const CEF_COLOR_TYPE_NUM_VALUES: c_int = 2;

pub const cef_color_type_t = c_uint;

pub const struct__cef_accelerated_paint_info_common_t = extern struct {
    size: usize = 0,
    timestamp: u64 = 0,
    coded_size: cef_size_t = @import("std").mem.zeroes(cef_size_t),
    visible_rect: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    content_rect: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    source_size: cef_size_t = @import("std").mem.zeroes(cef_size_t),
    capture_update_rect: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    region_capture_rect: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    capture_counter: u64 = 0,
    has_capture_update_rect: u8 = 0,
    has_region_capture_rect: u8 = 0,
    has_source_size: u8 = 0,
    has_capture_counter: u8 = 0,
};

pub const cef_accelerated_paint_info_common_t = struct__cef_accelerated_paint_info_common_t;

pub const CEF_RUNTIME_STYLE_DEFAULT: c_int = 0;

pub const CEF_RUNTIME_STYLE_CHROME: c_int = 1;

pub const CEF_RUNTIME_STYLE_ALLOY: c_int = 2;

pub const cef_runtime_style_t = c_uint;

pub const cef_cursor_handle_t = c_ulong;

pub const cef_event_handle_t = ?*XEvent;

pub const cef_window_handle_t = c_ulong;

pub const struct__cef_main_args_t = extern struct {
    argc: c_int = 0,
    argv: [*c][*c]u8 = null,
};

pub const cef_main_args_t = struct__cef_main_args_t;

pub const struct__cef_window_info_t = extern struct {
    size: usize = 0,
    window_name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    bounds: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    parent_window: cef_window_handle_t = 0,
    windowless_rendering_enabled: c_int = 0,
    shared_texture_enabled: c_int = 0,
    external_begin_frame_enabled: c_int = 0,
    window: cef_window_handle_t = 0,
    runtime_style: cef_runtime_style_t = @import("std").mem.zeroes(cef_runtime_style_t),
};

pub const cef_window_info_t = struct__cef_window_info_t;

pub const struct__cef_accelerated_paint_native_pixmap_plane_info_t = extern struct {
    stride: u32 = 0,
    offset: u64 = 0,
    size: u64 = 0,
    fd: c_int = 0,
};

pub const cef_accelerated_paint_native_pixmap_plane_t = struct__cef_accelerated_paint_native_pixmap_plane_info_t;

pub const struct__cef_accelerated_paint_info_t = extern struct {
    size: usize = 0,
    planes: [4]cef_accelerated_paint_native_pixmap_plane_t = @import("std").mem.zeroes([4]cef_accelerated_paint_native_pixmap_plane_t),
    plane_count: c_int = 0,
    modifier: u64 = 0,
    format: cef_color_type_t = @import("std").mem.zeroes(cef_color_type_t),
    extra: cef_accelerated_paint_info_common_t = @import("std").mem.zeroes(cef_accelerated_paint_info_common_t),
};

pub const cef_accelerated_paint_info_t = struct__cef_accelerated_paint_info_t;

pub const cef_color_t = u32;

pub const LOGSEVERITY_DEFAULT: c_int = 0;

pub const LOGSEVERITY_VERBOSE: c_int = 1;

pub const LOGSEVERITY_DEBUG: c_int = 1;

pub const LOGSEVERITY_INFO: c_int = 2;

pub const LOGSEVERITY_WARNING: c_int = 3;

pub const LOGSEVERITY_ERROR: c_int = 4;

pub const LOGSEVERITY_FATAL: c_int = 5;

pub const LOGSEVERITY_DISABLE: c_int = 99;

pub const cef_log_severity_t = c_uint;

pub const LOG_ITEMS_DEFAULT: c_int = 0;

pub const LOG_ITEMS_NONE: c_int = 1;

pub const LOG_ITEMS_FLAG_PROCESS_ID: c_int = 2;

pub const LOG_ITEMS_FLAG_THREAD_ID: c_int = 4;

pub const LOG_ITEMS_FLAG_TIME_STAMP: c_int = 8;

pub const LOG_ITEMS_FLAG_TICK_COUNT: c_int = 16;

pub const cef_log_items_t = c_uint;

pub const STATE_DEFAULT: c_int = 0;

pub const STATE_ENABLED: c_int = 1;

pub const STATE_DISABLED: c_int = 2;

pub const cef_state_t = c_uint;

pub const struct__cef_settings_t = extern struct {
    size: usize = 0,
    no_sandbox: c_int = 0,
    browser_subprocess_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    framework_dir_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    main_bundle_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    multi_threaded_message_loop: c_int = 0,
    external_message_pump: c_int = 0,
    windowless_rendering_enabled: c_int = 0,
    command_line_args_disabled: c_int = 0,
    cache_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    root_cache_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    persist_session_cookies: c_int = 0,
    user_agent: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    user_agent_product: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    locale: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    log_file: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    log_severity: cef_log_severity_t = @import("std").mem.zeroes(cef_log_severity_t),
    log_items: cef_log_items_t = @import("std").mem.zeroes(cef_log_items_t),
    javascript_flags: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    resources_dir_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    locales_dir_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    remote_debugging_port: c_int = 0,
    uncaught_exception_stack_size: c_int = 0,
    background_color: cef_color_t = 0,
    accept_language_list: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    cookieable_schemes_list: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    cookieable_schemes_exclude_defaults: c_int = 0,
    chrome_policy_id: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    chrome_app_icon_id: c_int = 0,
    disable_signal_handlers: c_int = 0,
    use_views_default_popup: c_int = 0,
    keychain_service_name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    keychain_account_name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
};

pub const cef_settings_t = struct__cef_settings_t;

pub const struct__cef_request_context_settings_t = extern struct {
    size: usize = 0,
    cache_path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    persist_session_cookies: c_int = 0,
    accept_language_list: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    cookieable_schemes_list: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    cookieable_schemes_exclude_defaults: c_int = 0,
};

pub const cef_request_context_settings_t = struct__cef_request_context_settings_t;

pub const struct__cef_browser_settings_t = extern struct {
    size: usize = 0,
    windowless_frame_rate: c_int = 0,
    standard_font_family: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    fixed_font_family: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    serif_font_family: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    sans_serif_font_family: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    cursive_font_family: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    fantasy_font_family: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    default_font_size: c_int = 0,
    default_fixed_font_size: c_int = 0,
    minimum_font_size: c_int = 0,
    minimum_logical_font_size: c_int = 0,
    default_encoding: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    remote_fonts: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    javascript: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    javascript_close_windows: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    javascript_access_clipboard: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    javascript_dom_paste: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    image_loading: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    image_shrink_standalone_to_fit: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    text_area_resize: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    tab_to_links: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    local_storage: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    databases_deprecated: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    webgl: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    background_color: cef_color_t = 0,
    chrome_status_bubble: cef_state_t = @import("std").mem.zeroes(cef_state_t),
    chrome_zoom_bubble: cef_state_t = @import("std").mem.zeroes(cef_state_t),
};

pub const cef_browser_settings_t = struct__cef_browser_settings_t;

pub const RV_CANCEL: c_int = 0;

pub const RV_CONTINUE: c_int = 1;

pub const RV_CONTINUE_ASYNC: c_int = 2;

pub const cef_return_value_t = c_uint;

pub const struct__cef_urlparts_t = extern struct {
    size: usize = 0,
    spec: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    scheme: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    username: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    password: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    host: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    port: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    origin: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    query: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    fragment: cef_string_t = @import("std").mem.zeroes(cef_string_t),
};

pub const cef_urlparts_t = struct__cef_urlparts_t;

pub const CEF_COOKIE_PRIORITY_LOW: c_int = -1;

pub const CEF_COOKIE_PRIORITY_MEDIUM: c_int = 0;

pub const CEF_COOKIE_PRIORITY_HIGH: c_int = 1;

pub const cef_cookie_priority_t = c_int;

pub const CEF_COOKIE_SAME_SITE_UNSPECIFIED: c_int = 0;

pub const CEF_COOKIE_SAME_SITE_NO_RESTRICTION: c_int = 1;

pub const CEF_COOKIE_SAME_SITE_LAX_MODE: c_int = 2;

pub const CEF_COOKIE_SAME_SITE_STRICT_MODE: c_int = 3;

pub const CEF_COOKIE_SAME_SITE_NUM_VALUES: c_int = 4;

pub const cef_cookie_same_site_t = c_uint;

pub const struct__cef_cookie_t = extern struct {
    size: usize = 0,
    name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    value: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    domain: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    path: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    secure: c_int = 0,
    httponly: c_int = 0,
    creation: cef_basetime_t = @import("std").mem.zeroes(cef_basetime_t),
    last_access: cef_basetime_t = @import("std").mem.zeroes(cef_basetime_t),
    has_expires: c_int = 0,
    expires: cef_basetime_t = @import("std").mem.zeroes(cef_basetime_t),
    same_site: cef_cookie_same_site_t = @import("std").mem.zeroes(cef_cookie_same_site_t),
    priority: cef_cookie_priority_t = @import("std").mem.zeroes(cef_cookie_priority_t),
};

pub const cef_cookie_t = struct__cef_cookie_t;

pub const TS_ABNORMAL_TERMINATION: c_int = 0;

pub const TS_PROCESS_WAS_KILLED: c_int = 1;

pub const TS_PROCESS_CRASHED: c_int = 2;

pub const TS_PROCESS_OOM: c_int = 3;

pub const TS_LAUNCH_FAILED: c_int = 4;

pub const TS_INTEGRITY_FAILURE: c_int = 5;

pub const TS_NUM_VALUES: c_int = 6;

pub const cef_termination_status_t = c_uint;

pub const PK_DIR_CURRENT: c_int = 0;

pub const PK_DIR_EXE: c_int = 1;

pub const PK_DIR_MODULE: c_int = 2;

pub const PK_DIR_TEMP: c_int = 3;

pub const PK_FILE_EXE: c_int = 4;

pub const PK_FILE_MODULE: c_int = 5;

pub const PK_LOCAL_APP_DATA: c_int = 6;

pub const PK_USER_DATA: c_int = 7;

pub const PK_DIR_RESOURCES: c_int = 8;

pub const PK_NUM_VALUES: c_int = 9;

pub const cef_path_key_t = c_uint;

pub const ST_LOCALSTORAGE: c_int = 0;

pub const ST_SESSIONSTORAGE: c_int = 1;

pub const cef_storage_type_t = c_uint;

pub const ERR_NONE: c_int = 0;

pub const ERR_IO_PENDING: c_int = -1;

pub const ERR_FAILED: c_int = -2;

pub const ERR_ABORTED: c_int = -3;

pub const ERR_INVALID_ARGUMENT: c_int = -4;

pub const ERR_INVALID_HANDLE: c_int = -5;

pub const ERR_FILE_NOT_FOUND: c_int = -6;

pub const ERR_TIMED_OUT: c_int = -7;

pub const ERR_FILE_TOO_BIG: c_int = -8;

pub const ERR_UNEXPECTED: c_int = -9;

pub const ERR_ACCESS_DENIED: c_int = -10;

pub const ERR_NOT_IMPLEMENTED: c_int = -11;

pub const ERR_INSUFFICIENT_RESOURCES: c_int = -12;

pub const ERR_OUT_OF_MEMORY: c_int = -13;

pub const ERR_UPLOAD_FILE_CHANGED: c_int = -14;

pub const ERR_SOCKET_NOT_CONNECTED: c_int = -15;

pub const ERR_FILE_EXISTS: c_int = -16;

pub const ERR_FILE_PATH_TOO_LONG: c_int = -17;

pub const ERR_FILE_NO_SPACE: c_int = -18;

pub const ERR_FILE_VIRUS_INFECTED: c_int = -19;

pub const ERR_BLOCKED_BY_CLIENT: c_int = -20;

pub const ERR_NETWORK_CHANGED: c_int = -21;

pub const ERR_BLOCKED_BY_ADMINISTRATOR: c_int = -22;

pub const ERR_SOCKET_IS_CONNECTED: c_int = -23;

pub const ERR_UPLOAD_STREAM_REWIND_NOT_SUPPORTED: c_int = -25;

pub const ERR_CONTEXT_SHUT_DOWN: c_int = -26;

pub const ERR_BLOCKED_BY_RESPONSE: c_int = -27;

pub const ERR_CLEARTEXT_NOT_PERMITTED: c_int = -29;

pub const ERR_BLOCKED_BY_CSP: c_int = -30;

pub const ERR_BLOCKED_BY_ORB: c_int = -32;

pub const ERR_NETWORK_ACCESS_REVOKED: c_int = -33;

pub const ERR_BLOCKED_BY_FINGERPRINTING_PROTECTION: c_int = -34;

pub const ERR_BLOCKED_IN_INCOGNITO_BY_ADMINISTRATOR: c_int = -35;

pub const ERR_LOCAL_NETWORK_PERMISSION_MISSING: c_int = -36;

pub const ERR_STRICT_ECH_REQUIRED: c_int = -37;

pub const ERR_CONNECTION_CLOSED: c_int = -100;

pub const ERR_CONNECTION_RESET: c_int = -101;

pub const ERR_CONNECTION_REFUSED: c_int = -102;

pub const ERR_CONNECTION_ABORTED: c_int = -103;

pub const ERR_CONNECTION_FAILED: c_int = -104;

pub const ERR_NAME_NOT_RESOLVED: c_int = -105;

pub const ERR_INTERNET_DISCONNECTED: c_int = -106;

pub const ERR_SSL_PROTOCOL_ERROR: c_int = -107;

pub const ERR_ADDRESS_INVALID: c_int = -108;

pub const ERR_ADDRESS_UNREACHABLE: c_int = -109;

pub const ERR_SSL_CLIENT_AUTH_CERT_NEEDED: c_int = -110;

pub const ERR_TUNNEL_CONNECTION_FAILED: c_int = -111;

pub const ERR_SSL_VERSION_OR_CIPHER_MISMATCH: c_int = -113;

pub const ERR_SSL_RENEGOTIATION_REQUESTED: c_int = -114;

pub const ERR_PROXY_AUTH_UNSUPPORTED: c_int = -115;

pub const ERR_BAD_SSL_CLIENT_AUTH_CERT: c_int = -117;

pub const ERR_CONNECTION_TIMED_OUT: c_int = -118;

pub const ERR_HOST_RESOLVER_QUEUE_TOO_LARGE: c_int = -119;

pub const ERR_SOCKS_CONNECTION_FAILED: c_int = -120;

pub const ERR_SOCKS_CONNECTION_HOST_UNREACHABLE: c_int = -121;

pub const ERR_ALPN_NEGOTIATION_FAILED: c_int = -122;

pub const ERR_SSL_NO_RENEGOTIATION: c_int = -123;

pub const ERR_WINSOCK_UNEXPECTED_WRITTEN_BYTES: c_int = -124;

pub const ERR_SSL_DECOMPRESSION_FAILURE_ALERT: c_int = -125;

pub const ERR_SSL_BAD_RECORD_MAC_ALERT: c_int = -126;

pub const ERR_PROXY_AUTH_REQUESTED: c_int = -127;

pub const ERR_PROXY_CONNECTION_FAILED: c_int = -130;

pub const ERR_MANDATORY_PROXY_CONFIGURATION_FAILED: c_int = -131;

pub const ERR_PRECONNECT_MAX_SOCKET_LIMIT: c_int = -133;

pub const ERR_SSL_CLIENT_AUTH_PRIVATE_KEY_ACCESS_DENIED: c_int = -134;

pub const ERR_SSL_CLIENT_AUTH_CERT_NO_PRIVATE_KEY: c_int = -135;

pub const ERR_PROXY_CERTIFICATE_INVALID: c_int = -136;

pub const ERR_NAME_RESOLUTION_FAILED: c_int = -137;

pub const ERR_NETWORK_ACCESS_DENIED: c_int = -138;

pub const ERR_TEMPORARILY_THROTTLED: c_int = -139;

pub const ERR_SSL_CLIENT_AUTH_SIGNATURE_FAILED: c_int = -141;

pub const ERR_MSG_TOO_BIG: c_int = -142;

pub const ERR_WS_PROTOCOL_ERROR: c_int = -145;

pub const ERR_ADDRESS_IN_USE: c_int = -147;

pub const ERR_SSL_PINNED_KEY_NOT_IN_CERT_CHAIN: c_int = -150;

pub const ERR_CLIENT_AUTH_CERT_TYPE_UNSUPPORTED: c_int = -151;

pub const ERR_SSL_DECRYPT_ERROR_ALERT: c_int = -153;

pub const ERR_WS_THROTTLE_QUEUE_TOO_LARGE: c_int = -154;

pub const ERR_SSL_SERVER_CERT_CHANGED: c_int = -156;

pub const ERR_SSL_UNRECOGNIZED_NAME_ALERT: c_int = -159;

pub const ERR_SOCKET_SET_RECEIVE_BUFFER_SIZE_ERROR: c_int = -160;

pub const ERR_SOCKET_SET_SEND_BUFFER_SIZE_ERROR: c_int = -161;

pub const ERR_SOCKET_RECEIVE_BUFFER_SIZE_UNCHANGEABLE: c_int = -162;

pub const ERR_SOCKET_SEND_BUFFER_SIZE_UNCHANGEABLE: c_int = -163;

pub const ERR_SSL_CLIENT_AUTH_CERT_BAD_FORMAT: c_int = -164;

pub const ERR_ICANN_NAME_COLLISION: c_int = -166;

pub const ERR_SSL_SERVER_CERT_BAD_FORMAT: c_int = -167;

pub const ERR_CT_STH_PARSING_FAILED: c_int = -168;

pub const ERR_CT_STH_INCOMPLETE: c_int = -169;

pub const ERR_UNABLE_TO_REUSE_CONNECTION_FOR_PROXY_AUTH: c_int = -170;

pub const ERR_CT_CONSISTENCY_PROOF_PARSING_FAILED: c_int = -171;

pub const ERR_SSL_OBSOLETE_CIPHER: c_int = -172;

pub const ERR_WS_UPGRADE: c_int = -173;

pub const ERR_READ_IF_READY_NOT_IMPLEMENTED: c_int = -174;

pub const ERR_NO_BUFFER_SPACE: c_int = -176;

pub const ERR_SSL_CLIENT_AUTH_NO_COMMON_ALGORITHMS: c_int = -177;

pub const ERR_EARLY_DATA_REJECTED: c_int = -178;

pub const ERR_WRONG_VERSION_ON_EARLY_DATA: c_int = -179;

pub const ERR_TLS13_DOWNGRADE_DETECTED: c_int = -180;

pub const ERR_SSL_KEY_USAGE_INCOMPATIBLE: c_int = -181;

pub const ERR_INVALID_ECH_CONFIG_LIST: c_int = -182;

pub const ERR_ECH_NOT_NEGOTIATED: c_int = -183;

pub const ERR_ECH_FALLBACK_CERTIFICATE_INVALID: c_int = -184;

pub const ERR_PROXY_UNABLE_TO_CONNECT_TO_DESTINATION: c_int = -186;

pub const ERR_PROXY_DELEGATE_CANCELED_CONNECT_REQUEST: c_int = -187;

pub const ERR_PROXY_DELEGATE_CANCELED_CONNECT_RESPONSE: c_int = -188;

pub const ERR_CONTROL_MSG_TOO_BIG: c_int = -189;

pub const ERR_MULTICAST_NOT_ALLOWED: c_int = -190;

pub const ERR_CERT_COMMON_NAME_INVALID: c_int = -200;

pub const ERR_CERT_DATE_INVALID: c_int = -201;

pub const ERR_CERT_AUTHORITY_INVALID: c_int = -202;

pub const ERR_CERT_CONTAINS_ERRORS: c_int = -203;

pub const ERR_CERT_NO_REVOCATION_MECHANISM: c_int = -204;

pub const ERR_CERT_UNABLE_TO_CHECK_REVOCATION: c_int = -205;

pub const ERR_CERT_REVOKED: c_int = -206;

pub const ERR_CERT_INVALID: c_int = -207;

pub const ERR_CERT_WEAK_SIGNATURE_ALGORITHM: c_int = -208;

pub const ERR_CERT_NON_UNIQUE_NAME: c_int = -210;

pub const ERR_CERT_WEAK_KEY: c_int = -211;

pub const ERR_CERT_NAME_CONSTRAINT_VIOLATION: c_int = -212;

pub const ERR_CERT_VALIDITY_TOO_LONG: c_int = -213;

pub const ERR_CERTIFICATE_TRANSPARENCY_REQUIRED: c_int = -214;

pub const ERR_CERT_KNOWN_INTERCEPTION_BLOCKED: c_int = -217;

pub const ERR_CERT_SELF_SIGNED_LOCAL_NETWORK: c_int = -219;

pub const ERR_CERT_END: c_int = -220;

pub const ERR_INVALID_URL: c_int = -300;

pub const ERR_DISALLOWED_URL_SCHEME: c_int = -301;

pub const ERR_UNKNOWN_URL_SCHEME: c_int = -302;

pub const ERR_INVALID_REDIRECT: c_int = -303;

pub const ERR_TOO_MANY_REDIRECTS: c_int = -310;

pub const ERR_UNSAFE_REDIRECT: c_int = -311;

pub const ERR_UNSAFE_PORT: c_int = -312;

pub const ERR_INVALID_RESPONSE: c_int = -320;

pub const ERR_INVALID_CHUNKED_ENCODING: c_int = -321;

pub const ERR_METHOD_NOT_SUPPORTED: c_int = -322;

pub const ERR_UNEXPECTED_PROXY_AUTH: c_int = -323;

pub const ERR_EMPTY_RESPONSE: c_int = -324;

pub const ERR_RESPONSE_HEADERS_TOO_BIG: c_int = -325;

pub const ERR_PAC_SCRIPT_FAILED: c_int = -327;

pub const ERR_REQUEST_RANGE_NOT_SATISFIABLE: c_int = -328;

pub const ERR_MALFORMED_IDENTITY: c_int = -329;

pub const ERR_CONTENT_DECODING_FAILED: c_int = -330;

pub const ERR_NETWORK_IO_SUSPENDED: c_int = -331;

pub const ERR_NO_SUPPORTED_PROXIES: c_int = -336;

pub const ERR_HTTP2_PROTOCOL_ERROR: c_int = -337;

pub const ERR_INVALID_AUTH_CREDENTIALS: c_int = -338;

pub const ERR_UNSUPPORTED_AUTH_SCHEME: c_int = -339;

pub const ERR_ENCODING_DETECTION_FAILED: c_int = -340;

pub const ERR_MISSING_AUTH_CREDENTIALS: c_int = -341;

pub const ERR_UNEXPECTED_SECURITY_LIBRARY_STATUS: c_int = -342;

pub const ERR_MISCONFIGURED_AUTH_ENVIRONMENT: c_int = -343;

pub const ERR_UNDOCUMENTED_SECURITY_LIBRARY_STATUS: c_int = -344;

pub const ERR_RESPONSE_BODY_TOO_BIG_TO_DRAIN: c_int = -345;

pub const ERR_RESPONSE_HEADERS_MULTIPLE_CONTENT_LENGTH: c_int = -346;

pub const ERR_INCOMPLETE_HTTP2_HEADERS: c_int = -347;

pub const ERR_PAC_NOT_IN_DHCP: c_int = -348;

pub const ERR_RESPONSE_HEADERS_MULTIPLE_CONTENT_DISPOSITION: c_int = -349;

pub const ERR_RESPONSE_HEADERS_MULTIPLE_LOCATION: c_int = -350;

pub const ERR_HTTP2_SERVER_REFUSED_STREAM: c_int = -351;

pub const ERR_HTTP2_PING_FAILED: c_int = -352;

pub const ERR_CONTENT_LENGTH_MISMATCH: c_int = -354;

pub const ERR_INCOMPLETE_CHUNKED_ENCODING: c_int = -355;

pub const ERR_QUIC_PROTOCOL_ERROR: c_int = -356;

pub const ERR_RESPONSE_HEADERS_TRUNCATED: c_int = -357;

pub const ERR_QUIC_HANDSHAKE_FAILED: c_int = -358;

pub const ERR_HTTP2_INADEQUATE_TRANSPORT_SECURITY: c_int = -360;

pub const ERR_HTTP2_FLOW_CONTROL_ERROR: c_int = -361;

pub const ERR_HTTP2_FRAME_SIZE_ERROR: c_int = -362;

pub const ERR_HTTP2_COMPRESSION_ERROR: c_int = -363;

pub const ERR_PROXY_AUTH_REQUESTED_WITH_NO_CONNECTION: c_int = -364;

pub const ERR_HTTP_1_1_REQUIRED: c_int = -365;

pub const ERR_PROXY_HTTP_1_1_REQUIRED: c_int = -366;

pub const ERR_PAC_SCRIPT_TERMINATED: c_int = -367;

pub const ERR_INVALID_HTTP_RESPONSE: c_int = -370;

pub const ERR_CONTENT_DECODING_INIT_FAILED: c_int = -371;

pub const ERR_HTTP2_RST_STREAM_NO_ERROR_RECEIVED: c_int = -372;

pub const ERR_TOO_MANY_RETRIES: c_int = -375;

pub const ERR_HTTP2_STREAM_CLOSED: c_int = -376;

pub const ERR_HTTP_RESPONSE_CODE_FAILURE: c_int = -379;

pub const ERR_QUIC_CERT_ROOT_NOT_KNOWN: c_int = -380;

pub const ERR_QUIC_GOAWAY_REQUEST_CAN_BE_RETRIED: c_int = -381;

pub const ERR_TOO_MANY_ACCEPT_CH_RESTARTS: c_int = -382;

pub const ERR_INCONSISTENT_IP_ADDRESS_SPACE: c_int = -383;

pub const ERR_CACHED_IP_ADDRESS_SPACE_BLOCKED_BY_LOCAL_NETWORK_ACCESS_POLICY: c_int = -384;

pub const ERR_BLOCKED_BY_LOCAL_NETWORK_ACCESS_CHECKS: c_int = -385;

pub const ERR_ZSTD_WINDOW_SIZE_TOO_BIG: c_int = -386;

pub const ERR_DICTIONARY_LOAD_FAILED: c_int = -387;

pub const ERR_UNEXPECTED_CONTENT_DICTIONARY_HEADER: c_int = -388;

pub const ERR_CACHE_MISS: c_int = -400;

pub const ERR_CACHE_READ_FAILURE: c_int = -401;

pub const ERR_CACHE_WRITE_FAILURE: c_int = -402;

pub const ERR_CACHE_OPERATION_NOT_SUPPORTED: c_int = -403;

pub const ERR_CACHE_OPEN_FAILURE: c_int = -404;

pub const ERR_CACHE_CREATE_FAILURE: c_int = -405;

pub const ERR_CACHE_RACE: c_int = -406;

pub const ERR_CACHE_CHECKSUM_READ_FAILURE: c_int = -407;

pub const ERR_CACHE_CHECKSUM_MISMATCH: c_int = -408;

pub const ERR_CACHE_LOCK_TIMEOUT: c_int = -409;

pub const ERR_CACHE_AUTH_FAILURE_AFTER_READ: c_int = -410;

pub const ERR_CACHE_ENTRY_NOT_SUITABLE: c_int = -411;

pub const ERR_CACHE_DOOM_FAILURE: c_int = -412;

pub const ERR_CACHE_OPEN_OR_CREATE_FAILURE: c_int = -413;

pub const ERR_CACHE_COMPRESSION_FAILURE: c_int = -414;

pub const ERR_INSECURE_RESPONSE: c_int = -501;

pub const ERR_NO_PRIVATE_KEY_FOR_CERT: c_int = -502;

pub const ERR_ADD_USER_CERT_FAILED: c_int = -503;

pub const ERR_INVALID_SIGNED_EXCHANGE: c_int = -504;

pub const ERR_INVALID_WEB_BUNDLE: c_int = -505;

pub const ERR_TRUST_TOKEN_OPERATION_FAILED: c_int = -506;

pub const ERR_TRUST_TOKEN_OPERATION_SUCCESS_WITHOUT_SENDING_REQUEST: c_int = -507;

pub const ERR_HTTPENGINE_PROVIDER_IN_USE: c_int = -508;

pub const ERR_PKCS12_IMPORT_BAD_PASSWORD: c_int = -701;

pub const ERR_PKCS12_IMPORT_FAILED: c_int = -702;

pub const ERR_IMPORT_CA_CERT_NOT_CA: c_int = -703;

pub const ERR_IMPORT_CERT_ALREADY_EXISTS: c_int = -704;

pub const ERR_IMPORT_CA_CERT_FAILED: c_int = -705;

pub const ERR_IMPORT_SERVER_CERT_FAILED: c_int = -706;

pub const ERR_PKCS12_IMPORT_INVALID_MAC: c_int = -707;

pub const ERR_PKCS12_IMPORT_INVALID_FILE: c_int = -708;

pub const ERR_PKCS12_IMPORT_UNSUPPORTED: c_int = -709;

pub const ERR_KEY_GENERATION_FAILED: c_int = -710;

pub const ERR_PRIVATE_KEY_EXPORT_FAILED: c_int = -712;

pub const ERR_SELF_SIGNED_CERT_GENERATION_FAILED: c_int = -713;

pub const ERR_CERT_DATABASE_CHANGED: c_int = -714;

pub const ERR_CERT_VERIFIER_CHANGED: c_int = -716;

pub const ERR_DNS_MALFORMED_RESPONSE: c_int = -800;

pub const ERR_DNS_SERVER_REQUIRES_TCP: c_int = -801;

pub const ERR_DNS_TIMED_OUT: c_int = -803;

pub const ERR_DNS_CACHE_MISS: c_int = -804;

pub const ERR_DNS_SEARCH_EMPTY: c_int = -805;

pub const ERR_DNS_SORT_ERROR: c_int = -806;

pub const ERR_DNS_SECURE_RESOLVER_HOSTNAME_RESOLUTION_FAILED: c_int = -808;

pub const ERR_DNS_NAME_HTTPS_ONLY: c_int = -809;

pub const ERR_DNS_REQUEST_CANCELLED: c_int = -810;

pub const ERR_DNS_NO_MATCHING_SUPPORTED_ALPN: c_int = -811;

pub const ERR_DNS_SECURE_PROBE_RECORD_INVALID: c_int = -814;

pub const ERR_DNS_CACHE_INVALIDATION_IN_PROGRESS: c_int = -815;

pub const ERR_DNS_FORMAT_ERROR: c_int = -816;

pub const ERR_DNS_SERVER_FAILURE: c_int = -817;

pub const ERR_DNS_NOT_IMPLEMENTED: c_int = -818;

pub const ERR_DNS_REFUSED: c_int = -819;

pub const ERR_DNS_OTHER_FAILURE: c_int = -820;

pub const ERR_DNS_DIRECT_ONLY: c_int = -821;

pub const ERR_BLOB_INVALID_CONSTRUCTION_ARGUMENTS: c_int = -900;

pub const ERR_BLOB_OUT_OF_MEMORY: c_int = -901;

pub const ERR_BLOB_FILE_WRITE_FAILED: c_int = -902;

pub const ERR_BLOB_SOURCE_DIED_IN_TRANSIT: c_int = -903;

pub const ERR_BLOB_DEREFERENCED_WHILE_BUILDING: c_int = -904;

pub const ERR_BLOB_REFERENCED_BLOB_BROKEN: c_int = -905;

pub const ERR_BLOB_REFERENCED_FILE_UNAVAILABLE: c_int = -906;

pub const cef_errorcode_t = c_int;

pub const CERT_STATUS_NONE: c_int = 0;

pub const CERT_STATUS_COMMON_NAME_INVALID: c_int = 1;

pub const CERT_STATUS_DATE_INVALID: c_int = 2;

pub const CERT_STATUS_AUTHORITY_INVALID: c_int = 4;

pub const CERT_STATUS_NO_REVOCATION_MECHANISM: c_int = 16;

pub const CERT_STATUS_UNABLE_TO_CHECK_REVOCATION: c_int = 32;

pub const CERT_STATUS_REVOKED: c_int = 64;

pub const CERT_STATUS_INVALID: c_int = 128;

pub const CERT_STATUS_WEAK_SIGNATURE_ALGORITHM: c_int = 256;

pub const CERT_STATUS_NON_UNIQUE_NAME: c_int = 1024;

pub const CERT_STATUS_WEAK_KEY: c_int = 2048;

pub const CERT_STATUS_PINNED_KEY_MISSING: c_int = 8192;

pub const CERT_STATUS_NAME_CONSTRAINT_VIOLATION: c_int = 16384;

pub const CERT_STATUS_VALIDITY_TOO_LONG: c_int = 32768;

pub const CERT_STATUS_IS_EV: c_int = 65536;

pub const CERT_STATUS_REV_CHECKING_ENABLED: c_int = 131072;

pub const CERT_STATUS_SHA1_SIGNATURE_PRESENT: c_int = 524288;

pub const CERT_STATUS_CT_COMPLIANCE_FAILED: c_int = 1048576;

pub const cef_cert_status_t = c_uint;

pub const CEF_RESULT_CODE_NORMAL_EXIT: c_int = 0;

pub const CEF_RESULT_CODE_KILLED: c_int = 1;

pub const CEF_RESULT_CODE_HUNG: c_int = 2;

pub const CEF_RESULT_CODE_KILLED_BAD_MESSAGE: c_int = 3;

pub const CEF_RESULT_CODE_GPU_DEAD_ON_ARRIVAL: c_int = 4;

pub const CEF_RESULT_CODE_CHROME_FIRST: c_int = 5;

pub const CEF_RESULT_CODE_BAD_PROCESS_TYPE: c_int = 6;

pub const CEF_RESULT_CODE_MISSING_DATA: c_int = 7;

pub const CEF_RESULT_CODE_UNSUPPORTED_PARAM: c_int = 13;

pub const CEF_RESULT_CODE_PROFILE_IN_USE: c_int = 21;

pub const CEF_RESULT_CODE_PACK_EXTENSION_ERROR: c_int = 22;

pub const CEF_RESULT_CODE_NORMAL_EXIT_PROCESS_NOTIFIED: c_int = 24;

pub const CEF_RESULT_CODE_INVALID_SANDBOX_STATE: c_int = 31;

pub const CEF_RESULT_CODE_CLOUD_POLICY_ENROLLMENT_FAILED: c_int = 32;

pub const CEF_RESULT_CODE_GPU_EXIT_ON_CONTEXT_LOST: c_int = 34;

pub const CEF_RESULT_CODE_NORMAL_EXIT_PACK_EXTENSION_SUCCESS: c_int = 36;

pub const CEF_RESULT_CODE_SYSTEM_RESOURCE_EXHAUSTED: c_int = 37;

pub const CEF_RESULT_CODE_NORMAL_EXIT_AUTO_DE_ELEVATED: c_int = 38;

pub const CEF_RESULT_CODE_TERMINATED_BY_OTHER_PROCESS_ON_COMMIT_FAILURE: c_int = 39;

pub const CEF_RESULT_CODE_INVALID_ISOLATED_BROWSER_PROCESS: c_int = 40;

pub const CEF_RESULT_CODE_NORMAL_EXIT_RELAUNCH_REQUESTED: c_int = 41;

pub const CEF_RESULT_CODE_NORMAL_EXIT_RELAUNCH_BACKGROUND: c_int = 42;

pub const CEF_RESULT_CODE_CHROME_LAST: c_int = 43;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_FIRST: c_int = 7006;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_INTEGRITY: c_int = 7006;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_DROPTOKEN: c_int = 7007;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_FLUSHANDLES: c_int = 7008;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_CACHEDISABLE: c_int = 7009;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_CLOSEHANDLES: c_int = 7010;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_MITIGATION: c_int = 7011;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_MEMORY_EXCEEDED: c_int = 7012;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_WARMUP: c_int = 7013;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_BROKER_SHUTDOWN_HUNG: c_int = 7014;

pub const CEF_RESULT_CODE_SANDBOX_FATAL_LAST: c_int = 7015;

pub const CEF_RESULT_CODE_NUM_VALUES: c_int = 7016;

pub const cef_resultcode_t = c_uint;

pub const CEF_WOD_UNKNOWN: c_int = 0;

pub const CEF_WOD_CURRENT_TAB: c_int = 1;

pub const CEF_WOD_SINGLETON_TAB: c_int = 2;

pub const CEF_WOD_NEW_FOREGROUND_TAB: c_int = 3;

pub const CEF_WOD_NEW_BACKGROUND_TAB: c_int = 4;

pub const CEF_WOD_NEW_POPUP: c_int = 5;

pub const CEF_WOD_NEW_WINDOW: c_int = 6;

pub const CEF_WOD_SAVE_TO_DISK: c_int = 7;

pub const CEF_WOD_OFF_THE_RECORD: c_int = 8;

pub const CEF_WOD_IGNORE_ACTION: c_int = 9;

pub const CEF_WOD_SWITCH_TO_TAB: c_int = 10;

pub const CEF_WOD_NEW_PICTURE_IN_PICTURE: c_int = 11;

pub const CEF_WOD_NEW_SPLIT_VIEW: c_int = 12;

pub const CEF_WOD_NUM_VALUES: c_int = 13;

pub const cef_window_open_disposition_t = c_uint;

pub const DRAG_OPERATION_NONE: c_uint = 0;

pub const DRAG_OPERATION_COPY: c_uint = 1;

pub const DRAG_OPERATION_LINK: c_uint = 2;

pub const DRAG_OPERATION_GENERIC: c_uint = 4;

pub const DRAG_OPERATION_PRIVATE: c_uint = 8;

pub const DRAG_OPERATION_MOVE: c_uint = 16;

pub const DRAG_OPERATION_DELETE: c_uint = 32;

pub const DRAG_OPERATION_EVERY: c_uint = 4294967295;

pub const cef_drag_operations_mask_t = c_uint;

pub const CEF_TEXT_INPUT_MODE_DEFAULT: c_int = 0;

pub const CEF_TEXT_INPUT_MODE_NONE: c_int = 1;

pub const CEF_TEXT_INPUT_MODE_TEXT: c_int = 2;

pub const CEF_TEXT_INPUT_MODE_TEL: c_int = 3;

pub const CEF_TEXT_INPUT_MODE_URL: c_int = 4;

pub const CEF_TEXT_INPUT_MODE_EMAIL: c_int = 5;

pub const CEF_TEXT_INPUT_MODE_NUMERIC: c_int = 6;

pub const CEF_TEXT_INPUT_MODE_DECIMAL: c_int = 7;

pub const CEF_TEXT_INPUT_MODE_SEARCH: c_int = 8;

pub const CEF_TEXT_INPUT_MODE_NUM_VALUES: c_int = 9;

pub const cef_text_input_mode_t = c_uint;

pub const V8_PROPERTY_ATTRIBUTE_NONE: c_int = 0;

pub const V8_PROPERTY_ATTRIBUTE_READONLY: c_int = 1;

pub const V8_PROPERTY_ATTRIBUTE_DONTENUM: c_int = 2;

pub const V8_PROPERTY_ATTRIBUTE_DONTDELETE: c_int = 4;

pub const cef_v8_propertyattribute_t = c_uint;

pub const PDE_TYPE_EMPTY: c_int = 0;

pub const PDE_TYPE_BYTES: c_int = 1;

pub const PDE_TYPE_FILE: c_int = 2;

pub const PDE_TYPE_NUM_VALUES: c_int = 3;

pub const cef_postdataelement_type_t = c_uint;

pub const RT_MAIN_FRAME: c_int = 0;

pub const RT_SUB_FRAME: c_int = 1;

pub const RT_STYLESHEET: c_int = 2;

pub const RT_SCRIPT: c_int = 3;

pub const RT_IMAGE: c_int = 4;

pub const RT_FONT_RESOURCE: c_int = 5;

pub const RT_SUB_RESOURCE: c_int = 6;

pub const RT_OBJECT: c_int = 7;

pub const RT_MEDIA: c_int = 8;

pub const RT_WORKER: c_int = 9;

pub const RT_SHARED_WORKER: c_int = 10;

pub const RT_PREFETCH: c_int = 11;

pub const RT_FAVICON: c_int = 12;

pub const RT_XHR: c_int = 13;

pub const RT_PING: c_int = 14;

pub const RT_SERVICE_WORKER: c_int = 15;

pub const RT_CSP_REPORT: c_int = 16;

pub const RT_PLUGIN_RESOURCE: c_int = 17;

pub const RT_NAVIGATION_PRELOAD_MAIN_FRAME: c_int = 19;

pub const RT_NAVIGATION_PRELOAD_SUB_FRAME: c_int = 20;

pub const RT_NUM_VALUES: c_int = 21;

pub const cef_resource_type_t = c_uint;

pub const TT_LINK: c_uint = 0;

pub const TT_EXPLICIT: c_uint = 1;

pub const TT_AUTO_BOOKMARK: c_uint = 2;

pub const TT_AUTO_SUBFRAME: c_uint = 3;

pub const TT_MANUAL_SUBFRAME: c_uint = 4;

pub const TT_GENERATED: c_uint = 5;

pub const TT_AUTO_TOPLEVEL: c_uint = 6;

pub const TT_FORM_SUBMIT: c_uint = 7;

pub const TT_RELOAD: c_uint = 8;

pub const TT_KEYWORD: c_uint = 9;

pub const TT_KEYWORD_GENERATED: c_uint = 10;

pub const TT_NUM_VALUES: c_uint = 11;

pub const TT_SOURCE_MASK: c_uint = 255;

pub const TT_BLOCKED_FLAG: c_uint = 8388608;

pub const TT_FORWARD_BACK_FLAG: c_uint = 16777216;

pub const TT_DIRECT_LOAD_FLAG: c_uint = 33554432;

pub const TT_HOME_PAGE_FLAG: c_uint = 67108864;

pub const TT_FROM_API_FLAG: c_uint = 134217728;

pub const TT_CHAIN_START_FLAG: c_uint = 268435456;

pub const TT_CHAIN_END_FLAG: c_uint = 536870912;

pub const TT_CLIENT_REDIRECT_FLAG: c_uint = 1073741824;

pub const TT_SERVER_REDIRECT_FLAG: c_uint = 2147483648;

pub const TT_IS_REDIRECT_MASK: c_uint = 3221225472;

pub const TT_QUALIFIER_MASK: c_uint = 4294967040;

pub const cef_transition_type_t = c_uint;

pub const UR_FLAG_NONE: c_int = 0;

pub const UR_FLAG_SKIP_CACHE: c_int = 1;

pub const UR_FLAG_ONLY_FROM_CACHE: c_int = 2;

pub const UR_FLAG_DISABLE_CACHE: c_int = 4;

pub const UR_FLAG_ALLOW_STORED_CREDENTIALS: c_int = 8;

pub const UR_FLAG_REPORT_UPLOAD_PROGRESS: c_int = 16;

pub const UR_FLAG_NO_DOWNLOAD_DATA: c_int = 32;

pub const UR_FLAG_NO_RETRY_ON_5XX: c_int = 64;

pub const UR_FLAG_STOP_ON_REDIRECT: c_int = 128;

pub const cef_urlrequest_flags_t = c_uint;

pub const UR_UNKNOWN: c_int = 0;

pub const UR_SUCCESS: c_int = 1;

pub const UR_IO_PENDING: c_int = 2;

pub const UR_CANCELED: c_int = 3;

pub const UR_FAILED: c_int = 4;

pub const UR_NUM_VALUES: c_int = 5;

pub const cef_urlrequest_status_t = c_uint;

pub const struct__cef_draggable_region_t = extern struct {
    bounds: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    draggable: c_int = 0,
};

pub const cef_draggable_region_t = struct__cef_draggable_region_t;

pub const PID_BROWSER: c_int = 0;

pub const PID_RENDERER: c_int = 1;

pub const cef_process_id_t = c_uint;

pub const TID_UI: c_int = 0;

pub const TID_FILE_BACKGROUND: c_int = 1;

pub const TID_FILE_USER_VISIBLE: c_int = 2;

pub const TID_FILE_USER_BLOCKING: c_int = 3;

pub const TID_PROCESS_LAUNCHER: c_int = 4;

pub const TID_IO: c_int = 5;

pub const TID_RENDERER: c_int = 6;

pub const TID_NUM_VALUES: c_int = 7;

pub const cef_thread_id_t = c_uint;

pub const TP_BACKGROUND: c_int = 0;

pub const TP_NORMAL: c_int = 1;

pub const TP_DISPLAY: c_int = 2;

pub const TP_REALTIME_AUDIO: c_int = 3;

pub const TP_NUM_VALUES: c_int = 4;

pub const cef_thread_priority_t = c_uint;

pub const ML_TYPE_DEFAULT: c_int = 0;

pub const ML_TYPE_UI: c_int = 1;

pub const ML_TYPE_IO: c_int = 2;

pub const ML_NUM_VALUES: c_int = 3;

pub const cef_message_loop_type_t = c_uint;

pub const COM_INIT_MODE_NONE: c_int = 0;

pub const COM_INIT_MODE_STA: c_int = 1;

pub const COM_INIT_MODE_MTA: c_int = 2;

pub const cef_com_init_mode_t = c_uint;

pub const VTYPE_INVALID: c_int = 0;

pub const VTYPE_NULL: c_int = 1;

pub const VTYPE_BOOL: c_int = 2;

pub const VTYPE_INT: c_int = 3;

pub const VTYPE_DOUBLE: c_int = 4;

pub const VTYPE_STRING: c_int = 5;

pub const VTYPE_BINARY: c_int = 6;

pub const VTYPE_DICTIONARY: c_int = 7;

pub const VTYPE_LIST: c_int = 8;

pub const VTYPE_NUM_VALUES: c_int = 9;

pub const cef_value_type_t = c_uint;

pub const JSDIALOGTYPE_ALERT: c_int = 0;

pub const JSDIALOGTYPE_CONFIRM: c_int = 1;

pub const JSDIALOGTYPE_PROMPT: c_int = 2;

pub const JSDIALOGTYPE_NUM_VALUES: c_int = 3;

pub const cef_jsdialog_type_t = c_uint;

pub const struct__cef_screen_info_t = extern struct {
    size: usize = 0,
    device_scale_factor: f32 = 0,
    depth: c_int = 0,
    depth_per_component: c_int = 0,
    is_monochrome: c_int = 0,
    rect: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
    available_rect: cef_rect_t = @import("std").mem.zeroes(cef_rect_t),
};

pub const cef_screen_info_t = struct__cef_screen_info_t;

pub const struct__cef_linux_window_properties_t = extern struct {
    size: usize = 0,
    wayland_app_id: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    wm_class_class: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    wm_class_name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    wm_role_name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
};

pub const cef_linux_window_properties_t = struct__cef_linux_window_properties_t;

pub const MENU_ID_BACK: c_int = 100;

pub const MENU_ID_FORWARD: c_int = 101;

pub const MENU_ID_RELOAD: c_int = 102;

pub const MENU_ID_RELOAD_NOCACHE: c_int = 103;

pub const MENU_ID_STOPLOAD: c_int = 104;

pub const MENU_ID_UNDO: c_int = 110;

pub const MENU_ID_REDO: c_int = 111;

pub const MENU_ID_CUT: c_int = 112;

pub const MENU_ID_COPY: c_int = 113;

pub const MENU_ID_PASTE: c_int = 114;

pub const MENU_ID_PASTE_MATCH_STYLE: c_int = 115;

pub const MENU_ID_DELETE: c_int = 116;

pub const MENU_ID_SELECT_ALL: c_int = 117;

pub const MENU_ID_FIND: c_int = 130;

pub const MENU_ID_PRINT: c_int = 131;

pub const MENU_ID_VIEW_SOURCE: c_int = 132;

pub const MENU_ID_SPELLCHECK_SUGGESTION_0: c_int = 200;

pub const MENU_ID_SPELLCHECK_SUGGESTION_1: c_int = 201;

pub const MENU_ID_SPELLCHECK_SUGGESTION_2: c_int = 202;

pub const MENU_ID_SPELLCHECK_SUGGESTION_3: c_int = 203;

pub const MENU_ID_SPELLCHECK_SUGGESTION_4: c_int = 204;

pub const MENU_ID_SPELLCHECK_SUGGESTION_LAST: c_int = 204;

pub const MENU_ID_NO_SPELLING_SUGGESTIONS: c_int = 205;

pub const MENU_ID_ADD_TO_DICTIONARY: c_int = 206;

pub const MENU_ID_CUSTOM_FIRST: c_int = 220;

pub const MENU_ID_CUSTOM_LAST: c_int = 250;

pub const MENU_ID_USER_FIRST: c_int = 26500;

pub const MENU_ID_USER_LAST: c_int = 28500;

pub const cef_menu_id_t = c_uint;

pub const MBT_LEFT: c_int = 0;

pub const MBT_MIDDLE: c_int = 1;

pub const MBT_RIGHT: c_int = 2;

pub const cef_mouse_button_type_t = c_uint;

pub const struct__cef_mouse_event_t = extern struct {
    x: c_int = 0,
    y: c_int = 0,
    modifiers: u32 = 0,
};

pub const cef_mouse_event_t = struct__cef_mouse_event_t;

pub const CEF_TET_RELEASED: c_int = 0;

pub const CEF_TET_PRESSED: c_int = 1;

pub const CEF_TET_MOVED: c_int = 2;

pub const CEF_TET_CANCELLED: c_int = 3;

pub const cef_touch_event_type_t = c_uint;

pub const CEF_POINTER_TYPE_TOUCH: c_int = 0;

pub const CEF_POINTER_TYPE_MOUSE: c_int = 1;

pub const CEF_POINTER_TYPE_PEN: c_int = 2;

pub const CEF_POINTER_TYPE_ERASER: c_int = 3;

pub const CEF_POINTER_TYPE_UNKNOWN: c_int = 4;

pub const cef_pointer_type_t = c_uint;

pub const struct__cef_touch_event_t = extern struct {
    id: c_int = 0,
    x: f32 = 0,
    y: f32 = 0,
    radius_x: f32 = 0,
    radius_y: f32 = 0,
    rotation_angle: f32 = 0,
    pressure: f32 = 0,
    type: cef_touch_event_type_t = @import("std").mem.zeroes(cef_touch_event_type_t),
    modifiers: u32 = 0,
    pointer_type: cef_pointer_type_t = @import("std").mem.zeroes(cef_pointer_type_t),
};

pub const cef_touch_event_t = struct__cef_touch_event_t;

pub const PET_VIEW: c_int = 0;

pub const PET_POPUP: c_int = 1;

pub const cef_paint_element_type_t = c_uint;

pub const EVENTFLAG_NONE: c_int = 0;

pub const EVENTFLAG_CAPS_LOCK_ON: c_int = 1;

pub const EVENTFLAG_SHIFT_DOWN: c_int = 2;

pub const EVENTFLAG_CONTROL_DOWN: c_int = 4;

pub const EVENTFLAG_ALT_DOWN: c_int = 8;

pub const EVENTFLAG_LEFT_MOUSE_BUTTON: c_int = 16;

pub const EVENTFLAG_MIDDLE_MOUSE_BUTTON: c_int = 32;

pub const EVENTFLAG_RIGHT_MOUSE_BUTTON: c_int = 64;

pub const EVENTFLAG_COMMAND_DOWN: c_int = 128;

pub const EVENTFLAG_NUM_LOCK_ON: c_int = 256;

pub const EVENTFLAG_IS_KEY_PAD: c_int = 512;

pub const EVENTFLAG_IS_LEFT: c_int = 1024;

pub const EVENTFLAG_IS_RIGHT: c_int = 2048;

pub const EVENTFLAG_ALTGR_DOWN: c_int = 4096;

pub const EVENTFLAG_IS_REPEAT: c_int = 8192;

pub const EVENTFLAG_PRECISION_SCROLLING_DELTA: c_int = 16384;

pub const EVENTFLAG_SCROLL_BY_PAGE: c_int = 32768;

pub const cef_event_flags_t = c_uint;

pub const MENUITEMTYPE_NONE: c_int = 0;

pub const MENUITEMTYPE_COMMAND: c_int = 1;

pub const MENUITEMTYPE_CHECK: c_int = 2;

pub const MENUITEMTYPE_RADIO: c_int = 3;

pub const MENUITEMTYPE_SEPARATOR: c_int = 4;

pub const MENUITEMTYPE_SUBMENU: c_int = 5;

pub const cef_menu_item_type_t = c_uint;

pub const CM_TYPEFLAG_NONE: c_int = 0;

pub const CM_TYPEFLAG_PAGE: c_int = 1;

pub const CM_TYPEFLAG_FRAME: c_int = 2;

pub const CM_TYPEFLAG_LINK: c_int = 4;

pub const CM_TYPEFLAG_MEDIA: c_int = 8;

pub const CM_TYPEFLAG_SELECTION: c_int = 16;

pub const CM_TYPEFLAG_EDITABLE: c_int = 32;

pub const cef_context_menu_type_flags_t = c_uint;

pub const CM_MEDIATYPE_NONE: c_int = 0;

pub const CM_MEDIATYPE_IMAGE: c_int = 1;

pub const CM_MEDIATYPE_VIDEO: c_int = 2;

pub const CM_MEDIATYPE_AUDIO: c_int = 3;

pub const CM_MEDIATYPE_CANVAS: c_int = 4;

pub const CM_MEDIATYPE_FILE: c_int = 5;

pub const CM_MEDIATYPE_PLUGIN: c_int = 6;

pub const CM_MEDIATYPE_NUM_VALUES: c_int = 7;

pub const cef_context_menu_media_type_t = c_uint;

pub const CM_MEDIAFLAG_NONE: c_int = 0;

pub const CM_MEDIAFLAG_IN_ERROR: c_int = 1;

pub const CM_MEDIAFLAG_PAUSED: c_int = 2;

pub const CM_MEDIAFLAG_MUTED: c_int = 4;

pub const CM_MEDIAFLAG_LOOP: c_int = 8;

pub const CM_MEDIAFLAG_CAN_SAVE: c_int = 16;

pub const CM_MEDIAFLAG_HAS_AUDIO: c_int = 32;

pub const CM_MEDIAFLAG_CAN_TOGGLE_CONTROLS: c_int = 64;

pub const CM_MEDIAFLAG_CONTROLS: c_int = 128;

pub const CM_MEDIAFLAG_CAN_PRINT: c_int = 256;

pub const CM_MEDIAFLAG_CAN_ROTATE: c_int = 512;

pub const CM_MEDIAFLAG_CAN_PICTURE_IN_PICTURE: c_int = 1024;

pub const CM_MEDIAFLAG_PICTURE_IN_PICTURE: c_int = 2048;

pub const CM_MEDIAFLAG_CAN_LOOP: c_int = 4096;

pub const cef_context_menu_media_state_flags_t = c_uint;

pub const CM_EDITFLAG_NONE: c_int = 0;

pub const CM_EDITFLAG_CAN_UNDO: c_int = 1;

pub const CM_EDITFLAG_CAN_REDO: c_int = 2;

pub const CM_EDITFLAG_CAN_CUT: c_int = 4;

pub const CM_EDITFLAG_CAN_COPY: c_int = 8;

pub const CM_EDITFLAG_CAN_PASTE: c_int = 16;

pub const CM_EDITFLAG_CAN_DELETE: c_int = 32;

pub const CM_EDITFLAG_CAN_SELECT_ALL: c_int = 64;

pub const CM_EDITFLAG_CAN_TRANSLATE: c_int = 128;

pub const CM_EDITFLAG_CAN_EDIT_RICHLY: c_int = 256;

pub const cef_context_menu_edit_state_flags_t = c_uint;

pub const QM_EDITFLAG_NONE: c_int = 0;

pub const QM_EDITFLAG_CAN_ELLIPSIS: c_int = 1;

pub const QM_EDITFLAG_CAN_CUT: c_int = 2;

pub const QM_EDITFLAG_CAN_COPY: c_int = 4;

pub const QM_EDITFLAG_CAN_PASTE: c_int = 8;

pub const cef_quick_menu_edit_state_flags_t = c_uint;

pub const KEYEVENT_RAWKEYDOWN: c_int = 0;

pub const KEYEVENT_KEYDOWN: c_int = 1;

pub const KEYEVENT_KEYUP: c_int = 2;

pub const KEYEVENT_CHAR: c_int = 3;

pub const cef_key_event_type_t = c_uint;

pub const struct__cef_key_event_t = extern struct {
    size: usize = 0,
    type: cef_key_event_type_t = @import("std").mem.zeroes(cef_key_event_type_t),
    modifiers: u32 = 0,
    windows_key_code: c_int = 0,
    native_key_code: c_int = 0,
    is_system_key: c_int = 0,
    character: char16_t = 0,
    unmodified_character: char16_t = 0,
    focus_on_editable_field: c_int = 0,
};

pub const cef_key_event_t = struct__cef_key_event_t;

pub const FOCUS_SOURCE_NAVIGATION: c_int = 0;

pub const FOCUS_SOURCE_SYSTEM: c_int = 1;

pub const FOCUS_SOURCE_NUM_VALUES: c_int = 2;

pub const cef_focus_source_t = c_uint;

pub const NAVIGATION_LINK_CLICKED: c_int = 0;

pub const NAVIGATION_FORM_SUBMITTED: c_int = 1;

pub const NAVIGATION_BACK_FORWARD: c_int = 2;

pub const NAVIGATION_RELOAD: c_int = 3;

pub const NAVIGATION_FORM_RESUBMITTED: c_int = 4;

pub const NAVIGATION_OTHER: c_int = 5;

pub const NAVIGATION_NUM_VALUES: c_int = 6;

pub const cef_navigation_type_t = c_uint;

pub const XML_ENCODING_NONE: c_int = 0;

pub const XML_ENCODING_UTF8: c_int = 1;

pub const XML_ENCODING_UTF16LE: c_int = 2;

pub const XML_ENCODING_UTF16BE: c_int = 3;

pub const XML_ENCODING_ASCII: c_int = 4;

pub const XML_ENCODING_NUM_VALUES: c_int = 5;

pub const cef_xml_encoding_type_t = c_uint;

pub const XML_NODE_UNSUPPORTED: c_int = 0;

pub const XML_NODE_PROCESSING_INSTRUCTION: c_int = 1;

pub const XML_NODE_DOCUMENT_TYPE: c_int = 2;

pub const XML_NODE_ELEMENT_START: c_int = 3;

pub const XML_NODE_ELEMENT_END: c_int = 4;

pub const XML_NODE_ATTRIBUTE: c_int = 5;

pub const XML_NODE_TEXT: c_int = 6;

pub const XML_NODE_CDATA: c_int = 7;

pub const XML_NODE_ENTITY_REFERENCE: c_int = 8;

pub const XML_NODE_WHITESPACE: c_int = 9;

pub const XML_NODE_COMMENT: c_int = 10;

pub const XML_NODE_NUM_VALUES: c_int = 11;

pub const cef_xml_node_type_t = c_uint;

pub const struct__cef_popup_features_t = extern struct {
    size: usize = 0,
    x: c_int = 0,
    xSet: c_int = 0,
    y: c_int = 0,
    ySet: c_int = 0,
    width: c_int = 0,
    widthSet: c_int = 0,
    height: c_int = 0,
    heightSet: c_int = 0,
    isPopup: c_int = 0,
};

pub const cef_popup_features_t = struct__cef_popup_features_t;

pub const DOM_DOCUMENT_TYPE_UNKNOWN: c_int = 0;

pub const DOM_DOCUMENT_TYPE_HTML: c_int = 1;

pub const DOM_DOCUMENT_TYPE_XHTML: c_int = 2;

pub const DOM_DOCUMENT_TYPE_PLUGIN: c_int = 3;

pub const DOM_DOCUMENT_TYPE_NUM_VALUES: c_int = 4;

pub const cef_dom_document_type_t = c_uint;

pub const DOM_EVENT_CATEGORY_UNKNOWN: c_int = 0;

pub const DOM_EVENT_CATEGORY_UI: c_int = 1;

pub const DOM_EVENT_CATEGORY_MOUSE: c_int = 2;

pub const DOM_EVENT_CATEGORY_MUTATION: c_int = 4;

pub const DOM_EVENT_CATEGORY_KEYBOARD: c_int = 8;

pub const DOM_EVENT_CATEGORY_TEXT: c_int = 16;

pub const DOM_EVENT_CATEGORY_COMPOSITION: c_int = 32;

pub const DOM_EVENT_CATEGORY_DRAG: c_int = 64;

pub const DOM_EVENT_CATEGORY_CLIPBOARD: c_int = 128;

pub const DOM_EVENT_CATEGORY_MESSAGE: c_int = 256;

pub const DOM_EVENT_CATEGORY_WHEEL: c_int = 512;

pub const DOM_EVENT_CATEGORY_BEFORE_TEXT_INSERTED: c_int = 1024;

pub const DOM_EVENT_CATEGORY_OVERFLOW: c_int = 2048;

pub const DOM_EVENT_CATEGORY_PAGE_TRANSITION: c_int = 4096;

pub const DOM_EVENT_CATEGORY_POPSTATE: c_int = 8192;

pub const DOM_EVENT_CATEGORY_PROGRESS: c_int = 16384;

pub const DOM_EVENT_CATEGORY_XMLHTTPREQUEST_PROGRESS: c_int = 32768;

pub const cef_dom_event_category_t = c_uint;

pub const DOM_EVENT_PHASE_UNKNOWN: c_int = 0;

pub const DOM_EVENT_PHASE_CAPTURING: c_int = 1;

pub const DOM_EVENT_PHASE_AT_TARGET: c_int = 2;

pub const DOM_EVENT_PHASE_BUBBLING: c_int = 3;

pub const DOM_EVENT_PHASE_NUM_VALUES: c_int = 4;

pub const cef_dom_event_phase_t = c_uint;

pub const DOM_NODE_TYPE_UNSUPPORTED: c_int = 0;

pub const DOM_NODE_TYPE_ELEMENT: c_int = 1;

pub const DOM_NODE_TYPE_ATTRIBUTE: c_int = 2;

pub const DOM_NODE_TYPE_TEXT: c_int = 3;

pub const DOM_NODE_TYPE_CDATA_SECTION: c_int = 4;

pub const DOM_NODE_TYPE_PROCESSING_INSTRUCTIONS: c_int = 5;

pub const DOM_NODE_TYPE_COMMENT: c_int = 6;

pub const DOM_NODE_TYPE_DOCUMENT: c_int = 7;

pub const DOM_NODE_TYPE_DOCUMENT_TYPE: c_int = 8;

pub const DOM_NODE_TYPE_DOCUMENT_FRAGMENT: c_int = 9;

pub const DOM_NODE_TYPE_NUM_VALUES: c_int = 10;

pub const cef_dom_node_type_t = c_uint;

pub const DOM_FORM_CONTROL_TYPE_UNSUPPORTED: c_int = 0;

pub const DOM_FORM_CONTROL_TYPE_BUTTON_BUTTON: c_int = 1;

pub const DOM_FORM_CONTROL_TYPE_BUTTON_SUBMIT: c_int = 2;

pub const DOM_FORM_CONTROL_TYPE_BUTTON_RESET: c_int = 3;

pub const DOM_FORM_CONTROL_TYPE_BUTTON_POPOVER: c_int = 4;

pub const DOM_FORM_CONTROL_TYPE_FIELDSET: c_int = 5;

pub const DOM_FORM_CONTROL_TYPE_INPUT_BUTTON: c_int = 6;

pub const DOM_FORM_CONTROL_TYPE_INPUT_CHECKBOX: c_int = 7;

pub const DOM_FORM_CONTROL_TYPE_INPUT_COLOR: c_int = 8;

pub const DOM_FORM_CONTROL_TYPE_INPUT_DATE: c_int = 9;

pub const DOM_FORM_CONTROL_TYPE_INPUT_DATETIME_LOCAL: c_int = 10;

pub const DOM_FORM_CONTROL_TYPE_INPUT_EMAIL: c_int = 11;

pub const DOM_FORM_CONTROL_TYPE_INPUT_FILE: c_int = 12;

pub const DOM_FORM_CONTROL_TYPE_INPUT_HIDDEN: c_int = 13;

pub const DOM_FORM_CONTROL_TYPE_INPUT_IMAGE: c_int = 14;

pub const DOM_FORM_CONTROL_TYPE_INPUT_MONTH: c_int = 15;

pub const DOM_FORM_CONTROL_TYPE_INPUT_NUMBER: c_int = 16;

pub const DOM_FORM_CONTROL_TYPE_INPUT_PASSWORD: c_int = 17;

pub const DOM_FORM_CONTROL_TYPE_INPUT_RADIO: c_int = 18;

pub const DOM_FORM_CONTROL_TYPE_INPUT_RANGE: c_int = 19;

pub const DOM_FORM_CONTROL_TYPE_INPUT_RESET: c_int = 20;

pub const DOM_FORM_CONTROL_TYPE_INPUT_SEARCH: c_int = 21;

pub const DOM_FORM_CONTROL_TYPE_INPUT_SUBMIT: c_int = 22;

pub const DOM_FORM_CONTROL_TYPE_INPUT_TELEPHONE: c_int = 23;

pub const DOM_FORM_CONTROL_TYPE_INPUT_TEXT: c_int = 24;

pub const DOM_FORM_CONTROL_TYPE_INPUT_TIME: c_int = 25;

pub const DOM_FORM_CONTROL_TYPE_INPUT_URL: c_int = 26;

pub const DOM_FORM_CONTROL_TYPE_INPUT_WEEK: c_int = 27;

pub const DOM_FORM_CONTROL_TYPE_OUTPUT: c_int = 28;

pub const DOM_FORM_CONTROL_TYPE_SELECT_ONE: c_int = 29;

pub const DOM_FORM_CONTROL_TYPE_SELECT_MULTIPLE: c_int = 30;

pub const DOM_FORM_CONTROL_TYPE_TEXT_AREA: c_int = 31;

pub const DOM_FORM_CONTROL_TYPE_NUM_VALUES: c_int = 32;

pub const cef_dom_form_control_type_t = c_uint;

pub const FILE_DIALOG_OPEN: c_int = 0;

pub const FILE_DIALOG_OPEN_MULTIPLE: c_int = 1;

pub const FILE_DIALOG_OPEN_FOLDER: c_int = 2;

pub const FILE_DIALOG_SAVE: c_int = 3;

pub const FILE_DIALOG_NUM_VALUES: c_int = 4;

pub const cef_file_dialog_mode_t = c_uint;

pub const COLOR_MODEL_UNKNOWN: c_int = 0;

pub const COLOR_MODEL_GRAY: c_int = 1;

pub const COLOR_MODEL_COLOR: c_int = 2;

pub const COLOR_MODEL_CMYK: c_int = 3;

pub const COLOR_MODEL_CMY: c_int = 4;

pub const COLOR_MODEL_KCMY: c_int = 5;

pub const COLOR_MODEL_CMY_K: c_int = 6;

pub const COLOR_MODEL_BLACK: c_int = 7;

pub const COLOR_MODEL_GRAYSCALE: c_int = 8;

pub const COLOR_MODEL_RGB: c_int = 9;

pub const COLOR_MODEL_RGB16: c_int = 10;

pub const COLOR_MODEL_RGBA: c_int = 11;

pub const COLOR_MODEL_COLORMODE_COLOR: c_int = 12;

pub const COLOR_MODEL_COLORMODE_MONOCHROME: c_int = 13;

pub const COLOR_MODEL_HP_COLOR_COLOR: c_int = 14;

pub const COLOR_MODEL_HP_COLOR_BLACK: c_int = 15;

pub const COLOR_MODEL_PRINTOUTMODE_NORMAL: c_int = 16;

pub const COLOR_MODEL_PRINTOUTMODE_NORMAL_GRAY: c_int = 17;

pub const COLOR_MODEL_PROCESSCOLORMODEL_CMYK: c_int = 18;

pub const COLOR_MODEL_PROCESSCOLORMODEL_GREYSCALE: c_int = 19;

pub const COLOR_MODEL_PROCESSCOLORMODEL_RGB: c_int = 20;

pub const COLOR_MODEL_NUM_VALUES: c_int = 21;

pub const cef_color_model_t = c_uint;

pub const DUPLEX_MODE_UNKNOWN: c_int = -1;

pub const DUPLEX_MODE_SIMPLEX: c_int = 0;

pub const DUPLEX_MODE_LONG_EDGE: c_int = 1;

pub const DUPLEX_MODE_SHORT_EDGE: c_int = 2;

pub const DUPLEX_MODE_NUM_VALUES: c_int = 3;

pub const cef_duplex_mode_t = c_int;

pub const CT_POINTER: c_int = 0;

pub const CT_CROSS: c_int = 1;

pub const CT_HAND: c_int = 2;

pub const CT_IBEAM: c_int = 3;

pub const CT_WAIT: c_int = 4;

pub const CT_HELP: c_int = 5;

pub const CT_EASTRESIZE: c_int = 6;

pub const CT_NORTHRESIZE: c_int = 7;

pub const CT_NORTHEASTRESIZE: c_int = 8;

pub const CT_NORTHWESTRESIZE: c_int = 9;

pub const CT_SOUTHRESIZE: c_int = 10;

pub const CT_SOUTHEASTRESIZE: c_int = 11;

pub const CT_SOUTHWESTRESIZE: c_int = 12;

pub const CT_WESTRESIZE: c_int = 13;

pub const CT_NORTHSOUTHRESIZE: c_int = 14;

pub const CT_EASTWESTRESIZE: c_int = 15;

pub const CT_NORTHEASTSOUTHWESTRESIZE: c_int = 16;

pub const CT_NORTHWESTSOUTHEASTRESIZE: c_int = 17;

pub const CT_COLUMNRESIZE: c_int = 18;

pub const CT_ROWRESIZE: c_int = 19;

pub const CT_MIDDLEPANNING: c_int = 20;

pub const CT_EASTPANNING: c_int = 21;

pub const CT_NORTHPANNING: c_int = 22;

pub const CT_NORTHEASTPANNING: c_int = 23;

pub const CT_NORTHWESTPANNING: c_int = 24;

pub const CT_SOUTHPANNING: c_int = 25;

pub const CT_SOUTHEASTPANNING: c_int = 26;

pub const CT_SOUTHWESTPANNING: c_int = 27;

pub const CT_WESTPANNING: c_int = 28;

pub const CT_MOVE: c_int = 29;

pub const CT_VERTICALTEXT: c_int = 30;

pub const CT_CELL: c_int = 31;

pub const CT_CONTEXTMENU: c_int = 32;

pub const CT_ALIAS: c_int = 33;

pub const CT_PROGRESS: c_int = 34;

pub const CT_NODROP: c_int = 35;

pub const CT_COPY: c_int = 36;

pub const CT_NONE: c_int = 37;

pub const CT_NOTALLOWED: c_int = 38;

pub const CT_ZOOMIN: c_int = 39;

pub const CT_ZOOMOUT: c_int = 40;

pub const CT_GRAB: c_int = 41;

pub const CT_GRABBING: c_int = 42;

pub const CT_MIDDLE_PANNING_VERTICAL: c_int = 43;

pub const CT_MIDDLE_PANNING_HORIZONTAL: c_int = 44;

pub const CT_CUSTOM: c_int = 45;

pub const CT_DND_NONE: c_int = 46;

pub const CT_DND_MOVE: c_int = 47;

pub const CT_DND_COPY: c_int = 48;

pub const CT_DND_LINK: c_int = 49;

pub const CT_NUM_VALUES: c_int = 50;

pub const cef_cursor_type_t = c_uint;

pub const struct__cef_cursor_info_t = extern struct {
    hotspot: cef_point_t = @import("std").mem.zeroes(cef_point_t),
    image_scale_factor: f32 = 0,
    buffer: ?*anyopaque = null,
    size: cef_size_t = @import("std").mem.zeroes(cef_size_t),
};

pub const cef_cursor_info_t = struct__cef_cursor_info_t;

pub const UU_NONE: c_int = 0;

pub const UU_NORMAL: c_int = 1;

pub const UU_SPACES: c_int = 2;

pub const UU_PATH_SEPARATORS: c_int = 4;

pub const UU_URL_SPECIAL_CHARS_EXCEPT_PATH_SEPARATORS: c_int = 8;

pub const UU_REPLACE_PLUS_WITH_SPACE: c_int = 16;

pub const cef_uri_unescape_rule_t = c_uint;

pub const JSON_PARSER_RFC: c_int = 0;

pub const JSON_PARSER_ALLOW_TRAILING_COMMAS: c_int = 1;

pub const cef_json_parser_options_t = c_uint;

pub const JSON_WRITER_DEFAULT: c_int = 0;

pub const JSON_WRITER_OMIT_BINARY_VALUES: c_int = 1;

pub const JSON_WRITER_OMIT_DOUBLE_TYPE_PRESERVATION: c_int = 2;

pub const JSON_WRITER_PRETTY_PRINT: c_int = 4;

pub const cef_json_writer_options_t = c_uint;

pub const PDF_PRINT_MARGIN_DEFAULT: c_int = 0;

pub const PDF_PRINT_MARGIN_NONE: c_int = 1;

pub const PDF_PRINT_MARGIN_CUSTOM: c_int = 2;

pub const cef_pdf_print_margin_type_t = c_uint;

pub const struct__cef_pdf_print_settings_t = extern struct {
    size: usize = 0,
    landscape: c_int = 0,
    print_background: c_int = 0,
    scale: f64 = 0,
    paper_width: f64 = 0,
    paper_height: f64 = 0,
    prefer_css_page_size: c_int = 0,
    margin_type: cef_pdf_print_margin_type_t = @import("std").mem.zeroes(cef_pdf_print_margin_type_t),
    margin_top: f64 = 0,
    margin_right: f64 = 0,
    margin_bottom: f64 = 0,
    margin_left: f64 = 0,
    page_ranges: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    display_header_footer: c_int = 0,
    header_template: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    footer_template: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    generate_tagged_pdf: c_int = 0,
    generate_document_outline: c_int = 0,
};

pub const cef_pdf_print_settings_t = struct__cef_pdf_print_settings_t;

pub const SCALE_FACTOR_NONE: c_int = 0;

pub const SCALE_FACTOR_100P: c_int = 1;

pub const SCALE_FACTOR_125P: c_int = 2;

pub const SCALE_FACTOR_133P: c_int = 3;

pub const SCALE_FACTOR_140P: c_int = 4;

pub const SCALE_FACTOR_150P: c_int = 5;

pub const SCALE_FACTOR_180P: c_int = 6;

pub const SCALE_FACTOR_200P: c_int = 7;

pub const SCALE_FACTOR_250P: c_int = 8;

pub const SCALE_FACTOR_300P: c_int = 9;

pub const SCALE_FACTOR_NUM_VALUES: c_int = 10;

pub const cef_scale_factor_t = c_uint;

pub const REFERRER_POLICY_CLEAR_REFERRER_ON_TRANSITION_FROM_SECURE_TO_INSECURE: c_int = 0;

pub const REFERRER_POLICY_DEFAULT: c_int = 0;

pub const REFERRER_POLICY_REDUCE_REFERRER_GRANULARITY_ON_TRANSITION_CROSS_ORIGIN: c_int = 1;

pub const REFERRER_POLICY_ORIGIN_ONLY_ON_TRANSITION_CROSS_ORIGIN: c_int = 2;

pub const REFERRER_POLICY_NEVER_CLEAR_REFERRER: c_int = 3;

pub const REFERRER_POLICY_ORIGIN: c_int = 4;

pub const REFERRER_POLICY_CLEAR_REFERRER_ON_TRANSITION_CROSS_ORIGIN: c_int = 5;

pub const REFERRER_POLICY_ORIGIN_CLEAR_ON_TRANSITION_FROM_SECURE_TO_INSECURE: c_int = 6;

pub const REFERRER_POLICY_NO_REFERRER: c_int = 7;

pub const REFERRER_POLICY_NUM_VALUES: c_int = 8;

pub const cef_referrer_policy_t = c_uint;

pub const RESPONSE_FILTER_NEED_MORE_DATA: c_int = 0;

pub const RESPONSE_FILTER_DONE: c_int = 1;

pub const RESPONSE_FILTER_ERROR: c_int = 2;

pub const cef_response_filter_status_t = c_uint;

pub const CEF_ALPHA_TYPE_OPAQUE: c_int = 0;

pub const CEF_ALPHA_TYPE_PREMULTIPLIED: c_int = 1;

pub const CEF_ALPHA_TYPE_POSTMULTIPLIED: c_int = 2;

pub const cef_alpha_type_t = c_uint;

pub const CEF_TEXT_STYLE_BOLD: c_int = 0;

pub const CEF_TEXT_STYLE_ITALIC: c_int = 1;

pub const CEF_TEXT_STYLE_STRIKE: c_int = 2;

pub const CEF_TEXT_STYLE_DIAGONAL_STRIKE: c_int = 3;

pub const CEF_TEXT_STYLE_UNDERLINE: c_int = 4;

pub const CEF_TEXT_STYLE_NUM_VALUES: c_int = 5;

pub const cef_text_style_t = c_uint;

pub const CEF_AXIS_ALIGNMENT_START: c_int = 0;

pub const CEF_AXIS_ALIGNMENT_CENTER: c_int = 1;

pub const CEF_AXIS_ALIGNMENT_END: c_int = 2;

pub const CEF_AXIS_ALIGNMENT_STRETCH: c_int = 3;

pub const CEF_AXIS_ALIGNMENT_NUM_VALUES: c_int = 4;

pub const cef_axis_alignment_t = c_uint;

pub const struct__cef_box_layout_settings_t = extern struct {
    size: usize = 0,
    horizontal: c_int = 0,
    inside_border_horizontal_spacing: c_int = 0,
    inside_border_vertical_spacing: c_int = 0,
    inside_border_insets: cef_insets_t = @import("std").mem.zeroes(cef_insets_t),
    between_child_spacing: c_int = 0,
    main_axis_alignment: cef_axis_alignment_t = @import("std").mem.zeroes(cef_axis_alignment_t),
    cross_axis_alignment: cef_axis_alignment_t = @import("std").mem.zeroes(cef_axis_alignment_t),
    minimum_cross_axis_size: c_int = 0,
    default_flex: c_int = 0,
};

pub const cef_box_layout_settings_t = struct__cef_box_layout_settings_t;

pub const CEF_BUTTON_STATE_NORMAL: c_int = 0;

pub const CEF_BUTTON_STATE_HOVERED: c_int = 1;

pub const CEF_BUTTON_STATE_PRESSED: c_int = 2;

pub const CEF_BUTTON_STATE_DISABLED: c_int = 3;

pub const CEF_BUTTON_STATE_NUM_VALUES: c_int = 4;

pub const cef_button_state_t = c_uint;

pub const CEF_HORIZONTAL_ALIGNMENT_LEFT: c_int = 0;

pub const CEF_HORIZONTAL_ALIGNMENT_CENTER: c_int = 1;

pub const CEF_HORIZONTAL_ALIGNMENT_RIGHT: c_int = 2;

pub const cef_horizontal_alignment_t = c_uint;

pub const CEF_MENU_ANCHOR_TOPLEFT: c_int = 0;

pub const CEF_MENU_ANCHOR_TOPRIGHT: c_int = 1;

pub const CEF_MENU_ANCHOR_BOTTOMCENTER: c_int = 2;

pub const CEF_MENU_ANCHOR_NUM_VALUES: c_int = 3;

pub const cef_menu_anchor_position_t = c_uint;

pub const CEF_MENU_COLOR_TEXT: c_int = 0;

pub const CEF_MENU_COLOR_TEXT_HOVERED: c_int = 1;

pub const CEF_MENU_COLOR_TEXT_ACCELERATOR: c_int = 2;

pub const CEF_MENU_COLOR_TEXT_ACCELERATOR_HOVERED: c_int = 3;

pub const CEF_MENU_COLOR_BACKGROUND: c_int = 4;

pub const CEF_MENU_COLOR_BACKGROUND_HOVERED: c_int = 5;

pub const CEF_MENU_COLOR_NUM_VALUES: c_int = 6;

pub const cef_menu_color_type_t = c_uint;

pub const SSL_CONNECTION_VERSION_UNKNOWN: c_int = 0;

pub const SSL_CONNECTION_VERSION_SSL2: c_int = 1;

pub const SSL_CONNECTION_VERSION_SSL3: c_int = 2;

pub const SSL_CONNECTION_VERSION_TLS1: c_int = 3;

pub const SSL_CONNECTION_VERSION_TLS1_1: c_int = 4;

pub const SSL_CONNECTION_VERSION_TLS1_2: c_int = 5;

pub const SSL_CONNECTION_VERSION_TLS1_3: c_int = 6;

pub const SSL_CONNECTION_VERSION_QUIC: c_int = 7;

pub const SSL_CONNECTION_VERSION_NUM_VALUES: c_int = 8;

pub const cef_ssl_version_t = c_uint;

pub const SSL_CONTENT_NORMAL_CONTENT: c_int = 0;

pub const SSL_CONTENT_DISPLAYED_INSECURE_CONTENT: c_int = 1;

pub const SSL_CONTENT_RAN_INSECURE_CONTENT: c_int = 2;

pub const cef_ssl_content_status_t = c_uint;

pub const CEF_SCHEME_OPTION_NONE: c_int = 0;

pub const CEF_SCHEME_OPTION_STANDARD: c_int = 1;

pub const CEF_SCHEME_OPTION_LOCAL: c_int = 2;

pub const CEF_SCHEME_OPTION_DISPLAY_ISOLATED: c_int = 4;

pub const CEF_SCHEME_OPTION_SECURE: c_int = 8;

pub const CEF_SCHEME_OPTION_CORS_ENABLED: c_int = 16;

pub const CEF_SCHEME_OPTION_CSP_BYPASSING: c_int = 32;

pub const CEF_SCHEME_OPTION_FETCH_ENABLED: c_int = 64;

pub const cef_scheme_options_t = c_uint;

pub const struct__cef_range_t = extern struct {
    from: u32 = 0,
    to: u32 = 0,
};

pub const cef_range_t = struct__cef_range_t;

pub const CEF_CUS_SOLID: c_int = 0;

pub const CEF_CUS_DOT: c_int = 1;

pub const CEF_CUS_DASH: c_int = 2;

pub const CEF_CUS_NONE: c_int = 3;

pub const CEF_CUS_NUM_VALUES: c_int = 4;

pub const cef_composition_underline_style_t = c_uint;

pub const struct__cef_composition_underline_t = extern struct {
    size: usize = 0,
    range: cef_range_t = @import("std").mem.zeroes(cef_range_t),
    color: cef_color_t = 0,
    background_color: cef_color_t = 0,
    thick: c_int = 0,
    style: cef_composition_underline_style_t = @import("std").mem.zeroes(cef_composition_underline_style_t),
};

pub const cef_composition_underline_t = struct__cef_composition_underline_t;

pub const CEF_CHANNEL_LAYOUT_NONE: c_int = 0;

pub const CEF_CHANNEL_LAYOUT_UNSUPPORTED: c_int = 1;

pub const CEF_CHANNEL_LAYOUT_MONO: c_int = 2;

pub const CEF_CHANNEL_LAYOUT_STEREO: c_int = 3;

pub const CEF_CHANNEL_LAYOUT_2_1: c_int = 4;

pub const CEF_CHANNEL_LAYOUT_SURROUND: c_int = 5;

pub const CEF_CHANNEL_LAYOUT_4_0: c_int = 6;

pub const CEF_CHANNEL_LAYOUT_2_2: c_int = 7;

pub const CEF_CHANNEL_LAYOUT_QUAD: c_int = 8;

pub const CEF_CHANNEL_LAYOUT_5_0: c_int = 9;

pub const CEF_CHANNEL_LAYOUT_5_1: c_int = 10;

pub const CEF_CHANNEL_LAYOUT_5_0_BACK: c_int = 11;

pub const CEF_CHANNEL_LAYOUT_5_1_BACK: c_int = 12;

pub const CEF_CHANNEL_LAYOUT_7_0: c_int = 13;

pub const CEF_CHANNEL_LAYOUT_7_1: c_int = 14;

pub const CEF_CHANNEL_LAYOUT_7_1_WIDE: c_int = 15;

pub const CEF_CHANNEL_LAYOUT_STEREO_DOWNMIX: c_int = 16;

pub const CEF_CHANNEL_LAYOUT_2POINT1: c_int = 17;

pub const CEF_CHANNEL_LAYOUT_3_1: c_int = 18;

pub const CEF_CHANNEL_LAYOUT_4_1: c_int = 19;

pub const CEF_CHANNEL_LAYOUT_6_0: c_int = 20;

pub const CEF_CHANNEL_LAYOUT_6_0_FRONT: c_int = 21;

pub const CEF_CHANNEL_LAYOUT_HEXAGONAL: c_int = 22;

pub const CEF_CHANNEL_LAYOUT_6_1: c_int = 23;

pub const CEF_CHANNEL_LAYOUT_6_1_BACK: c_int = 24;

pub const CEF_CHANNEL_LAYOUT_6_1_FRONT: c_int = 25;

pub const CEF_CHANNEL_LAYOUT_7_0_FRONT: c_int = 26;

pub const CEF_CHANNEL_LAYOUT_7_1_WIDE_BACK: c_int = 27;

pub const CEF_CHANNEL_LAYOUT_OCTAGONAL: c_int = 28;

pub const CEF_CHANNEL_LAYOUT_DISCRETE: c_int = 29;

pub const CEF_CHANNEL_LAYOUT_STEREO_AND_KEYBOARD_MIC: c_int = 30;

pub const CEF_CHANNEL_LAYOUT_4_1_QUAD_SIDE: c_int = 31;

pub const CEF_CHANNEL_LAYOUT_BITSTREAM: c_int = 32;

pub const CEF_CHANNEL_LAYOUT_5_1_4_DOWNMIX: c_int = 33;

pub const CEF_CHANNEL_LAYOUT_1_1: c_int = 34;

pub const CEF_CHANNEL_LAYOUT_3_1_BACK: c_int = 35;

pub const CEF_CHANNEL_LAYOUT_5_1_4: c_int = 36;

pub const CEF_CHANNEL_LAYOUT_7_1_4: c_int = 37;

pub const CEF_CHANNEL_NUM_VALUES: c_int = 38;

pub const cef_channel_layout_t = c_uint;

pub const struct__cef_audio_parameters_t = extern struct {
    size: usize = 0,
    channel_layout: cef_channel_layout_t = @import("std").mem.zeroes(cef_channel_layout_t),
    sample_rate: c_int = 0,
    frames_per_buffer: c_int = 0,
};

pub const cef_audio_parameters_t = struct__cef_audio_parameters_t;

pub const CEF_MRCR_UNKNOWN_ERROR: c_int = 0;

pub const CEF_MRCR_OK: c_int = 1;

pub const CEF_MRCR_TIMED_OUT: c_int = 2;

pub const CEF_MRCR_ROUTE_NOT_FOUND: c_int = 3;

pub const CEF_MRCR_SINK_NOT_FOUND: c_int = 4;

pub const CEF_MRCR_INVALID_ORIGIN: c_int = 5;

pub const CEF_MRCR_OFF_THE_RECORD_MISMATCH_DEPRECATED: c_int = 6;

pub const CEF_MRCR_NO_SUPPORTED_PROVIDER: c_int = 7;

pub const CEF_MRCR_CANCELLED: c_int = 8;

pub const CEF_MRCR_ROUTE_ALREADY_EXISTS: c_int = 9;

pub const CEF_MRCR_DESKTOP_PICKER_FAILED: c_int = 10;

pub const CEF_MRCR_ROUTE_ALREADY_TERMINATED: c_int = 11;

pub const CEF_MRCR_REDUNDANT_REQUEST: c_int = 12;

pub const CEF_MRCR_USER_NOT_ALLOWED: c_int = 13;

pub const CEF_MRCR_NOTIFICATION_DISABLED: c_int = 14;

pub const CEF_MRCR_NUM_VALUES: c_int = 15;

pub const cef_media_route_create_result_t = c_uint;

pub const CEF_MRCS_UNKNOWN: c_int = -1;

pub const CEF_MRCS_CONNECTING: c_int = 0;

pub const CEF_MRCS_CONNECTED: c_int = 1;

pub const CEF_MRCS_CLOSED: c_int = 2;

pub const CEF_MRCS_TERMINATED: c_int = 3;

pub const CEF_MRCS_NUM_VALUES: c_int = 4;

pub const cef_media_route_connection_state_t = c_int;

pub const CEF_MSIT_CAST: c_int = 0;

pub const CEF_MSIT_CAST_AUDIO_GROUP: c_int = 1;

pub const CEF_MSIT_CAST_AUDIO: c_int = 2;

pub const CEF_MSIT_MEETING: c_int = 3;

pub const CEF_MSIT_HANGOUT: c_int = 4;

pub const CEF_MSIT_EDUCATION: c_int = 5;

pub const CEF_MSIT_WIRED_DISPLAY: c_int = 6;

pub const CEF_MSIT_GENERIC: c_int = 7;

pub const CEF_MSIT_NUM_VALUES: c_int = 8;

pub const cef_media_sink_icon_type_t = c_uint;

pub const struct__cef_media_sink_device_info_t = extern struct {
    size: usize = 0,
    ip_address: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    port: c_int = 0,
    model_name: cef_string_t = @import("std").mem.zeroes(cef_string_t),
};

pub const cef_media_sink_device_info_t = struct__cef_media_sink_device_info_t;

pub const CEF_TFC_UNKNOWN: c_int = 0;

pub const CEF_TFC_CUT: c_int = 1;

pub const CEF_TFC_COPY: c_int = 2;

pub const CEF_TFC_PASTE: c_int = 3;

pub const CEF_TFC_SELECT_ALL: c_int = 4;

pub const CEF_TFC_SELECT_WORD: c_int = 5;

pub const CEF_TFC_UNDO: c_int = 6;

pub const CEF_TFC_DELETE: c_int = 7;

pub const CEF_TFC_NUM_VALUES: c_int = 8;

pub const cef_text_field_commands_t = c_uint;

pub const CEF_CTT_UNKNOWN: c_int = 0;

pub const CEF_CTT_NONE: c_int = 1;

pub const CEF_CTT_NORMAL: c_int = 2;

pub const CEF_CTT_LOCATION: c_int = 3;

pub const CEF_CTT_NUM_VALUES: c_int = 4;

pub const cef_chrome_toolbar_type_t = c_uint;

pub const CEF_CPAIT_BOOKMARK_STAR: c_int = 0;

pub const CEF_CPAIT_CLICK_TO_CALL: c_int = 1;

pub const CEF_CPAIT_COOKIE_CONTROLS: c_int = 2;

pub const CEF_CPAIT_FILE_SYSTEM_ACCESS: c_int = 3;

pub const CEF_CPAIT_FIND: c_int = 4;

pub const CEF_CPAIT_MEMORY_SAVER: c_int = 5;

pub const CEF_CPAIT_INTENT_PICKER: c_int = 6;

pub const CEF_CPAIT_LOCAL_CARD_MIGRATION: c_int = 7;

pub const CEF_CPAIT_MANAGE_PASSWORDS: c_int = 8;

pub const CEF_CPAIT_PAYMENTS_OFFER_NOTIFICATION: c_int = 9;

pub const CEF_CPAIT_PRICE_TRACKING: c_int = 10;

pub const CEF_CPAIT_PWA_INSTALL: c_int = 11;

pub const CEF_CPAIT_QR_CODE_GENERATOR_DEPRECATED: c_int = 12;

pub const CEF_CPAIT_READER_MODE_DEPRECATED: c_int = 13;

pub const CEF_CPAIT_SAVE_AUTOFILL_ADDRESS: c_int = 14;

pub const CEF_CPAIT_SAVE_CARD: c_int = 15;

pub const CEF_CPAIT_SEND_TAB_TO_SELF_DEPRECATED: c_int = 16;

pub const CEF_CPAIT_SHARING_HUB: c_int = 17;

pub const CEF_CPAIT_SIDE_SEARCH_DEPRECATED: c_int = 18;

pub const CEF_CPAIT_SMS_REMOTE_FETCHER: c_int = 19;

pub const CEF_CPAIT_TRANSLATE: c_int = 20;

pub const CEF_CPAIT_VIRTUAL_CARD_ENROLL: c_int = 21;

pub const CEF_CPAIT_VIRTUAL_CARD_INFORMATION: c_int = 22;

pub const CEF_CPAIT_ZOOM: c_int = 23;

pub const CEF_CPAIT_SAVE_IBAN: c_int = 24;

pub const CEF_CPAIT_MANDATORY_REAUTH: c_int = 25;

pub const CEF_CPAIT_PRICE_INSIGHTS: c_int = 26;

pub const CEF_CPAIT_READ_ANYTHING_DEPRECATED: c_int = 27;

pub const CEF_CPAIT_PRODUCT_SPECIFICATIONS: c_int = 28;

pub const CEF_CPAIT_LENS_OVERLAY: c_int = 29;

pub const CEF_CPAIT_DISCOUNTS: c_int = 30;

pub const CEF_CPAIT_OPTIMIZATION_GUIDE: c_int = 31;

pub const CEF_CPAIT_COLLABORATION_MESSAGING: c_int = 32;

pub const CEF_CPAIT_CHANGE_PASSWORD: c_int = 33;

pub const CEF_CPAIT_LENS_OVERLAY_HOMEWORK: c_int = 34;

pub const CEF_CPAIT_AI_MODE: c_int = 35;

pub const CEF_CPAIT_READING_MODE: c_int = 36;

pub const CEF_CPAIT_CONTEXTUAL_SIDE_PANEL: c_int = 37;

pub const CEF_CPAIT_JS_OPTIMIZATIONS: c_int = 38;

pub const CEF_CPAIT_RECORD_REPLAY: c_int = 39;

pub const CEF_CPAIT_INDIGO: c_int = 40;

pub const CEF_CPAIT_FEDERATION: c_int = 41;

pub const CEF_CPAIT_GLIC: c_int = 42;

pub const CEF_CPAIT_ANCHORED_CONTEXTUAL_CUE: c_int = 43;

pub const CEF_CPAIT_WEB_AUTHN_AMBIENT_SIGNIN: c_int = 44;

pub const CEF_CPAIT_AUTOFILL_PAYMENT: c_int = 45;

pub const CEF_CPAIT_MULTISTEP_FILTER: c_int = 46;

pub const CEF_CPAIT_PAYMENTS_CHURNED_USERS: c_int = 47;

pub const CEF_CPAIT_FAKE_PAGE_ACTION_FOR_DEBUG: c_int = 48;

pub const CEF_CPAIT_WALLET_REMINDER_NOTICE: c_int = 49;

pub const CEF_CPAIT_NUM_VALUES: c_int = 50;

pub const cef_chrome_page_action_icon_type_t = c_uint;

pub const CEF_CTBT_CAST_DEPRECATED: c_int = 0;

pub const CEF_CTBT_DOWNLOAD_DEPRECATED: c_int = 1;

pub const CEF_CTBT_SEND_TAB_TO_SELF_DEPRECATED: c_int = 2;

pub const CEF_CTBT_SIDE_PANEL_DEPRECATED: c_int = 3;

pub const CEF_CTBT_MEDIA: c_int = 4;

pub const CEF_CTBT_TAB_SEARCH_DEPRECATED: c_int = 5;

pub const CEF_CTBT_BATTERY_SAVER: c_int = 6;

pub const CEF_CTBT_AVATAR: c_int = 7;

pub const CEF_CTBT_NUM_VALUES: c_int = 8;

pub const cef_chrome_toolbar_button_type_t = c_uint;

pub const CEF_DOCKING_MODE_TOP_LEFT: c_int = 0;

pub const CEF_DOCKING_MODE_TOP_RIGHT: c_int = 1;

pub const CEF_DOCKING_MODE_BOTTOM_LEFT: c_int = 2;

pub const CEF_DOCKING_MODE_BOTTOM_RIGHT: c_int = 3;

pub const CEF_DOCKING_MODE_CUSTOM: c_int = 4;

pub const CEF_DOCKING_MODE_NUM_VALUES: c_int = 5;

pub const cef_docking_mode_t = c_uint;

pub const CEF_SHOW_STATE_NORMAL: c_int = 0;

pub const CEF_SHOW_STATE_MINIMIZED: c_int = 1;

pub const CEF_SHOW_STATE_MAXIMIZED: c_int = 2;

pub const CEF_SHOW_STATE_FULLSCREEN: c_int = 3;

pub const CEF_SHOW_STATE_HIDDEN: c_int = 4;

pub const CEF_SHOW_STATE_NUM_VALUES: c_int = 5;

pub const cef_show_state_t = c_uint;

pub const CEF_THS_FLAG_NONE: c_int = 0;

pub const CEF_THS_FLAG_ENABLED: c_int = 1;

pub const CEF_THS_FLAG_ORIENTATION: c_int = 2;

pub const CEF_THS_FLAG_ORIGIN: c_int = 4;

pub const CEF_THS_FLAG_ALPHA: c_int = 8;

pub const cef_touch_handle_state_flags_t = c_uint;

pub const struct__cef_touch_handle_state_t = extern struct {
    size: usize = 0,
    touch_handle_id: c_int = 0,
    flags: u32 = 0,
    enabled: c_int = 0,
    orientation: cef_horizontal_alignment_t = @import("std").mem.zeroes(cef_horizontal_alignment_t),
    mirror_vertical: c_int = 0,
    mirror_horizontal: c_int = 0,
    origin: cef_point_t = @import("std").mem.zeroes(cef_point_t),
    alpha: f32 = 0,
};

pub const cef_touch_handle_state_t = struct__cef_touch_handle_state_t;

pub const CEF_MEDIA_PERMISSION_NONE: c_int = 0;

pub const CEF_MEDIA_PERMISSION_DEVICE_AUDIO_CAPTURE: c_int = 1;

pub const CEF_MEDIA_PERMISSION_DEVICE_VIDEO_CAPTURE: c_int = 2;

pub const CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE: c_int = 4;

pub const CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE: c_int = 8;

pub const cef_media_access_permission_types_t = c_uint;

pub const CEF_PERMISSION_TYPE_NONE: c_int = 0;

pub const CEF_PERMISSION_TYPE_AR_SESSION: c_int = 1;

pub const CEF_PERMISSION_TYPE_CAMERA_PAN_TILT_ZOOM: c_int = 2;

pub const CEF_PERMISSION_TYPE_CAMERA_STREAM: c_int = 4;

pub const CEF_PERMISSION_TYPE_CAPTURED_SURFACE_CONTROL: c_int = 8;

pub const CEF_PERMISSION_TYPE_CLIPBOARD: c_int = 16;

pub const CEF_PERMISSION_TYPE_TOP_LEVEL_STORAGE_ACCESS: c_int = 32;

pub const CEF_PERMISSION_TYPE_DISK_QUOTA: c_int = 64;

pub const CEF_PERMISSION_TYPE_LOCAL_FONTS: c_int = 128;

pub const CEF_PERMISSION_TYPE_GEOLOCATION: c_int = 256;

pub const CEF_PERMISSION_TYPE_HAND_TRACKING: c_int = 512;

pub const CEF_PERMISSION_TYPE_IDENTITY_PROVIDER: c_int = 1024;

pub const CEF_PERMISSION_TYPE_IDLE_DETECTION: c_int = 2048;

pub const CEF_PERMISSION_TYPE_MIC_STREAM: c_int = 4096;

pub const CEF_PERMISSION_TYPE_MIDI_SYSEX: c_int = 8192;

pub const CEF_PERMISSION_TYPE_MULTIPLE_DOWNLOADS: c_int = 16384;

pub const CEF_PERMISSION_TYPE_NOTIFICATIONS: c_int = 32768;

pub const CEF_PERMISSION_TYPE_KEYBOARD_LOCK: c_int = 65536;

pub const CEF_PERMISSION_TYPE_POINTER_LOCK: c_int = 131072;

pub const CEF_PERMISSION_TYPE_PROTECTED_MEDIA_IDENTIFIER: c_int = 262144;

pub const CEF_PERMISSION_TYPE_REGISTER_PROTOCOL_HANDLER: c_int = 524288;

pub const CEF_PERMISSION_TYPE_STORAGE_ACCESS: c_int = 1048576;

pub const CEF_PERMISSION_TYPE_VR_SESSION: c_int = 2097152;

pub const CEF_PERMISSION_TYPE_WEB_APP_INSTALLATION: c_int = 4194304;

pub const CEF_PERMISSION_TYPE_WINDOW_MANAGEMENT: c_int = 8388608;

pub const CEF_PERMISSION_TYPE_FILE_SYSTEM_ACCESS: c_int = 16777216;

pub const CEF_PERMISSION_TYPE_LOCAL_NETWORK_ACCESS_DEPRECATED: c_int = 33554432;

pub const CEF_PERMISSION_TYPE_LOCAL_NETWORK: c_int = 67108864;

pub const CEF_PERMISSION_TYPE_LOOPBACK_NETWORK: c_int = 134217728;

pub const CEF_PERMISSION_TYPE_SENSORS: c_int = 268435456;

pub const CEF_PERMISSION_TYPE_AMBIENT_LOGIN: c_int = 536870912;

pub const cef_permission_request_types_t = c_uint;

pub const CEF_PERMISSION_RESULT_ACCEPT: c_int = 0;

pub const CEF_PERMISSION_RESULT_DENY: c_int = 1;

pub const CEF_PERMISSION_RESULT_DISMISS: c_int = 2;

pub const CEF_PERMISSION_RESULT_IGNORE: c_int = 3;

pub const CEF_PERMISSION_RESULT_NUM_VALUES: c_int = 4;

pub const cef_permission_request_result_t = c_uint;

pub const CEF_TEST_CERT_OK_IP: c_int = 0;

pub const CEF_TEST_CERT_OK_DOMAIN: c_int = 1;

pub const CEF_TEST_CERT_EXPIRED: c_int = 2;

pub const CEF_TEST_CERT_NUM_VALUES: c_int = 3;

pub const cef_test_cert_type_t = c_uint;

pub const CEF_PREFERENCES_TYPE_GLOBAL: c_int = 0;

pub const CEF_PREFERENCES_TYPE_REQUEST_CONTEXT: c_int = 1;

pub const CEF_PREFERENCES_TYPE_NUM_VALUES: c_int = 2;

pub const cef_preferences_type_t = c_uint;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_NONE: c_int = 0;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_FAILED: c_int = 1;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_ACCESS_DENIED: c_int = 2;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_NO_SPACE: c_int = 3;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_NAME_TOO_LONG: c_int = 5;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_TOO_LARGE: c_int = 6;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_VIRUS_INFECTED: c_int = 7;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_TRANSIENT_ERROR: c_int = 10;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_BLOCKED: c_int = 11;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_SECURITY_CHECK_FAILED: c_int = 12;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_TOO_SHORT: c_int = 13;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_HASH_MISMATCH: c_int = 14;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_FILE_SAME_AS_SOURCE: c_int = 15;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_NETWORK_FAILED: c_int = 20;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_NETWORK_TIMEOUT: c_int = 21;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_NETWORK_DISCONNECTED: c_int = 22;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_NETWORK_SERVER_DOWN: c_int = 23;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_NETWORK_INVALID_REQUEST: c_int = 24;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_FAILED: c_int = 30;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_NO_RANGE: c_int = 31;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_BAD_CONTENT: c_int = 33;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_UNAUTHORIZED: c_int = 34;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_CERT_PROBLEM: c_int = 35;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_FORBIDDEN: c_int = 36;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_UNREACHABLE: c_int = 37;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_CONTENT_LENGTH_MISMATCH: c_int = 38;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_SERVER_CROSS_ORIGIN_REDIRECT: c_int = 39;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_USER_CANCELED: c_int = 40;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_USER_SHUTDOWN: c_int = 41;

pub const CEF_DOWNLOAD_INTERRUPT_REASON_CRASH: c_int = 50;

pub const cef_download_interrupt_reason_t = c_uint;

pub const CEF_GESTURE_COMMAND_BACK: c_int = 0;

pub const CEF_GESTURE_COMMAND_FORWARD: c_int = 1;

pub const cef_gesture_command_t = c_uint;

pub const CEF_ZOOM_COMMAND_OUT: c_int = 0;

pub const CEF_ZOOM_COMMAND_RESET: c_int = 1;

pub const CEF_ZOOM_COMMAND_IN: c_int = 2;

pub const cef_zoom_command_t = c_uint;

pub const CEF_COLOR_VARIANT_SYSTEM: c_int = 0;

pub const CEF_COLOR_VARIANT_LIGHT: c_int = 1;

pub const CEF_COLOR_VARIANT_DARK: c_int = 2;

pub const CEF_COLOR_VARIANT_TONAL_SPOT: c_int = 3;

pub const CEF_COLOR_VARIANT_NEUTRAL: c_int = 4;

pub const CEF_COLOR_VARIANT_VIBRANT: c_int = 5;

pub const CEF_COLOR_VARIANT_EXPRESSIVE: c_int = 6;

pub const CEF_COLOR_VARIANT_NUM_VALUES: c_int = 7;

pub const cef_color_variant_t = c_uint;

pub const CEF_TASK_TYPE_UNKNOWN: c_int = 0;

pub const CEF_TASK_TYPE_BROWSER: c_int = 1;

pub const CEF_TASK_TYPE_GPU: c_int = 2;

pub const CEF_TASK_TYPE_ZYGOTE: c_int = 3;

pub const CEF_TASK_TYPE_UTILITY: c_int = 4;

pub const CEF_TASK_TYPE_RENDERER: c_int = 5;

pub const CEF_TASK_TYPE_EXTENSION: c_int = 6;

pub const CEF_TASK_TYPE_GUEST: c_int = 7;

pub const CEF_TASK_TYPE_PLUGIN_DEPRECATED: c_int = 8;

pub const CEF_TASK_TYPE_SANDBOX_HELPER: c_int = 9;

pub const CEF_TASK_TYPE_DEDICATED_WORKER: c_int = 10;

pub const CEF_TASK_TYPE_SHARED_WORKER: c_int = 11;

pub const CEF_TASK_TYPE_SERVICE_WORKER: c_int = 12;

pub const CEF_TASK_TYPE_NUM_VALUES: c_int = 13;

pub const cef_task_type_t = c_uint;

pub const struct__cef_task_info_t = extern struct {
    size: usize = 0,
    id: i64 = 0,
    type: cef_task_type_t = @import("std").mem.zeroes(cef_task_type_t),
    is_killable: c_int = 0,
    title: cef_string_t = @import("std").mem.zeroes(cef_string_t),
    cpu_usage: f64 = 0,
    number_of_processors: c_int = 0,
    memory: i64 = 0,
    gpu_memory: i64 = 0,
    is_gpu_memory_inflated: c_int = 0,
};

pub const cef_task_info_t = struct__cef_task_info_t;

pub const struct__cef_base_ref_counted_t = extern struct {
    size: usize = 0,
    add_ref: ?*const fn (self: [*c]struct__cef_base_ref_counted_t) callconv(.c) void = null,
    release: ?*const fn (self: [*c]struct__cef_base_ref_counted_t) callconv(.c) c_int = null,
    has_one_ref: ?*const fn (self: [*c]struct__cef_base_ref_counted_t) callconv(.c) c_int = null,
    has_at_least_one_ref: ?*const fn (self: [*c]struct__cef_base_ref_counted_t) callconv(.c) c_int = null,
};

pub const cef_base_ref_counted_t = struct__cef_base_ref_counted_t;

pub const struct__cef_base_scoped_t = extern struct {
    size: usize = 0,
    del: ?*const fn (self: [*c]struct__cef_base_scoped_t) callconv(.c) void = null,
};

pub const cef_base_scoped_t = struct__cef_base_scoped_t;

pub const struct__cef_audio_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_audio_parameters: ?*const fn (self: [*c]struct__cef_audio_handler_t, browser: [*c]struct__cef_browser_t, params: [*c]cef_audio_parameters_t) callconv(.c) c_int = null,
    on_audio_stream_started: ?*const fn (self: [*c]struct__cef_audio_handler_t, browser: [*c]struct__cef_browser_t, params: [*c]const cef_audio_parameters_t, channels: c_int) callconv(.c) void = null,
    on_audio_stream_packet: ?*const fn (self: [*c]struct__cef_audio_handler_t, browser: [*c]struct__cef_browser_t, data: [*c][*c]const f32, frames: c_int, pts: i64) callconv(.c) void = null,
    on_audio_stream_stopped: ?*const fn (self: [*c]struct__cef_audio_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    on_audio_stream_error: ?*const fn (self: [*c]struct__cef_audio_handler_t, browser: [*c]struct__cef_browser_t, message: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const struct__cef_command_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_chrome_command: ?*const fn (self: [*c]struct__cef_command_handler_t, browser: [*c]struct__cef_browser_t, command_id: c_int, disposition: cef_window_open_disposition_t) callconv(.c) c_int = null,
    is_chrome_app_menu_item_visible: ?*const fn (self: [*c]struct__cef_command_handler_t, browser: [*c]struct__cef_browser_t, command_id: c_int) callconv(.c) c_int = null,
    is_chrome_app_menu_item_enabled: ?*const fn (self: [*c]struct__cef_command_handler_t, browser: [*c]struct__cef_browser_t, command_id: c_int) callconv(.c) c_int = null,
    is_chrome_page_action_icon_visible: ?*const fn (self: [*c]struct__cef_command_handler_t, icon_type: cef_chrome_page_action_icon_type_t) callconv(.c) c_int = null,
    is_chrome_toolbar_button_visible: ?*const fn (self: [*c]struct__cef_command_handler_t, button_type: cef_chrome_toolbar_button_type_t) callconv(.c) c_int = null,
};

pub const struct__cef_string_visitor_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    visit: ?*const fn (self: [*c]struct__cef_string_visitor_t, string: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const struct__cef_post_data_element_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_read_only: ?*const fn (self: [*c]struct__cef_post_data_element_t) callconv(.c) c_int = null,
    set_to_empty: ?*const fn (self: [*c]struct__cef_post_data_element_t) callconv(.c) void = null,
    set_to_file: ?*const fn (self: [*c]struct__cef_post_data_element_t, fileName: [*c]const cef_string_t) callconv(.c) void = null,
    set_to_bytes: ?*const fn (self: [*c]struct__cef_post_data_element_t, size: usize, bytes: ?*const anyopaque) callconv(.c) void = null,
    get_type: ?*const fn (self: [*c]struct__cef_post_data_element_t) callconv(.c) cef_postdataelement_type_t = null,
    get_file: ?*const fn (self: [*c]struct__cef_post_data_element_t) callconv(.c) cef_string_userfree_t = null,
    get_bytes_count: ?*const fn (self: [*c]struct__cef_post_data_element_t) callconv(.c) usize = null,
    get_bytes: ?*const fn (self: [*c]struct__cef_post_data_element_t, size: usize, bytes: ?*anyopaque) callconv(.c) usize = null,
};

pub const struct__cef_post_data_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_read_only: ?*const fn (self: [*c]struct__cef_post_data_t) callconv(.c) c_int = null,
    has_excluded_elements: ?*const fn (self: [*c]struct__cef_post_data_t) callconv(.c) c_int = null,
    get_element_count: ?*const fn (self: [*c]struct__cef_post_data_t) callconv(.c) usize = null,
    get_elements: ?*const fn (self: [*c]struct__cef_post_data_t, elementsCount: [*c]usize, elements: [*c][*c]struct__cef_post_data_element_t) callconv(.c) void = null,
    remove_element: ?*const fn (self: [*c]struct__cef_post_data_t, element: [*c]struct__cef_post_data_element_t) callconv(.c) c_int = null,
    add_element: ?*const fn (self: [*c]struct__cef_post_data_t, element: [*c]struct__cef_post_data_element_t) callconv(.c) c_int = null,
    remove_elements: ?*const fn (self: [*c]struct__cef_post_data_t) callconv(.c) void = null,
};

pub const struct__cef_request_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_read_only: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) c_int = null,
    get_url: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_string_userfree_t = null,
    set_url: ?*const fn (self: [*c]struct__cef_request_t, url: [*c]const cef_string_t) callconv(.c) void = null,
    get_method: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_string_userfree_t = null,
    set_method: ?*const fn (self: [*c]struct__cef_request_t, method: [*c]const cef_string_t) callconv(.c) void = null,
    set_referrer: ?*const fn (self: [*c]struct__cef_request_t, referrer_url: [*c]const cef_string_t, policy: cef_referrer_policy_t) callconv(.c) void = null,
    get_referrer_url: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_string_userfree_t = null,
    get_referrer_policy: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_referrer_policy_t = null,
    get_post_data: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) [*c]struct__cef_post_data_t = null,
    set_post_data: ?*const fn (self: [*c]struct__cef_request_t, postData: [*c]struct__cef_post_data_t) callconv(.c) void = null,
    get_header_map: ?*const fn (self: [*c]struct__cef_request_t, headerMap: cef_string_multimap_t) callconv(.c) void = null,
    set_header_map: ?*const fn (self: [*c]struct__cef_request_t, headerMap: cef_string_multimap_t) callconv(.c) void = null,
    get_header_by_name: ?*const fn (self: [*c]struct__cef_request_t, name: [*c]const cef_string_t) callconv(.c) cef_string_userfree_t = null,
    set_header_by_name: ?*const fn (self: [*c]struct__cef_request_t, name: [*c]const cef_string_t, value: [*c]const cef_string_t, overwrite: c_int) callconv(.c) void = null,
    set: ?*const fn (self: [*c]struct__cef_request_t, url: [*c]const cef_string_t, method: [*c]const cef_string_t, postData: [*c]struct__cef_post_data_t, headerMap: cef_string_multimap_t) callconv(.c) void = null,
    get_flags: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) c_int = null,
    set_flags: ?*const fn (self: [*c]struct__cef_request_t, flags: c_int) callconv(.c) void = null,
    get_first_party_for_cookies: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_string_userfree_t = null,
    set_first_party_for_cookies: ?*const fn (self: [*c]struct__cef_request_t, url: [*c]const cef_string_t) callconv(.c) void = null,
    get_resource_type: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_resource_type_t = null,
    get_transition_type: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) cef_transition_type_t = null,
    get_identifier: ?*const fn (self: [*c]struct__cef_request_t) callconv(.c) u64 = null,
};

pub const struct__cef_task_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    execute: ?*const fn (self: [*c]struct__cef_task_t) callconv(.c) void = null,
};

pub const struct__cef_task_runner_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_same: ?*const fn (self: [*c]struct__cef_task_runner_t, that: [*c]struct__cef_task_runner_t) callconv(.c) c_int = null,
    belongs_to_current_thread: ?*const fn (self: [*c]struct__cef_task_runner_t) callconv(.c) c_int = null,
    belongs_to_thread: ?*const fn (self: [*c]struct__cef_task_runner_t, threadId: cef_thread_id_t) callconv(.c) c_int = null,
    post_task: ?*const fn (self: [*c]struct__cef_task_runner_t, task: [*c]struct__cef_task_t) callconv(.c) c_int = null,
    post_delayed_task: ?*const fn (self: [*c]struct__cef_task_runner_t, task: [*c]struct__cef_task_t, delay_ms: i64) callconv(.c) c_int = null,
};

pub const struct__cef_v8_exception_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_message: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) cef_string_userfree_t = null,
    get_source_line: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) cef_string_userfree_t = null,
    get_script_resource_name: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) cef_string_userfree_t = null,
    get_line_number: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) c_int = null,
    get_start_position: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) c_int = null,
    get_end_position: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) c_int = null,
    get_start_column: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) c_int = null,
    get_end_column: ?*const fn (self: [*c]struct__cef_v8_exception_t) callconv(.c) c_int = null,
};

pub const struct__cef_v8_array_buffer_release_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    release_buffer: ?*const fn (self: [*c]struct__cef_v8_array_buffer_release_callback_t, buffer: ?*anyopaque) callconv(.c) void = null,
};

pub const struct__cef_v8_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    execute: ?*const fn (self: [*c]struct__cef_v8_handler_t, name: [*c]const cef_string_t, object: [*c]struct__cef_v8_value_t, argumentsCount: usize, arguments: [*c]const [*c]struct__cef_v8_value_t, retval: [*c][*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
};

pub const struct__cef_v8_value_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_undefined: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_null: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_bool: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_int: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_uint: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_double: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_date: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_string: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_object: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_array: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_array_buffer: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_function: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_promise: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_v8_value_t, that: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    get_bool_value: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    get_int_value: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) i32 = null,
    get_uint_value: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) u32 = null,
    get_double_value: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) f64 = null,
    get_date_value: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) cef_basetime_t = null,
    get_string_value: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) cef_string_userfree_t = null,
    is_user_created: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    has_exception: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    get_exception: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) [*c]struct__cef_v8_exception_t = null,
    clear_exception: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    will_rethrow_exceptions: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    set_rethrow_exceptions: ?*const fn (self: [*c]struct__cef_v8_value_t, rethrow: c_int) callconv(.c) c_int = null,
    has_value_bykey: ?*const fn (self: [*c]struct__cef_v8_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    has_value_byindex: ?*const fn (self: [*c]struct__cef_v8_value_t, index: c_int) callconv(.c) c_int = null,
    delete_value_bykey: ?*const fn (self: [*c]struct__cef_v8_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    delete_value_byindex: ?*const fn (self: [*c]struct__cef_v8_value_t, index: c_int) callconv(.c) c_int = null,
    get_value_bykey: ?*const fn (self: [*c]struct__cef_v8_value_t, key: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_v8_value_t = null,
    get_value_byindex: ?*const fn (self: [*c]struct__cef_v8_value_t, index: c_int) callconv(.c) [*c]struct__cef_v8_value_t = null,
    set_value_bykey: ?*const fn (self: [*c]struct__cef_v8_value_t, key: [*c]const cef_string_t, value: [*c]struct__cef_v8_value_t, attribute: cef_v8_propertyattribute_t) callconv(.c) c_int = null,
    set_value_byindex: ?*const fn (self: [*c]struct__cef_v8_value_t, index: c_int, value: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    set_value_byaccessor: ?*const fn (self: [*c]struct__cef_v8_value_t, key: [*c]const cef_string_t, attribute: cef_v8_propertyattribute_t) callconv(.c) c_int = null,
    get_keys: ?*const fn (self: [*c]struct__cef_v8_value_t, keys: cef_string_list_t) callconv(.c) c_int = null,
    set_user_data: ?*const fn (self: [*c]struct__cef_v8_value_t, user_data: [*c]struct__cef_base_ref_counted_t) callconv(.c) c_int = null,
    get_user_data: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) [*c]struct__cef_base_ref_counted_t = null,
    get_externally_allocated_memory: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    adjust_externally_allocated_memory: ?*const fn (self: [*c]struct__cef_v8_value_t, change_in_bytes: c_int) callconv(.c) c_int = null,
    get_array_length: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    get_array_buffer_release_callback: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) [*c]struct__cef_v8_array_buffer_release_callback_t = null,
    neuter_array_buffer: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    get_array_buffer_byte_length: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) usize = null,
    get_array_buffer_data: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) ?*anyopaque = null,
    get_function_name: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) cef_string_userfree_t = null,
    get_function_handler: ?*const fn (self: [*c]struct__cef_v8_value_t) callconv(.c) [*c]struct__cef_v8_handler_t = null,
    execute_function: ?*const fn (self: [*c]struct__cef_v8_value_t, object: [*c]struct__cef_v8_value_t, argumentsCount: usize, arguments: [*c]const [*c]struct__cef_v8_value_t) callconv(.c) [*c]struct__cef_v8_value_t = null,
    execute_function_with_context: ?*const fn (self: [*c]struct__cef_v8_value_t, context: [*c]struct__cef_v8_context_t, object: [*c]struct__cef_v8_value_t, argumentsCount: usize, arguments: [*c]const [*c]struct__cef_v8_value_t) callconv(.c) [*c]struct__cef_v8_value_t = null,
    resolve_promise: ?*const fn (self: [*c]struct__cef_v8_value_t, arg: [*c]struct__cef_v8_value_t) callconv(.c) c_int = null,
    reject_promise: ?*const fn (self: [*c]struct__cef_v8_value_t, errorMsg: [*c]const cef_string_t) callconv(.c) c_int = null,
};

pub const struct__cef_v8_context_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_task_runner: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) [*c]struct__cef_task_runner_t = null,
    is_valid: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) c_int = null,
    get_browser: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) [*c]struct__cef_browser_t = null,
    get_frame: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) [*c]struct__cef_frame_t = null,
    get_global: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) [*c]struct__cef_v8_value_t = null,
    enter: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) c_int = null,
    exit: ?*const fn (self: [*c]struct__cef_v8_context_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_v8_context_t, that: [*c]struct__cef_v8_context_t) callconv(.c) c_int = null,
    eval: ?*const fn (self: [*c]struct__cef_v8_context_t, code: [*c]const cef_string_t, script_url: [*c]const cef_string_t, start_line: c_int, retval: [*c][*c]struct__cef_v8_value_t, exception: [*c][*c]struct__cef_v8_exception_t) callconv(.c) c_int = null,
};

pub const struct__cef_domnode_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_type: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_dom_node_type_t = null,
    is_text: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    is_element: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    is_editable: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    is_form_control_element: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    get_form_control_element_type: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_dom_form_control_type_t = null,
    is_same: ?*const fn (self: [*c]struct__cef_domnode_t, that: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    get_name: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_string_userfree_t = null,
    get_value: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_string_userfree_t = null,
    set_value: ?*const fn (self: [*c]struct__cef_domnode_t, value: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_as_markup: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_string_userfree_t = null,
    get_document: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) [*c]struct__cef_domdocument_t = null,
    get_parent: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_previous_sibling: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_next_sibling: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    has_children: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    get_first_child: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_last_child: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_element_tag_name: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_string_userfree_t = null,
    has_element_attributes: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) c_int = null,
    has_element_attribute: ?*const fn (self: [*c]struct__cef_domnode_t, attrName: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_element_attribute: ?*const fn (self: [*c]struct__cef_domnode_t, attrName: [*c]const cef_string_t) callconv(.c) cef_string_userfree_t = null,
    get_element_attributes: ?*const fn (self: [*c]struct__cef_domnode_t, attrMap: cef_string_map_t) callconv(.c) void = null,
    set_element_attribute: ?*const fn (self: [*c]struct__cef_domnode_t, attrName: [*c]const cef_string_t, value: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_element_inner_text: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_string_userfree_t = null,
    get_element_bounds: ?*const fn (self: [*c]struct__cef_domnode_t) callconv(.c) cef_rect_t = null,
};

pub const struct__cef_domdocument_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_type: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) cef_dom_document_type_t = null,
    get_document: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_body: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_head: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_title: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) cef_string_userfree_t = null,
    get_element_by_id: ?*const fn (self: [*c]struct__cef_domdocument_t, id: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    get_focused_node: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) [*c]struct__cef_domnode_t = null,
    has_selection: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) c_int = null,
    get_selection_start_offset: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) c_int = null,
    get_selection_end_offset: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) c_int = null,
    get_selection_as_markup: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) cef_string_userfree_t = null,
    get_selection_as_text: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) cef_string_userfree_t = null,
    get_base_url: ?*const fn (self: [*c]struct__cef_domdocument_t) callconv(.c) cef_string_userfree_t = null,
    get_complete_url: ?*const fn (self: [*c]struct__cef_domdocument_t, partialURL: [*c]const cef_string_t) callconv(.c) cef_string_userfree_t = null,
};

pub const struct__cef_domvisitor_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    visit: ?*const fn (self: [*c]struct__cef_domvisitor_t, document: [*c]struct__cef_domdocument_t) callconv(.c) void = null,
};

pub const struct__cef_urlrequest_client_t = opaque {};

pub const struct__cef_urlrequest_t = opaque {};

pub const struct__cef_binary_value_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    is_owned: ?*const fn (self: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_binary_value_t, that: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    is_equal: ?*const fn (self: [*c]struct__cef_binary_value_t, that: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    copy: ?*const fn (self: [*c]struct__cef_binary_value_t) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_raw_data: ?*const fn (self: [*c]struct__cef_binary_value_t) callconv(.c) ?*const anyopaque = null,
    get_size: ?*const fn (self: [*c]struct__cef_binary_value_t) callconv(.c) usize = null,
    get_data: ?*const fn (self: [*c]struct__cef_binary_value_t, buffer: ?*anyopaque, buffer_size: usize, data_offset: usize) callconv(.c) usize = null,
};

pub const struct__cef_dictionary_value_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    is_owned: ?*const fn (self: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_dictionary_value_t, that: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    is_equal: ?*const fn (self: [*c]struct__cef_dictionary_value_t, that: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    copy: ?*const fn (self: [*c]struct__cef_dictionary_value_t, exclude_empty_children: c_int) callconv(.c) [*c]struct__cef_dictionary_value_t = null,
    get_size: ?*const fn (self: [*c]struct__cef_dictionary_value_t) callconv(.c) usize = null,
    clear: ?*const fn (self: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    has_key: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_keys: ?*const fn (self: [*c]struct__cef_dictionary_value_t, keys: cef_string_list_t) callconv(.c) c_int = null,
    remove: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_type: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) cef_value_type_t = null,
    get_value: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_value_t = null,
    get_bool: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_int: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_double: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) f64 = null,
    get_string: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) cef_string_userfree_t = null,
    get_binary: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_dictionary: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_dictionary_value_t = null,
    get_list: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_list_value_t = null,
    set_value: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    set_null: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_bool: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: c_int) callconv(.c) c_int = null,
    set_int: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: c_int) callconv(.c) c_int = null,
    set_double: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: f64) callconv(.c) c_int = null,
    set_string: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_binary: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    set_dictionary: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    set_list: ?*const fn (self: [*c]struct__cef_dictionary_value_t, key: [*c]const cef_string_t, value: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
};

pub const struct__cef_value_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    is_owned: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_value_t, that: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    is_equal: ?*const fn (self: [*c]struct__cef_value_t, that: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    copy: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) [*c]struct__cef_value_t = null,
    get_type: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) cef_value_type_t = null,
    get_bool: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    get_int: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    get_double: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) f64 = null,
    get_string: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) cef_string_userfree_t = null,
    get_binary: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_dictionary: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) [*c]struct__cef_dictionary_value_t = null,
    get_list: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) [*c]struct__cef_list_value_t = null,
    set_null: ?*const fn (self: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    set_bool: ?*const fn (self: [*c]struct__cef_value_t, value: c_int) callconv(.c) c_int = null,
    set_int: ?*const fn (self: [*c]struct__cef_value_t, value: c_int) callconv(.c) c_int = null,
    set_double: ?*const fn (self: [*c]struct__cef_value_t, value: f64) callconv(.c) c_int = null,
    set_string: ?*const fn (self: [*c]struct__cef_value_t, value: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_binary: ?*const fn (self: [*c]struct__cef_value_t, value: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    set_dictionary: ?*const fn (self: [*c]struct__cef_value_t, value: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    set_list: ?*const fn (self: [*c]struct__cef_value_t, value: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
};

pub const struct__cef_list_value_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
    is_owned: ?*const fn (self: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_list_value_t, that: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
    is_equal: ?*const fn (self: [*c]struct__cef_list_value_t, that: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
    copy: ?*const fn (self: [*c]struct__cef_list_value_t) callconv(.c) [*c]struct__cef_list_value_t = null,
    set_size: ?*const fn (self: [*c]struct__cef_list_value_t, size: usize) callconv(.c) c_int = null,
    get_size: ?*const fn (self: [*c]struct__cef_list_value_t) callconv(.c) usize = null,
    clear: ?*const fn (self: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
    remove: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) c_int = null,
    get_type: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) cef_value_type_t = null,
    get_value: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) [*c]struct__cef_value_t = null,
    get_bool: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) c_int = null,
    get_int: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) c_int = null,
    get_double: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) f64 = null,
    get_string: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) cef_string_userfree_t = null,
    get_binary: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_dictionary: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) [*c]struct__cef_dictionary_value_t = null,
    get_list: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) [*c]struct__cef_list_value_t = null,
    set_value: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    set_null: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize) callconv(.c) c_int = null,
    set_bool: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: c_int) callconv(.c) c_int = null,
    set_int: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: c_int) callconv(.c) c_int = null,
    set_double: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: f64) callconv(.c) c_int = null,
    set_string: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_binary: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: [*c]struct__cef_binary_value_t) callconv(.c) c_int = null,
    set_dictionary: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    set_list: ?*const fn (self: [*c]struct__cef_list_value_t, index: usize, value: [*c]struct__cef_list_value_t) callconv(.c) c_int = null,
};

pub const struct__cef_shared_memory_region_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_shared_memory_region_t) callconv(.c) c_int = null,
    size: ?*const fn (self: [*c]struct__cef_shared_memory_region_t) callconv(.c) usize = null,
    memory: ?*const fn (self: [*c]struct__cef_shared_memory_region_t) callconv(.c) ?*anyopaque = null,
};

pub const struct__cef_process_message_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_process_message_t) callconv(.c) c_int = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_process_message_t) callconv(.c) c_int = null,
    copy: ?*const fn (self: [*c]struct__cef_process_message_t) callconv(.c) [*c]struct__cef_process_message_t = null,
    get_name: ?*const fn (self: [*c]struct__cef_process_message_t) callconv(.c) cef_string_userfree_t = null,
    get_argument_list: ?*const fn (self: [*c]struct__cef_process_message_t) callconv(.c) [*c]struct__cef_list_value_t = null,
    get_shared_memory_region: ?*const fn (self: [*c]struct__cef_process_message_t) callconv(.c) [*c]struct__cef_shared_memory_region_t = null,
};

pub const struct__cef_frame_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) c_int = null,
    undo: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    redo: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    cut: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    copy: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    paste: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    paste_and_match_style: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    del: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    select_all: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    view_source: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) void = null,
    get_source: ?*const fn (self: [*c]struct__cef_frame_t, visitor: [*c]struct__cef_string_visitor_t) callconv(.c) void = null,
    get_text: ?*const fn (self: [*c]struct__cef_frame_t, visitor: [*c]struct__cef_string_visitor_t) callconv(.c) void = null,
    load_request: ?*const fn (self: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t) callconv(.c) void = null,
    load_url: ?*const fn (self: [*c]struct__cef_frame_t, url: [*c]const cef_string_t) callconv(.c) void = null,
    execute_java_script: ?*const fn (self: [*c]struct__cef_frame_t, code: [*c]const cef_string_t, script_url: [*c]const cef_string_t, start_line: c_int) callconv(.c) void = null,
    is_main: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) c_int = null,
    is_focused: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) c_int = null,
    get_name: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) cef_string_userfree_t = null,
    get_identifier: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) cef_string_userfree_t = null,
    get_parent: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) [*c]struct__cef_frame_t = null,
    get_url: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) cef_string_userfree_t = null,
    get_browser: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) [*c]struct__cef_browser_t = null,
    get_v8_context: ?*const fn (self: [*c]struct__cef_frame_t) callconv(.c) [*c]struct__cef_v8_context_t = null,
    visit_dom: ?*const fn (self: [*c]struct__cef_frame_t, visitor: [*c]struct__cef_domvisitor_t) callconv(.c) void = null,
    create_urlrequest: ?*const fn (self: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, client: ?*struct__cef_urlrequest_client_t) callconv(.c) ?*struct__cef_urlrequest_t = null,
    send_process_message: ?*const fn (self: [*c]struct__cef_frame_t, target_process: cef_process_id_t, message: [*c]struct__cef_process_message_t) callconv(.c) void = null,
};

pub const struct__cef_context_menu_params_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_xcoord: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) c_int = null,
    get_ycoord: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) c_int = null,
    get_type_flags: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_context_menu_type_flags_t = null,
    get_link_url: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_unfiltered_link_url: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_source_url: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    has_image_contents: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) c_int = null,
    get_title_text: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_page_url: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_frame_url: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_frame_charset: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_media_type: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_context_menu_media_type_t = null,
    get_media_state_flags: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_context_menu_media_state_flags_t = null,
    get_selection_text: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_misspelled_word: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_string_userfree_t = null,
    get_dictionary_suggestions: ?*const fn (self: [*c]struct__cef_context_menu_params_t, suggestions: cef_string_list_t) callconv(.c) c_int = null,
    is_editable: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) c_int = null,
    is_spell_check_enabled: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) c_int = null,
    get_edit_state_flags: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) cef_context_menu_edit_state_flags_t = null,
    is_custom_menu: ?*const fn (self: [*c]struct__cef_context_menu_params_t) callconv(.c) c_int = null,
};

pub const struct__cef_menu_model_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_sub_menu: ?*const fn (self: [*c]struct__cef_menu_model_t) callconv(.c) c_int = null,
    clear: ?*const fn (self: [*c]struct__cef_menu_model_t) callconv(.c) c_int = null,
    get_count: ?*const fn (self: [*c]struct__cef_menu_model_t) callconv(.c) usize = null,
    add_separator: ?*const fn (self: [*c]struct__cef_menu_model_t) callconv(.c) c_int = null,
    add_item: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) c_int = null,
    add_check_item: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) c_int = null,
    add_radio_item: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, label: [*c]const cef_string_t, group_id: c_int) callconv(.c) c_int = null,
    add_sub_menu: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_menu_model_t = null,
    insert_separator_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    insert_item_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) c_int = null,
    insert_check_item_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) c_int = null,
    insert_radio_item_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, command_id: c_int, label: [*c]const cef_string_t, group_id: c_int) callconv(.c) c_int = null,
    insert_sub_menu_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_menu_model_t = null,
    remove: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    remove_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    get_index_of: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    get_command_id_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    set_command_id_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, command_id: c_int) callconv(.c) c_int = null,
    get_label: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) cef_string_userfree_t = null,
    get_label_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) cef_string_userfree_t = null,
    set_label: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, label: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_label_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, label: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_type: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) cef_menu_item_type_t = null,
    get_type_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) cef_menu_item_type_t = null,
    get_group_id: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    get_group_id_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    set_group_id: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, group_id: c_int) callconv(.c) c_int = null,
    set_group_id_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, group_id: c_int) callconv(.c) c_int = null,
    get_sub_menu: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) [*c]struct__cef_menu_model_t = null,
    get_sub_menu_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) [*c]struct__cef_menu_model_t = null,
    is_visible: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    is_visible_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    set_visible: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, visible: c_int) callconv(.c) c_int = null,
    set_visible_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, visible: c_int) callconv(.c) c_int = null,
    is_enabled: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    is_enabled_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    set_enabled: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, enabled: c_int) callconv(.c) c_int = null,
    set_enabled_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, enabled: c_int) callconv(.c) c_int = null,
    is_checked: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    is_checked_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    set_checked: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, checked: c_int) callconv(.c) c_int = null,
    set_checked_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, checked: c_int) callconv(.c) c_int = null,
    has_accelerator: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    has_accelerator_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    set_accelerator: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, key_code: c_int, shift_pressed: c_int, ctrl_pressed: c_int, alt_pressed: c_int) callconv(.c) c_int = null,
    set_accelerator_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, key_code: c_int, shift_pressed: c_int, ctrl_pressed: c_int, alt_pressed: c_int) callconv(.c) c_int = null,
    remove_accelerator: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int) callconv(.c) c_int = null,
    remove_accelerator_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize) callconv(.c) c_int = null,
    get_accelerator: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, key_code: [*c]c_int, shift_pressed: [*c]c_int, ctrl_pressed: [*c]c_int, alt_pressed: [*c]c_int) callconv(.c) c_int = null,
    get_accelerator_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: usize, key_code: [*c]c_int, shift_pressed: [*c]c_int, ctrl_pressed: [*c]c_int, alt_pressed: [*c]c_int) callconv(.c) c_int = null,
    set_color: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, color_type: cef_menu_color_type_t, color: cef_color_t) callconv(.c) c_int = null,
    set_color_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: c_int, color_type: cef_menu_color_type_t, color: cef_color_t) callconv(.c) c_int = null,
    get_color: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, color_type: cef_menu_color_type_t, color: [*c]cef_color_t) callconv(.c) c_int = null,
    get_color_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: c_int, color_type: cef_menu_color_type_t, color: [*c]cef_color_t) callconv(.c) c_int = null,
    set_font_list: ?*const fn (self: [*c]struct__cef_menu_model_t, command_id: c_int, font_list: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_font_list_at: ?*const fn (self: [*c]struct__cef_menu_model_t, index: c_int, font_list: [*c]const cef_string_t) callconv(.c) c_int = null,
};

pub const struct__cef_run_context_menu_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_run_context_menu_callback_t, command_id: c_int, event_flags: cef_event_flags_t) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_run_context_menu_callback_t) callconv(.c) void = null,
};

pub const struct__cef_run_quick_menu_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_run_quick_menu_callback_t, command_id: c_int, event_flags: cef_event_flags_t) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_run_quick_menu_callback_t) callconv(.c) void = null,
};

pub const struct__cef_context_menu_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_before_context_menu: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, params: [*c]struct__cef_context_menu_params_t, model: [*c]struct__cef_menu_model_t) callconv(.c) void = null,
    run_context_menu: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, params: [*c]struct__cef_context_menu_params_t, model: [*c]struct__cef_menu_model_t, callback: [*c]struct__cef_run_context_menu_callback_t) callconv(.c) c_int = null,
    on_context_menu_command: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, params: [*c]struct__cef_context_menu_params_t, command_id: c_int, event_flags: cef_event_flags_t) callconv(.c) c_int = null,
    on_context_menu_dismissed: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t) callconv(.c) void = null,
    run_quick_menu: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, location: [*c]const cef_point_t, size: [*c]const cef_size_t, edit_state_flags: cef_quick_menu_edit_state_flags_t, callback: [*c]struct__cef_run_quick_menu_callback_t) callconv(.c) c_int = null,
    on_quick_menu_command: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, command_id: c_int, event_flags: cef_event_flags_t) callconv(.c) c_int = null,
    on_quick_menu_dismissed: ?*const fn (self: [*c]struct__cef_context_menu_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t) callconv(.c) void = null,
};

pub const struct__cef_file_dialog_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_file_dialog_callback_t, file_paths: cef_string_list_t) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_file_dialog_callback_t) callconv(.c) void = null,
};

pub const struct__cef_dialog_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_file_dialog: ?*const fn (self: [*c]struct__cef_dialog_handler_t, browser: [*c]struct__cef_browser_t, mode: cef_file_dialog_mode_t, title: [*c]const cef_string_t, default_file_path: [*c]const cef_string_t, accept_filters: cef_string_list_t, accept_extensions: cef_string_list_t, accept_descriptions: cef_string_list_t, callback: [*c]struct__cef_file_dialog_callback_t) callconv(.c) c_int = null,
};

pub const struct__cef_display_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_address_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, url: [*c]const cef_string_t) callconv(.c) void = null,
    on_title_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, title: [*c]const cef_string_t) callconv(.c) void = null,
    on_favicon_urlchange: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, icon_urls: cef_string_list_t) callconv(.c) void = null,
    on_fullscreen_mode_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, fullscreen: c_int) callconv(.c) void = null,
    on_tooltip: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, text: [*c]cef_string_t) callconv(.c) c_int = null,
    on_status_message: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, value: [*c]const cef_string_t) callconv(.c) void = null,
    on_console_message: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, level: cef_log_severity_t, message: [*c]const cef_string_t, source: [*c]const cef_string_t, line: c_int) callconv(.c) c_int = null,
    on_auto_resize: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, new_size: [*c]const cef_size_t) callconv(.c) c_int = null,
    on_loading_progress_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, progress: f64) callconv(.c) void = null,
    on_cursor_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, cursor: cef_cursor_handle_t, @"type": cef_cursor_type_t, custom_cursor_info: [*c]const cef_cursor_info_t) callconv(.c) c_int = null,
    on_media_access_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, has_video_access: c_int, has_audio_access: c_int) callconv(.c) void = null,
    on_contents_bounds_change: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, new_bounds: [*c]const cef_rect_t) callconv(.c) c_int = null,
    get_root_window_screen_rect: ?*const fn (self: [*c]struct__cef_display_handler_t, browser: [*c]struct__cef_browser_t, rect: [*c]cef_rect_t) callconv(.c) c_int = null,
};

pub const struct__cef_download_item_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
    is_in_progress: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
    is_complete: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
    is_canceled: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
    is_interrupted: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
    get_interrupt_reason: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_download_interrupt_reason_t = null,
    get_current_speed: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) i64 = null,
    get_percent_complete: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
    get_total_bytes: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) i64 = null,
    get_received_bytes: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) i64 = null,
    get_start_time: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_basetime_t = null,
    get_end_time: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_basetime_t = null,
    get_full_path: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_string_userfree_t = null,
    get_id: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) u32 = null,
    get_url: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_string_userfree_t = null,
    get_original_url: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_string_userfree_t = null,
    get_suggested_file_name: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_string_userfree_t = null,
    get_content_disposition: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_string_userfree_t = null,
    get_mime_type: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) cef_string_userfree_t = null,
    is_paused: ?*const fn (self: [*c]struct__cef_download_item_t) callconv(.c) c_int = null,
};

pub const struct__cef_before_download_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_before_download_callback_t, download_path: [*c]const cef_string_t, show_dialog: c_int) callconv(.c) void = null,
};

pub const struct__cef_download_item_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cancel: ?*const fn (self: [*c]struct__cef_download_item_callback_t) callconv(.c) void = null,
    pause: ?*const fn (self: [*c]struct__cef_download_item_callback_t) callconv(.c) void = null,
    @"resume": ?*const fn (self: [*c]struct__cef_download_item_callback_t) callconv(.c) void = null,
};

pub const struct__cef_download_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    can_download: ?*const fn (self: [*c]struct__cef_download_handler_t, browser: [*c]struct__cef_browser_t, url: [*c]const cef_string_t, request_method: [*c]const cef_string_t) callconv(.c) c_int = null,
    on_before_download: ?*const fn (self: [*c]struct__cef_download_handler_t, browser: [*c]struct__cef_browser_t, download_item: [*c]struct__cef_download_item_t, suggested_name: [*c]const cef_string_t, callback: [*c]struct__cef_before_download_callback_t) callconv(.c) c_int = null,
    on_download_updated: ?*const fn (self: [*c]struct__cef_download_handler_t, browser: [*c]struct__cef_browser_t, download_item: [*c]struct__cef_download_item_t, callback: [*c]struct__cef_download_item_callback_t) callconv(.c) void = null,
};

pub const struct__cef_stream_writer_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    write: ?*const fn (self: [*c]struct__cef_stream_writer_t, ptr: ?*const anyopaque, size: usize, n: usize) callconv(.c) usize = null,
    seek: ?*const fn (self: [*c]struct__cef_stream_writer_t, offset: i64, whence: c_int) callconv(.c) c_int = null,
    tell: ?*const fn (self: [*c]struct__cef_stream_writer_t) callconv(.c) i64 = null,
    flush: ?*const fn (self: [*c]struct__cef_stream_writer_t) callconv(.c) c_int = null,
    may_block: ?*const fn (self: [*c]struct__cef_stream_writer_t) callconv(.c) c_int = null,
};

pub const struct__cef_image_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_empty: ?*const fn (self: [*c]struct__cef_image_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_image_t, that: [*c]struct__cef_image_t) callconv(.c) c_int = null,
    add_bitmap: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, pixel_width: c_int, pixel_height: c_int, color_type: cef_color_type_t, alpha_type: cef_alpha_type_t, pixel_data: ?*const anyopaque, pixel_data_size: usize) callconv(.c) c_int = null,
    add_png: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, png_data: ?*const anyopaque, png_data_size: usize) callconv(.c) c_int = null,
    add_jpeg: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, jpeg_data: ?*const anyopaque, jpeg_data_size: usize) callconv(.c) c_int = null,
    get_width: ?*const fn (self: [*c]struct__cef_image_t) callconv(.c) usize = null,
    get_height: ?*const fn (self: [*c]struct__cef_image_t) callconv(.c) usize = null,
    has_representation: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32) callconv(.c) c_int = null,
    remove_representation: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32) callconv(.c) c_int = null,
    get_representation_info: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, actual_scale_factor: [*c]f32, pixel_width: [*c]c_int, pixel_height: [*c]c_int) callconv(.c) c_int = null,
    get_as_bitmap: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, color_type: cef_color_type_t, alpha_type: cef_alpha_type_t, pixel_width: [*c]c_int, pixel_height: [*c]c_int) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_as_png: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, with_transparency: c_int, pixel_width: [*c]c_int, pixel_height: [*c]c_int) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_as_jpeg: ?*const fn (self: [*c]struct__cef_image_t, scale_factor: f32, quality: c_int, pixel_width: [*c]c_int, pixel_height: [*c]c_int) callconv(.c) [*c]struct__cef_binary_value_t = null,
};

pub const struct__cef_drag_data_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    clone: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) [*c]struct__cef_drag_data_t = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) c_int = null,
    is_link: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) c_int = null,
    is_fragment: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) c_int = null,
    is_file: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) c_int = null,
    get_link_url: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_link_title: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_link_metadata: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_fragment_text: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_fragment_html: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_fragment_base_url: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_file_name: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_string_userfree_t = null,
    get_file_contents: ?*const fn (self: [*c]struct__cef_drag_data_t, writer: [*c]struct__cef_stream_writer_t) callconv(.c) usize = null,
    get_file_names: ?*const fn (self: [*c]struct__cef_drag_data_t, names: cef_string_list_t) callconv(.c) c_int = null,
    get_file_paths: ?*const fn (self: [*c]struct__cef_drag_data_t, paths: cef_string_list_t) callconv(.c) c_int = null,
    set_link_url: ?*const fn (self: [*c]struct__cef_drag_data_t, url: [*c]const cef_string_t) callconv(.c) void = null,
    set_link_title: ?*const fn (self: [*c]struct__cef_drag_data_t, title: [*c]const cef_string_t) callconv(.c) void = null,
    set_link_metadata: ?*const fn (self: [*c]struct__cef_drag_data_t, data: [*c]const cef_string_t) callconv(.c) void = null,
    set_fragment_text: ?*const fn (self: [*c]struct__cef_drag_data_t, text: [*c]const cef_string_t) callconv(.c) void = null,
    set_fragment_html: ?*const fn (self: [*c]struct__cef_drag_data_t, html: [*c]const cef_string_t) callconv(.c) void = null,
    set_fragment_base_url: ?*const fn (self: [*c]struct__cef_drag_data_t, base_url: [*c]const cef_string_t) callconv(.c) void = null,
    reset_file_contents: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) void = null,
    add_file: ?*const fn (self: [*c]struct__cef_drag_data_t, path: [*c]const cef_string_t, display_name: [*c]const cef_string_t) callconv(.c) void = null,
    clear_filenames: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) void = null,
    get_image: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) [*c]struct__cef_image_t = null,
    get_image_hotspot: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) cef_point_t = null,
    has_image: ?*const fn (self: [*c]struct__cef_drag_data_t) callconv(.c) c_int = null,
};

pub const struct__cef_drag_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_drag_enter: ?*const fn (self: [*c]struct__cef_drag_handler_t, browser: [*c]struct__cef_browser_t, dragData: [*c]struct__cef_drag_data_t, mask: cef_drag_operations_mask_t) callconv(.c) c_int = null,
    on_draggable_regions_changed: ?*const fn (self: [*c]struct__cef_drag_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, regionsCount: usize, regions: [*c]const cef_draggable_region_t) callconv(.c) void = null,
};

pub const struct__cef_find_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_find_result: ?*const fn (self: [*c]struct__cef_find_handler_t, browser: [*c]struct__cef_browser_t, identifier: c_int, count: c_int, selectionRect: [*c]const cef_rect_t, activeMatchOrdinal: c_int, finalUpdate: c_int) callconv(.c) void = null,
};

pub const struct__cef_focus_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_take_focus: ?*const fn (self: [*c]struct__cef_focus_handler_t, browser: [*c]struct__cef_browser_t, next: c_int) callconv(.c) void = null,
    on_set_focus: ?*const fn (self: [*c]struct__cef_focus_handler_t, browser: [*c]struct__cef_browser_t, source: cef_focus_source_t) callconv(.c) c_int = null,
    on_got_focus: ?*const fn (self: [*c]struct__cef_focus_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
};

pub const struct__cef_frame_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_frame_created: ?*const fn (self: [*c]struct__cef_frame_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t) callconv(.c) void = null,
    on_frame_destroyed: ?*const fn (self: [*c]struct__cef_frame_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t) callconv(.c) void = null,
    on_frame_attached: ?*const fn (self: [*c]struct__cef_frame_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, reattached: c_int) callconv(.c) void = null,
    on_frame_detached: ?*const fn (self: [*c]struct__cef_frame_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t) callconv(.c) void = null,
    on_main_frame_changed: ?*const fn (self: [*c]struct__cef_frame_handler_t, browser: [*c]struct__cef_browser_t, old_frame: [*c]struct__cef_frame_t, new_frame: [*c]struct__cef_frame_t) callconv(.c) void = null,
};

pub const struct__cef_media_access_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_media_access_callback_t, allowed_permissions: u32) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_media_access_callback_t) callconv(.c) void = null,
};

pub const struct__cef_permission_prompt_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_permission_prompt_callback_t, result: cef_permission_request_result_t) callconv(.c) void = null,
};

pub const struct__cef_permission_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_request_media_access_permission: ?*const fn (self: [*c]struct__cef_permission_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, requesting_origin: [*c]const cef_string_t, requested_permissions: u32, callback: [*c]struct__cef_media_access_callback_t) callconv(.c) c_int = null,
    on_show_permission_prompt: ?*const fn (self: [*c]struct__cef_permission_handler_t, browser: [*c]struct__cef_browser_t, prompt_id: u64, requesting_origin: [*c]const cef_string_t, requested_permissions: u32, callback: [*c]struct__cef_permission_prompt_callback_t) callconv(.c) c_int = null,
    on_dismiss_permission_prompt: ?*const fn (self: [*c]struct__cef_permission_handler_t, browser: [*c]struct__cef_browser_t, prompt_id: u64, result: cef_permission_request_result_t) callconv(.c) void = null,
};

pub const struct__cef_jsdialog_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_jsdialog_callback_t, success: c_int, user_input: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const struct__cef_jsdialog_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_jsdialog: ?*const fn (self: [*c]struct__cef_jsdialog_handler_t, browser: [*c]struct__cef_browser_t, origin_url: [*c]const cef_string_t, dialog_type: cef_jsdialog_type_t, message_text: [*c]const cef_string_t, default_prompt_text: [*c]const cef_string_t, callback: [*c]struct__cef_jsdialog_callback_t, suppress_message: [*c]c_int) callconv(.c) c_int = null,
    on_before_unload_dialog: ?*const fn (self: [*c]struct__cef_jsdialog_handler_t, browser: [*c]struct__cef_browser_t, message_text: [*c]const cef_string_t, is_reload: c_int, callback: [*c]struct__cef_jsdialog_callback_t) callconv(.c) c_int = null,
    on_reset_dialog_state: ?*const fn (self: [*c]struct__cef_jsdialog_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    on_dialog_closed: ?*const fn (self: [*c]struct__cef_jsdialog_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
};

pub const struct__cef_keyboard_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_pre_key_event: ?*const fn (self: [*c]struct__cef_keyboard_handler_t, browser: [*c]struct__cef_browser_t, event: [*c]const cef_key_event_t, os_event: cef_event_handle_t, is_keyboard_shortcut: [*c]c_int) callconv(.c) c_int = null,
    on_key_event: ?*const fn (self: [*c]struct__cef_keyboard_handler_t, browser: [*c]struct__cef_browser_t, event: [*c]const cef_key_event_t, os_event: cef_event_handle_t) callconv(.c) c_int = null,
};

pub const struct__cef_life_span_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_before_popup: ?*const fn (self: [*c]struct__cef_life_span_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, popup_id: c_int, target_url: [*c]const cef_string_t, target_frame_name: [*c]const cef_string_t, target_disposition: cef_window_open_disposition_t, user_gesture: c_int, popupFeatures: [*c]const cef_popup_features_t, windowInfo: [*c]struct__cef_window_info_t, client: [*c][*c]struct__cef_client_t, settings: [*c]struct__cef_browser_settings_t, extra_info: [*c][*c]struct__cef_dictionary_value_t, no_javascript_access: [*c]c_int) callconv(.c) c_int = null,
    on_before_popup_aborted: ?*const fn (self: [*c]struct__cef_life_span_handler_t, browser: [*c]struct__cef_browser_t, popup_id: c_int) callconv(.c) void = null,
    on_before_dev_tools_popup: ?*const fn (self: [*c]struct__cef_life_span_handler_t, browser: [*c]struct__cef_browser_t, windowInfo: [*c]struct__cef_window_info_t, client: [*c][*c]struct__cef_client_t, settings: [*c]struct__cef_browser_settings_t, extra_info: [*c][*c]struct__cef_dictionary_value_t, use_default_window: [*c]c_int) callconv(.c) void = null,
    on_after_created: ?*const fn (self: [*c]struct__cef_life_span_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    do_close: ?*const fn (self: [*c]struct__cef_life_span_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    on_before_close: ?*const fn (self: [*c]struct__cef_life_span_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
};

pub const struct__cef_load_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_loading_state_change: ?*const fn (self: [*c]struct__cef_load_handler_t, browser: [*c]struct__cef_browser_t, isLoading: c_int, canGoBack: c_int, canGoForward: c_int) callconv(.c) void = null,
    on_load_start: ?*const fn (self: [*c]struct__cef_load_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, transition_type: cef_transition_type_t) callconv(.c) void = null,
    on_load_end: ?*const fn (self: [*c]struct__cef_load_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, httpStatusCode: c_int) callconv(.c) void = null,
    on_load_error: ?*const fn (self: [*c]struct__cef_load_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, errorCode: cef_errorcode_t, errorText: [*c]const cef_string_t, failedUrl: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const struct__cef_print_settings_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    set_orientation: ?*const fn (self: [*c]struct__cef_print_settings_t, landscape: c_int) callconv(.c) void = null,
    is_landscape: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    set_printer_printable_area: ?*const fn (self: [*c]struct__cef_print_settings_t, physical_size_device_units: [*c]const cef_size_t, printable_area_device_units: [*c]const cef_rect_t, landscape_needs_flip: c_int) callconv(.c) void = null,
    set_device_name: ?*const fn (self: [*c]struct__cef_print_settings_t, name: [*c]const cef_string_t) callconv(.c) void = null,
    get_device_name: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) cef_string_userfree_t = null,
    set_dpi: ?*const fn (self: [*c]struct__cef_print_settings_t, dpi: c_int) callconv(.c) void = null,
    get_dpi: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    set_page_ranges: ?*const fn (self: [*c]struct__cef_print_settings_t, rangesCount: usize, ranges: [*c]const cef_range_t) callconv(.c) void = null,
    get_page_ranges_count: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) usize = null,
    get_page_ranges: ?*const fn (self: [*c]struct__cef_print_settings_t, rangesCount: [*c]usize, ranges: [*c]cef_range_t) callconv(.c) void = null,
    set_selection_only: ?*const fn (self: [*c]struct__cef_print_settings_t, selection_only: c_int) callconv(.c) void = null,
    is_selection_only: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    set_collate: ?*const fn (self: [*c]struct__cef_print_settings_t, collate: c_int) callconv(.c) void = null,
    will_collate: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    set_color_model: ?*const fn (self: [*c]struct__cef_print_settings_t, model: cef_color_model_t) callconv(.c) void = null,
    get_color_model: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) cef_color_model_t = null,
    set_copies: ?*const fn (self: [*c]struct__cef_print_settings_t, copies: c_int) callconv(.c) void = null,
    get_copies: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) c_int = null,
    set_duplex_mode: ?*const fn (self: [*c]struct__cef_print_settings_t, mode: cef_duplex_mode_t) callconv(.c) void = null,
    get_duplex_mode: ?*const fn (self: [*c]struct__cef_print_settings_t) callconv(.c) cef_duplex_mode_t = null,
};

pub const struct__cef_print_dialog_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_print_dialog_callback_t, settings: [*c]struct__cef_print_settings_t) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_print_dialog_callback_t) callconv(.c) void = null,
};

pub const struct__cef_print_job_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_print_job_callback_t) callconv(.c) void = null,
};

pub const struct__cef_print_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_print_start: ?*const fn (self: [*c]struct__cef_print_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    on_print_settings: ?*const fn (self: [*c]struct__cef_print_handler_t, browser: [*c]struct__cef_browser_t, settings: [*c]struct__cef_print_settings_t, get_defaults: c_int) callconv(.c) void = null,
    on_print_dialog: ?*const fn (self: [*c]struct__cef_print_handler_t, browser: [*c]struct__cef_browser_t, has_selection: c_int, callback: [*c]struct__cef_print_dialog_callback_t) callconv(.c) c_int = null,
    on_print_job: ?*const fn (self: [*c]struct__cef_print_handler_t, browser: [*c]struct__cef_browser_t, document_name: [*c]const cef_string_t, pdf_file_path: [*c]const cef_string_t, callback: [*c]struct__cef_print_job_callback_t) callconv(.c) c_int = null,
    on_print_reset: ?*const fn (self: [*c]struct__cef_print_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    get_pdf_paper_size: ?*const fn (self: [*c]struct__cef_print_handler_t, browser: [*c]struct__cef_browser_t, device_units_per_inch: c_int) callconv(.c) cef_size_t = null,
};

pub const struct__cef_accessibility_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_accessibility_tree_change: ?*const fn (self: [*c]struct__cef_accessibility_handler_t, value: [*c]struct__cef_value_t) callconv(.c) void = null,
    on_accessibility_location_change: ?*const fn (self: [*c]struct__cef_accessibility_handler_t, value: [*c]struct__cef_value_t) callconv(.c) void = null,
};

pub const struct__cef_render_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_accessibility_handler: ?*const fn (self: [*c]struct__cef_render_handler_t) callconv(.c) [*c]struct__cef_accessibility_handler_t = null,
    get_root_screen_rect: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, rect: [*c]cef_rect_t) callconv(.c) c_int = null,
    get_view_rect: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, rect: [*c]cef_rect_t) callconv(.c) void = null,
    get_screen_point: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, viewX: c_int, viewY: c_int, screenX: [*c]c_int, screenY: [*c]c_int) callconv(.c) c_int = null,
    get_screen_info: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, screen_info: [*c]cef_screen_info_t) callconv(.c) c_int = null,
    on_popup_show: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, show: c_int) callconv(.c) void = null,
    on_popup_size: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, rect: [*c]const cef_rect_t) callconv(.c) void = null,
    on_paint: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, @"type": cef_paint_element_type_t, dirtyRectsCount: usize, dirtyRects: [*c]const cef_rect_t, buffer: ?*const anyopaque, width: c_int, height: c_int) callconv(.c) void = null,
    on_accelerated_paint: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, @"type": cef_paint_element_type_t, dirtyRectsCount: usize, dirtyRects: [*c]const cef_rect_t, info: [*c]const cef_accelerated_paint_info_t) callconv(.c) void = null,
    get_touch_handle_size: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, orientation: cef_horizontal_alignment_t, size: [*c]cef_size_t) callconv(.c) void = null,
    on_touch_handle_state_changed: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, state: [*c]const cef_touch_handle_state_t) callconv(.c) void = null,
    start_dragging: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, drag_data: [*c]struct__cef_drag_data_t, allowed_ops: cef_drag_operations_mask_t, x: c_int, y: c_int) callconv(.c) c_int = null,
    update_drag_cursor: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, operation: cef_drag_operations_mask_t) callconv(.c) void = null,
    on_scroll_offset_changed: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, x: f64, y: f64) callconv(.c) void = null,
    on_ime_composition_range_changed: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, selected_range: [*c]const cef_range_t, character_boundsCount: usize, character_bounds: [*c]const cef_rect_t) callconv(.c) void = null,
    on_text_selection_changed: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, selected_text: [*c]const cef_string_t, selected_range: [*c]const cef_range_t) callconv(.c) void = null,
    on_virtual_keyboard_requested: ?*const fn (self: [*c]struct__cef_render_handler_t, browser: [*c]struct__cef_browser_t, input_mode: cef_text_input_mode_t) callconv(.c) void = null,
};

pub const struct__cef_response_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_read_only: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) c_int = null,
    get_error: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) cef_errorcode_t = null,
    set_error: ?*const fn (self: [*c]struct__cef_response_t, @"error": cef_errorcode_t) callconv(.c) void = null,
    get_status: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) c_int = null,
    set_status: ?*const fn (self: [*c]struct__cef_response_t, status: c_int) callconv(.c) void = null,
    get_status_text: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) cef_string_userfree_t = null,
    set_status_text: ?*const fn (self: [*c]struct__cef_response_t, statusText: [*c]const cef_string_t) callconv(.c) void = null,
    get_mime_type: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) cef_string_userfree_t = null,
    set_mime_type: ?*const fn (self: [*c]struct__cef_response_t, mimeType: [*c]const cef_string_t) callconv(.c) void = null,
    get_charset: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) cef_string_userfree_t = null,
    set_charset: ?*const fn (self: [*c]struct__cef_response_t, charset: [*c]const cef_string_t) callconv(.c) void = null,
    get_header_by_name: ?*const fn (self: [*c]struct__cef_response_t, name: [*c]const cef_string_t) callconv(.c) cef_string_userfree_t = null,
    set_header_by_name: ?*const fn (self: [*c]struct__cef_response_t, name: [*c]const cef_string_t, value: [*c]const cef_string_t, overwrite: c_int) callconv(.c) void = null,
    get_header_map: ?*const fn (self: [*c]struct__cef_response_t, headerMap: cef_string_multimap_t) callconv(.c) void = null,
    set_header_map: ?*const fn (self: [*c]struct__cef_response_t, headerMap: cef_string_multimap_t) callconv(.c) void = null,
    get_url: ?*const fn (self: [*c]struct__cef_response_t) callconv(.c) cef_string_userfree_t = null,
    set_url: ?*const fn (self: [*c]struct__cef_response_t, url: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const struct__cef_cookie_access_filter_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    can_send_cookie: ?*const fn (self: [*c]struct__cef_cookie_access_filter_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, cookie: [*c]const struct__cef_cookie_t) callconv(.c) c_int = null,
    can_save_cookie: ?*const fn (self: [*c]struct__cef_cookie_access_filter_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, response: [*c]struct__cef_response_t, cookie: [*c]const struct__cef_cookie_t) callconv(.c) c_int = null,
};

pub const struct__cef_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_callback_t) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_callback_t) callconv(.c) void = null,
};

pub const struct__cef_resource_skip_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_resource_skip_callback_t, bytes_skipped: i64) callconv(.c) void = null,
};

pub const struct__cef_resource_read_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_resource_read_callback_t, bytes_read: c_int) callconv(.c) void = null,
};

pub const struct__cef_resource_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    open: ?*const fn (self: [*c]struct__cef_resource_handler_t, request: [*c]struct__cef_request_t, handle_request: [*c]c_int, callback: [*c]struct__cef_callback_t) callconv(.c) c_int = null,
    process_request: ?*const fn (self: [*c]struct__cef_resource_handler_t, request: [*c]struct__cef_request_t, callback: [*c]struct__cef_callback_t) callconv(.c) c_int = null,
    get_response_headers: ?*const fn (self: [*c]struct__cef_resource_handler_t, response: [*c]struct__cef_response_t, response_length: [*c]i64, redirectUrl: [*c]cef_string_t) callconv(.c) void = null,
    skip: ?*const fn (self: [*c]struct__cef_resource_handler_t, bytes_to_skip: i64, bytes_skipped: [*c]i64, callback: [*c]struct__cef_resource_skip_callback_t) callconv(.c) c_int = null,
    read: ?*const fn (self: [*c]struct__cef_resource_handler_t, data_out: ?*anyopaque, bytes_to_read: c_int, bytes_read: [*c]c_int, callback: [*c]struct__cef_resource_read_callback_t) callconv(.c) c_int = null,
    read_response: ?*const fn (self: [*c]struct__cef_resource_handler_t, data_out: ?*anyopaque, bytes_to_read: c_int, bytes_read: [*c]c_int, callback: [*c]struct__cef_callback_t) callconv(.c) c_int = null,
    cancel: ?*const fn (self: [*c]struct__cef_resource_handler_t) callconv(.c) void = null,
};

pub const struct__cef_response_filter_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    init_filter: ?*const fn (self: [*c]struct__cef_response_filter_t) callconv(.c) c_int = null,
    filter: ?*const fn (self: [*c]struct__cef_response_filter_t, data_in: ?*anyopaque, data_in_size: usize, data_in_read: [*c]usize, data_out: ?*anyopaque, data_out_size: usize, data_out_written: [*c]usize) callconv(.c) cef_response_filter_status_t = null,
};

pub const struct__cef_resource_request_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_cookie_access_filter: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t) callconv(.c) [*c]struct__cef_cookie_access_filter_t = null,
    on_before_resource_load: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, callback: [*c]struct__cef_callback_t) callconv(.c) cef_return_value_t = null,
    get_resource_handler: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t) callconv(.c) [*c]struct__cef_resource_handler_t = null,
    on_resource_redirect: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, response: [*c]struct__cef_response_t, new_url: [*c]cef_string_t) callconv(.c) void = null,
    on_resource_response: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, response: [*c]struct__cef_response_t) callconv(.c) c_int = null,
    get_resource_response_filter: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, response: [*c]struct__cef_response_t) callconv(.c) [*c]struct__cef_response_filter_t = null,
    on_resource_load_complete: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, response: [*c]struct__cef_response_t, status: cef_urlrequest_status_t, received_content_length: i64) callconv(.c) void = null,
    on_protocol_execution: ?*const fn (self: [*c]struct__cef_resource_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, allow_os_execution: [*c]c_int) callconv(.c) void = null,
};

pub const struct__cef_auth_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    cont: ?*const fn (self: [*c]struct__cef_auth_callback_t, username: [*c]const cef_string_t, password: [*c]const cef_string_t) callconv(.c) void = null,
    cancel: ?*const fn (self: [*c]struct__cef_auth_callback_t) callconv(.c) void = null,
};

pub const struct__cef_x509_cert_principal_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_display_name: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t) callconv(.c) cef_string_userfree_t = null,
    get_common_name: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t) callconv(.c) cef_string_userfree_t = null,
    get_locality_name: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t) callconv(.c) cef_string_userfree_t = null,
    get_state_or_province_name: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t) callconv(.c) cef_string_userfree_t = null,
    get_country_name: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t) callconv(.c) cef_string_userfree_t = null,
    get_organization_names: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t, names: cef_string_list_t) callconv(.c) void = null,
    get_organization_unit_names: ?*const fn (self: [*c]struct__cef_x509_cert_principal_t, names: cef_string_list_t) callconv(.c) void = null,
};

pub const struct__cef_x509_certificate_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_subject: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) [*c]struct__cef_x509_cert_principal_t = null,
    get_issuer: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) [*c]struct__cef_x509_cert_principal_t = null,
    get_serial_number: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_valid_start: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) cef_basetime_t = null,
    get_valid_expiry: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) cef_basetime_t = null,
    get_derencoded: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_pemencoded: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) [*c]struct__cef_binary_value_t = null,
    get_issuer_chain_size: ?*const fn (self: [*c]struct__cef_x509_certificate_t) callconv(.c) usize = null,
    get_derencoded_issuer_chain: ?*const fn (self: [*c]struct__cef_x509_certificate_t, chainCount: [*c]usize, chain: [*c][*c]struct__cef_binary_value_t) callconv(.c) void = null,
    get_pemencoded_issuer_chain: ?*const fn (self: [*c]struct__cef_x509_certificate_t, chainCount: [*c]usize, chain: [*c][*c]struct__cef_binary_value_t) callconv(.c) void = null,
};

pub const struct__cef_sslinfo_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_cert_status: ?*const fn (self: [*c]struct__cef_sslinfo_t) callconv(.c) cef_cert_status_t = null,
    get_x509_certificate: ?*const fn (self: [*c]struct__cef_sslinfo_t) callconv(.c) [*c]struct__cef_x509_certificate_t = null,
};

pub const struct__cef_select_client_certificate_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    select: ?*const fn (self: [*c]struct__cef_select_client_certificate_callback_t, cert: [*c]struct__cef_x509_certificate_t) callconv(.c) void = null,
};

pub const struct__cef_unresponsive_process_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    wait: ?*const fn (self: [*c]struct__cef_unresponsive_process_callback_t) callconv(.c) void = null,
    terminate: ?*const fn (self: [*c]struct__cef_unresponsive_process_callback_t) callconv(.c) void = null,
};

pub const struct__cef_request_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_before_browse: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, user_gesture: c_int, is_redirect: c_int) callconv(.c) c_int = null,
    on_open_urlfrom_tab: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, target_url: [*c]const cef_string_t, target_disposition: cef_window_open_disposition_t, user_gesture: c_int) callconv(.c) c_int = null,
    get_resource_request_handler: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, is_navigation: c_int, is_download: c_int, request_initiator: [*c]const cef_string_t, disable_default_handling: [*c]c_int) callconv(.c) [*c]struct__cef_resource_request_handler_t = null,
    get_auth_credentials: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, origin_url: [*c]const cef_string_t, isProxy: c_int, host: [*c]const cef_string_t, port: c_int, realm: [*c]const cef_string_t, scheme: [*c]const cef_string_t, callback: [*c]struct__cef_auth_callback_t) callconv(.c) c_int = null,
    on_certificate_error: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, cert_error: cef_errorcode_t, request_url: [*c]const cef_string_t, ssl_info: [*c]struct__cef_sslinfo_t, callback: [*c]struct__cef_callback_t) callconv(.c) c_int = null,
    on_select_client_certificate: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, isProxy: c_int, host: [*c]const cef_string_t, port: c_int, certificatesCount: usize, certificates: [*c]const [*c]struct__cef_x509_certificate_t, callback: [*c]struct__cef_select_client_certificate_callback_t) callconv(.c) c_int = null,
    on_render_view_ready: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    on_render_process_unresponsive: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, callback: [*c]struct__cef_unresponsive_process_callback_t) callconv(.c) c_int = null,
    on_render_process_responsive: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    on_render_process_terminated: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t, status: cef_termination_status_t, error_code: c_int, error_string: [*c]const cef_string_t) callconv(.c) void = null,
    on_document_available_in_main_frame: ?*const fn (self: [*c]struct__cef_request_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
};

pub const struct__cef_client_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_audio_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_audio_handler_t = null,
    get_command_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_command_handler_t = null,
    get_context_menu_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_context_menu_handler_t = null,
    get_dialog_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_dialog_handler_t = null,
    get_display_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_display_handler_t = null,
    get_download_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_download_handler_t = null,
    get_drag_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_drag_handler_t = null,
    get_find_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_find_handler_t = null,
    get_focus_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_focus_handler_t = null,
    get_frame_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_frame_handler_t = null,
    get_permission_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_permission_handler_t = null,
    get_jsdialog_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_jsdialog_handler_t = null,
    get_keyboard_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_keyboard_handler_t = null,
    get_life_span_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_life_span_handler_t = null,
    get_load_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_load_handler_t = null,
    get_print_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_print_handler_t = null,
    get_render_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_render_handler_t = null,
    get_request_handler: ?*const fn (self: [*c]struct__cef_client_t) callconv(.c) [*c]struct__cef_request_handler_t = null,
    on_process_message_received: ?*const fn (self: [*c]struct__cef_client_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, source_process: cef_process_id_t, message: [*c]struct__cef_process_message_t) callconv(.c) c_int = null,
};

pub const struct__cef_preference_observer_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_preference_changed: ?*const fn (self: [*c]struct__cef_preference_observer_t, name: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const struct__cef_registration_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
};

pub const struct__cef_preference_manager_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    has_preference: ?*const fn (self: [*c]struct__cef_preference_manager_t, name: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_preference: ?*const fn (self: [*c]struct__cef_preference_manager_t, name: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_value_t = null,
    get_all_preferences: ?*const fn (self: [*c]struct__cef_preference_manager_t, include_defaults: c_int) callconv(.c) [*c]struct__cef_dictionary_value_t = null,
    can_set_preference: ?*const fn (self: [*c]struct__cef_preference_manager_t, name: [*c]const cef_string_t) callconv(.c) c_int = null,
    set_preference: ?*const fn (self: [*c]struct__cef_preference_manager_t, name: [*c]const cef_string_t, value: [*c]struct__cef_value_t, @"error": [*c]cef_string_t) callconv(.c) c_int = null,
    add_preference_observer: ?*const fn (self: [*c]struct__cef_preference_manager_t, name: [*c]const cef_string_t, observer: [*c]struct__cef_preference_observer_t) callconv(.c) [*c]struct__cef_registration_t = null,
};

pub const cef_preference_manager_t = struct__cef_preference_manager_t;

pub const struct__cef_request_context_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_request_context_initialized: ?*const fn (self: [*c]struct__cef_request_context_handler_t, request_context: [*c]struct__cef_request_context_t) callconv(.c) void = null,
    get_resource_request_handler: ?*const fn (self: [*c]struct__cef_request_context_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, request: [*c]struct__cef_request_t, is_navigation: c_int, is_download: c_int, request_initiator: [*c]const cef_string_t, disable_default_handling: [*c]c_int) callconv(.c) [*c]struct__cef_resource_request_handler_t = null,
};

pub const struct__cef_completion_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_complete: ?*const fn (self: [*c]struct__cef_completion_callback_t) callconv(.c) void = null,
};

pub const struct__cef_cookie_visitor_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    visit: ?*const fn (self: [*c]struct__cef_cookie_visitor_t, cookie: [*c]const struct__cef_cookie_t, count: c_int, total: c_int, deleteCookie: [*c]c_int) callconv(.c) c_int = null,
};

pub const struct__cef_set_cookie_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_complete: ?*const fn (self: [*c]struct__cef_set_cookie_callback_t, success: c_int) callconv(.c) void = null,
};

pub const struct__cef_delete_cookies_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_complete: ?*const fn (self: [*c]struct__cef_delete_cookies_callback_t, num_deleted: c_int) callconv(.c) void = null,
};

pub const struct__cef_cookie_manager_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    visit_all_cookies: ?*const fn (self: [*c]struct__cef_cookie_manager_t, visitor: [*c]struct__cef_cookie_visitor_t) callconv(.c) c_int = null,
    visit_url_cookies: ?*const fn (self: [*c]struct__cef_cookie_manager_t, url: [*c]const cef_string_t, includeHttpOnly: c_int, visitor: [*c]struct__cef_cookie_visitor_t) callconv(.c) c_int = null,
    set_cookie: ?*const fn (self: [*c]struct__cef_cookie_manager_t, url: [*c]const cef_string_t, cookie: [*c]const struct__cef_cookie_t, callback: [*c]struct__cef_set_cookie_callback_t) callconv(.c) c_int = null,
    delete_cookies: ?*const fn (self: [*c]struct__cef_cookie_manager_t, url: [*c]const cef_string_t, cookie_name: [*c]const cef_string_t, callback: [*c]struct__cef_delete_cookies_callback_t) callconv(.c) c_int = null,
    flush_store: ?*const fn (self: [*c]struct__cef_cookie_manager_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) c_int = null,
};

pub const struct__cef_scheme_handler_factory_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    create: ?*const fn (self: [*c]struct__cef_scheme_handler_factory_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, scheme_name: [*c]const cef_string_t, request: [*c]struct__cef_request_t) callconv(.c) [*c]struct__cef_resource_handler_t = null,
};

pub const struct__cef_resolve_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_resolve_completed: ?*const fn (self: [*c]struct__cef_resolve_callback_t, result: cef_errorcode_t, resolved_ips: cef_string_list_t) callconv(.c) void = null,
};

pub const struct__cef_media_sink_device_info_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_media_sink_device_info: ?*const fn (self: [*c]struct__cef_media_sink_device_info_callback_t, device_info: [*c]const struct__cef_media_sink_device_info_t) callconv(.c) void = null,
};

pub const struct__cef_media_source_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_id: ?*const fn (self: [*c]struct__cef_media_source_t) callconv(.c) cef_string_userfree_t = null,
    is_cast_source: ?*const fn (self: [*c]struct__cef_media_source_t) callconv(.c) c_int = null,
    is_dial_source: ?*const fn (self: [*c]struct__cef_media_source_t) callconv(.c) c_int = null,
};

pub const struct__cef_media_sink_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_id: ?*const fn (self: [*c]struct__cef_media_sink_t) callconv(.c) cef_string_userfree_t = null,
    get_name: ?*const fn (self: [*c]struct__cef_media_sink_t) callconv(.c) cef_string_userfree_t = null,
    get_icon_type: ?*const fn (self: [*c]struct__cef_media_sink_t) callconv(.c) cef_media_sink_icon_type_t = null,
    get_device_info: ?*const fn (self: [*c]struct__cef_media_sink_t, callback: [*c]struct__cef_media_sink_device_info_callback_t) callconv(.c) void = null,
    is_cast_sink: ?*const fn (self: [*c]struct__cef_media_sink_t) callconv(.c) c_int = null,
    is_dial_sink: ?*const fn (self: [*c]struct__cef_media_sink_t) callconv(.c) c_int = null,
    is_compatible_with: ?*const fn (self: [*c]struct__cef_media_sink_t, source: [*c]struct__cef_media_source_t) callconv(.c) c_int = null,
};

pub const struct__cef_media_route_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_id: ?*const fn (self: [*c]struct__cef_media_route_t) callconv(.c) cef_string_userfree_t = null,
    get_source: ?*const fn (self: [*c]struct__cef_media_route_t) callconv(.c) [*c]struct__cef_media_source_t = null,
    get_sink: ?*const fn (self: [*c]struct__cef_media_route_t) callconv(.c) [*c]struct__cef_media_sink_t = null,
    send_route_message: ?*const fn (self: [*c]struct__cef_media_route_t, message: ?*const anyopaque, message_size: usize) callconv(.c) void = null,
    terminate: ?*const fn (self: [*c]struct__cef_media_route_t) callconv(.c) void = null,
};

pub const struct__cef_media_observer_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_sinks: ?*const fn (self: [*c]struct__cef_media_observer_t, sinksCount: usize, sinks: [*c]const [*c]struct__cef_media_sink_t) callconv(.c) void = null,
    on_routes: ?*const fn (self: [*c]struct__cef_media_observer_t, routesCount: usize, routes: [*c]const [*c]struct__cef_media_route_t) callconv(.c) void = null,
    on_route_state_changed: ?*const fn (self: [*c]struct__cef_media_observer_t, route: [*c]struct__cef_media_route_t, state: cef_media_route_connection_state_t) callconv(.c) void = null,
    on_route_message_received: ?*const fn (self: [*c]struct__cef_media_observer_t, route: [*c]struct__cef_media_route_t, message: ?*const anyopaque, message_size: usize) callconv(.c) void = null,
};

pub const struct__cef_media_route_create_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_media_route_create_finished: ?*const fn (self: [*c]struct__cef_media_route_create_callback_t, result: cef_media_route_create_result_t, @"error": [*c]const cef_string_t, route: [*c]struct__cef_media_route_t) callconv(.c) void = null,
};

pub const struct__cef_media_router_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    add_observer: ?*const fn (self: [*c]struct__cef_media_router_t, observer: [*c]struct__cef_media_observer_t) callconv(.c) [*c]struct__cef_registration_t = null,
    get_source: ?*const fn (self: [*c]struct__cef_media_router_t, urn: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_media_source_t = null,
    notify_current_sinks: ?*const fn (self: [*c]struct__cef_media_router_t) callconv(.c) void = null,
    create_route: ?*const fn (self: [*c]struct__cef_media_router_t, source: [*c]struct__cef_media_source_t, sink: [*c]struct__cef_media_sink_t, callback: [*c]struct__cef_media_route_create_callback_t) callconv(.c) void = null,
    notify_current_routes: ?*const fn (self: [*c]struct__cef_media_router_t) callconv(.c) void = null,
};

pub const struct__cef_setting_observer_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_setting_changed: ?*const fn (self: [*c]struct__cef_setting_observer_t, requesting_url: [*c]const cef_string_t, top_level_url: [*c]const cef_string_t, content_type: cef_content_setting_types_t) callconv(.c) void = null,
};

pub const struct__cef_request_context_t = extern struct {
    base: cef_preference_manager_t = @import("std").mem.zeroes(cef_preference_manager_t),
    is_same: ?*const fn (self: [*c]struct__cef_request_context_t, other: [*c]struct__cef_request_context_t) callconv(.c) c_int = null,
    is_sharing_with: ?*const fn (self: [*c]struct__cef_request_context_t, other: [*c]struct__cef_request_context_t) callconv(.c) c_int = null,
    is_global: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) c_int = null,
    get_handler: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) [*c]struct__cef_request_context_handler_t = null,
    get_cache_path: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) cef_string_userfree_t = null,
    get_cookie_manager: ?*const fn (self: [*c]struct__cef_request_context_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) [*c]struct__cef_cookie_manager_t = null,
    register_scheme_handler_factory: ?*const fn (self: [*c]struct__cef_request_context_t, scheme_name: [*c]const cef_string_t, domain_name: [*c]const cef_string_t, factory: [*c]struct__cef_scheme_handler_factory_t) callconv(.c) c_int = null,
    clear_scheme_handler_factories: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) c_int = null,
    clear_certificate_exceptions: ?*const fn (self: [*c]struct__cef_request_context_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) void = null,
    clear_http_auth_credentials: ?*const fn (self: [*c]struct__cef_request_context_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) void = null,
    close_all_connections: ?*const fn (self: [*c]struct__cef_request_context_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) void = null,
    resolve_host: ?*const fn (self: [*c]struct__cef_request_context_t, origin: [*c]const cef_string_t, callback: [*c]struct__cef_resolve_callback_t) callconv(.c) void = null,
    get_media_router: ?*const fn (self: [*c]struct__cef_request_context_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) [*c]struct__cef_media_router_t = null,
    get_website_setting: ?*const fn (self: [*c]struct__cef_request_context_t, requesting_url: [*c]const cef_string_t, top_level_url: [*c]const cef_string_t, content_type: cef_content_setting_types_t) callconv(.c) [*c]struct__cef_value_t = null,
    set_website_setting: ?*const fn (self: [*c]struct__cef_request_context_t, requesting_url: [*c]const cef_string_t, top_level_url: [*c]const cef_string_t, content_type: cef_content_setting_types_t, value: [*c]struct__cef_value_t) callconv(.c) void = null,
    get_content_setting: ?*const fn (self: [*c]struct__cef_request_context_t, requesting_url: [*c]const cef_string_t, top_level_url: [*c]const cef_string_t, content_type: cef_content_setting_types_t) callconv(.c) cef_content_setting_values_t = null,
    set_content_setting: ?*const fn (self: [*c]struct__cef_request_context_t, requesting_url: [*c]const cef_string_t, top_level_url: [*c]const cef_string_t, content_type: cef_content_setting_types_t, value: cef_content_setting_values_t) callconv(.c) void = null,
    set_chrome_color_scheme: ?*const fn (self: [*c]struct__cef_request_context_t, variant: cef_color_variant_t, user_color: cef_color_t) callconv(.c) void = null,
    get_chrome_color_scheme_mode: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) cef_color_variant_t = null,
    get_chrome_color_scheme_color: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) cef_color_t = null,
    get_chrome_color_scheme_variant: ?*const fn (self: [*c]struct__cef_request_context_t) callconv(.c) cef_color_variant_t = null,
    add_setting_observer: ?*const fn (self: [*c]struct__cef_request_context_t, observer: [*c]struct__cef_setting_observer_t) callconv(.c) [*c]struct__cef_registration_t = null,
    clear_http_cache: ?*const fn (self: [*c]struct__cef_request_context_t, callback: [*c]struct__cef_completion_callback_t) callconv(.c) void = null,
};

pub const struct__cef_run_file_dialog_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_file_dialog_dismissed: ?*const fn (self: [*c]struct__cef_run_file_dialog_callback_t, file_paths: cef_string_list_t) callconv(.c) void = null,
};

pub const struct__cef_download_image_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_download_image_finished: ?*const fn (self: [*c]struct__cef_download_image_callback_t, image_url: [*c]const cef_string_t, http_status_code: c_int, image: [*c]struct__cef_image_t) callconv(.c) void = null,
};

pub const struct__cef_pdf_print_callback_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_pdf_print_finished: ?*const fn (self: [*c]struct__cef_pdf_print_callback_t, path: [*c]const cef_string_t, ok: c_int) callconv(.c) void = null,
};

pub const struct__cef_dev_tools_message_observer_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_dev_tools_message: ?*const fn (self: [*c]struct__cef_dev_tools_message_observer_t, browser: [*c]struct__cef_browser_t, message: ?*const anyopaque, message_size: usize) callconv(.c) c_int = null,
    on_dev_tools_method_result: ?*const fn (self: [*c]struct__cef_dev_tools_message_observer_t, browser: [*c]struct__cef_browser_t, message_id: c_int, success: c_int, result: ?*const anyopaque, result_size: usize) callconv(.c) void = null,
    on_dev_tools_event: ?*const fn (self: [*c]struct__cef_dev_tools_message_observer_t, browser: [*c]struct__cef_browser_t, method: [*c]const cef_string_t, params: ?*const anyopaque, params_size: usize) callconv(.c) void = null,
    on_dev_tools_agent_attached: ?*const fn (self: [*c]struct__cef_dev_tools_message_observer_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    on_dev_tools_agent_detached: ?*const fn (self: [*c]struct__cef_dev_tools_message_observer_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
};

pub const struct__cef_sslstatus_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_secure_connection: ?*const fn (self: [*c]struct__cef_sslstatus_t) callconv(.c) c_int = null,
    get_cert_status: ?*const fn (self: [*c]struct__cef_sslstatus_t) callconv(.c) cef_cert_status_t = null,
    get_sslversion: ?*const fn (self: [*c]struct__cef_sslstatus_t) callconv(.c) cef_ssl_version_t = null,
    get_content_status: ?*const fn (self: [*c]struct__cef_sslstatus_t) callconv(.c) cef_ssl_content_status_t = null,
    get_x509_certificate: ?*const fn (self: [*c]struct__cef_sslstatus_t) callconv(.c) [*c]struct__cef_x509_certificate_t = null,
};

pub const struct__cef_navigation_entry_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) c_int = null,
    get_url: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) cef_string_userfree_t = null,
    get_display_url: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) cef_string_userfree_t = null,
    get_original_url: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) cef_string_userfree_t = null,
    get_title: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) cef_string_userfree_t = null,
    get_transition_type: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) cef_transition_type_t = null,
    has_post_data: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) c_int = null,
    get_completion_time: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) cef_basetime_t = null,
    get_http_status_code: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) c_int = null,
    get_sslstatus: ?*const fn (self: [*c]struct__cef_navigation_entry_t) callconv(.c) [*c]struct__cef_sslstatus_t = null,
};

pub const struct__cef_navigation_entry_visitor_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    visit: ?*const fn (self: [*c]struct__cef_navigation_entry_visitor_t, entry: [*c]struct__cef_navigation_entry_t, current: c_int, index: c_int, total: c_int) callconv(.c) c_int = null,
};

pub const struct__cef_browser_host_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_browser: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) [*c]struct__cef_browser_t = null,
    close_browser: ?*const fn (self: [*c]struct__cef_browser_host_t, force_close: c_int) callconv(.c) void = null,
    try_close_browser: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    is_ready_to_be_closed: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    set_focus: ?*const fn (self: [*c]struct__cef_browser_host_t, focus: c_int) callconv(.c) void = null,
    get_window_handle: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) cef_window_handle_t = null,
    get_opener_window_handle: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) cef_window_handle_t = null,
    get_opener_identifier: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    has_view: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    get_client: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) [*c]struct__cef_client_t = null,
    get_request_context: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) [*c]struct__cef_request_context_t = null,
    can_zoom: ?*const fn (self: [*c]struct__cef_browser_host_t, command: cef_zoom_command_t) callconv(.c) c_int = null,
    zoom: ?*const fn (self: [*c]struct__cef_browser_host_t, command: cef_zoom_command_t) callconv(.c) void = null,
    get_default_zoom_level: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) f64 = null,
    get_zoom_level: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) f64 = null,
    set_zoom_level: ?*const fn (self: [*c]struct__cef_browser_host_t, zoomLevel: f64) callconv(.c) void = null,
    run_file_dialog: ?*const fn (self: [*c]struct__cef_browser_host_t, mode: cef_file_dialog_mode_t, title: [*c]const cef_string_t, default_file_path: [*c]const cef_string_t, accept_filters: cef_string_list_t, callback: [*c]struct__cef_run_file_dialog_callback_t) callconv(.c) void = null,
    start_download: ?*const fn (self: [*c]struct__cef_browser_host_t, url: [*c]const cef_string_t) callconv(.c) void = null,
    download_image: ?*const fn (self: [*c]struct__cef_browser_host_t, image_url: [*c]const cef_string_t, is_favicon: c_int, max_image_size: u32, bypass_cache: c_int, callback: [*c]struct__cef_download_image_callback_t) callconv(.c) void = null,
    print: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    print_to_pdf: ?*const fn (self: [*c]struct__cef_browser_host_t, path: [*c]const cef_string_t, settings: [*c]const struct__cef_pdf_print_settings_t, callback: [*c]struct__cef_pdf_print_callback_t) callconv(.c) void = null,
    find: ?*const fn (self: [*c]struct__cef_browser_host_t, searchText: [*c]const cef_string_t, forward: c_int, matchCase: c_int, findNext: c_int) callconv(.c) void = null,
    stop_finding: ?*const fn (self: [*c]struct__cef_browser_host_t, clearSelection: c_int) callconv(.c) void = null,
    show_dev_tools: ?*const fn (self: [*c]struct__cef_browser_host_t, windowInfo: [*c]const struct__cef_window_info_t, client: [*c]struct__cef_client_t, settings: [*c]const struct__cef_browser_settings_t, inspect_element_at: [*c]const cef_point_t) callconv(.c) void = null,
    close_dev_tools: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    has_dev_tools: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    send_dev_tools_message: ?*const fn (self: [*c]struct__cef_browser_host_t, message: ?*const anyopaque, message_size: usize) callconv(.c) c_int = null,
    execute_dev_tools_method: ?*const fn (self: [*c]struct__cef_browser_host_t, message_id: c_int, method: [*c]const cef_string_t, params: [*c]struct__cef_dictionary_value_t) callconv(.c) c_int = null,
    add_dev_tools_message_observer: ?*const fn (self: [*c]struct__cef_browser_host_t, observer: [*c]struct__cef_dev_tools_message_observer_t) callconv(.c) [*c]struct__cef_registration_t = null,
    get_navigation_entries: ?*const fn (self: [*c]struct__cef_browser_host_t, visitor: [*c]struct__cef_navigation_entry_visitor_t, current_only: c_int) callconv(.c) void = null,
    replace_misspelling: ?*const fn (self: [*c]struct__cef_browser_host_t, word: [*c]const cef_string_t) callconv(.c) void = null,
    add_word_to_dictionary: ?*const fn (self: [*c]struct__cef_browser_host_t, word: [*c]const cef_string_t) callconv(.c) void = null,
    is_window_rendering_disabled: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    was_resized: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    was_hidden: ?*const fn (self: [*c]struct__cef_browser_host_t, hidden: c_int) callconv(.c) void = null,
    notify_screen_info_changed: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    invalidate: ?*const fn (self: [*c]struct__cef_browser_host_t, @"type": cef_paint_element_type_t) callconv(.c) void = null,
    send_external_begin_frame: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    send_key_event: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_key_event_t) callconv(.c) void = null,
    send_mouse_click_event: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_mouse_event_t, @"type": cef_mouse_button_type_t, mouseUp: c_int, clickCount: c_int) callconv(.c) void = null,
    send_mouse_move_event: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_mouse_event_t, mouseLeave: c_int) callconv(.c) void = null,
    send_mouse_wheel_event: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_mouse_event_t, deltaX: c_int, deltaY: c_int) callconv(.c) void = null,
    send_touch_event: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_touch_event_t) callconv(.c) void = null,
    send_capture_lost_event: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    notify_move_or_resize_started: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    get_windowless_frame_rate: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    set_windowless_frame_rate: ?*const fn (self: [*c]struct__cef_browser_host_t, frame_rate: c_int) callconv(.c) void = null,
    ime_set_composition: ?*const fn (self: [*c]struct__cef_browser_host_t, text: [*c]const cef_string_t, underlinesCount: usize, underlines: [*c]const cef_composition_underline_t, replacement_range: [*c]const cef_range_t, selection_range: [*c]const cef_range_t) callconv(.c) void = null,
    ime_commit_text: ?*const fn (self: [*c]struct__cef_browser_host_t, text: [*c]const cef_string_t, replacement_range: [*c]const cef_range_t, relative_cursor_pos: c_int) callconv(.c) void = null,
    ime_finish_composing_text: ?*const fn (self: [*c]struct__cef_browser_host_t, keep_selection: c_int) callconv(.c) void = null,
    ime_cancel_composition: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    drag_target_drag_enter: ?*const fn (self: [*c]struct__cef_browser_host_t, drag_data: [*c]struct__cef_drag_data_t, event: [*c]const cef_mouse_event_t, allowed_ops: cef_drag_operations_mask_t) callconv(.c) void = null,
    drag_target_drag_over: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_mouse_event_t, allowed_ops: cef_drag_operations_mask_t) callconv(.c) void = null,
    drag_target_drag_leave: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    drag_target_drop: ?*const fn (self: [*c]struct__cef_browser_host_t, event: [*c]const cef_mouse_event_t) callconv(.c) void = null,
    drag_source_ended_at: ?*const fn (self: [*c]struct__cef_browser_host_t, x: c_int, y: c_int, op: cef_drag_operations_mask_t) callconv(.c) void = null,
    drag_source_system_drag_ended: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) void = null,
    get_visible_navigation_entry: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) [*c]struct__cef_navigation_entry_t = null,
    set_accessibility_state: ?*const fn (self: [*c]struct__cef_browser_host_t, accessibility_state: cef_state_t) callconv(.c) void = null,
    set_auto_resize_enabled: ?*const fn (self: [*c]struct__cef_browser_host_t, enabled: c_int, min_size: [*c]const cef_size_t, max_size: [*c]const cef_size_t) callconv(.c) void = null,
    set_audio_muted: ?*const fn (self: [*c]struct__cef_browser_host_t, mute: c_int) callconv(.c) void = null,
    is_audio_muted: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    is_fullscreen: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    exit_fullscreen: ?*const fn (self: [*c]struct__cef_browser_host_t, will_cause_resize: c_int) callconv(.c) void = null,
    can_execute_chrome_command: ?*const fn (self: [*c]struct__cef_browser_host_t, command_id: c_int) callconv(.c) c_int = null,
    execute_chrome_command: ?*const fn (self: [*c]struct__cef_browser_host_t, command_id: c_int, disposition: cef_window_open_disposition_t) callconv(.c) void = null,
    is_render_process_unresponsive: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) c_int = null,
    get_runtime_style: ?*const fn (self: [*c]struct__cef_browser_host_t) callconv(.c) cef_runtime_style_t = null,
};

pub const struct__cef_browser_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    get_host: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) [*c]struct__cef_browser_host_t = null,
    can_go_back: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    go_back: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) void = null,
    can_go_forward: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    go_forward: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) void = null,
    is_loading: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    reload: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) void = null,
    reload_ignore_cache: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) void = null,
    stop_load: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) void = null,
    get_identifier: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    is_same: ?*const fn (self: [*c]struct__cef_browser_t, that: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    is_popup: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    has_document: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) c_int = null,
    get_main_frame: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) [*c]struct__cef_frame_t = null,
    get_focused_frame: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) [*c]struct__cef_frame_t = null,
    get_frame_by_identifier: ?*const fn (self: [*c]struct__cef_browser_t, identifier: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_frame_t = null,
    get_frame_by_name: ?*const fn (self: [*c]struct__cef_browser_t, name: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_frame_t = null,
    get_frame_count: ?*const fn (self: [*c]struct__cef_browser_t) callconv(.c) usize = null,
    get_frame_identifiers: ?*const fn (self: [*c]struct__cef_browser_t, identifiers: cef_string_list_t) callconv(.c) void = null,
    get_frame_names: ?*const fn (self: [*c]struct__cef_browser_t, names: cef_string_list_t) callconv(.c) void = null,
};

pub const cef_dev_tools_message_observer_t = struct__cef_dev_tools_message_observer_t;

pub const cef_value_t = struct__cef_value_t;

pub const cef_binary_value_t = struct__cef_binary_value_t;

pub const cef_dictionary_value_t = struct__cef_dictionary_value_t;

pub const cef_list_value_t = struct__cef_list_value_t;

pub const cef_image_t = struct__cef_image_t;

pub const struct__cef_read_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    read: ?*const fn (self: [*c]struct__cef_read_handler_t, ptr: ?*anyopaque, size: usize, n: usize) callconv(.c) usize = null,
    seek: ?*const fn (self: [*c]struct__cef_read_handler_t, offset: i64, whence: c_int) callconv(.c) c_int = null,
    tell: ?*const fn (self: [*c]struct__cef_read_handler_t) callconv(.c) i64 = null,
    eof: ?*const fn (self: [*c]struct__cef_read_handler_t) callconv(.c) c_int = null,
    may_block: ?*const fn (self: [*c]struct__cef_read_handler_t) callconv(.c) c_int = null,
};

pub const cef_read_handler_t = struct__cef_read_handler_t;

pub const struct__cef_stream_reader_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    read: ?*const fn (self: [*c]struct__cef_stream_reader_t, ptr: ?*anyopaque, size: usize, n: usize) callconv(.c) usize = null,
    seek: ?*const fn (self: [*c]struct__cef_stream_reader_t, offset: i64, whence: c_int) callconv(.c) c_int = null,
    tell: ?*const fn (self: [*c]struct__cef_stream_reader_t) callconv(.c) i64 = null,
    eof: ?*const fn (self: [*c]struct__cef_stream_reader_t) callconv(.c) c_int = null,
    may_block: ?*const fn (self: [*c]struct__cef_stream_reader_t) callconv(.c) c_int = null,
};

pub const cef_stream_reader_t = struct__cef_stream_reader_t;

pub const struct__cef_write_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    write: ?*const fn (self: [*c]struct__cef_write_handler_t, ptr: ?*const anyopaque, size: usize, n: usize) callconv(.c) usize = null,
    seek: ?*const fn (self: [*c]struct__cef_write_handler_t, offset: i64, whence: c_int) callconv(.c) c_int = null,
    tell: ?*const fn (self: [*c]struct__cef_write_handler_t) callconv(.c) i64 = null,
    flush: ?*const fn (self: [*c]struct__cef_write_handler_t) callconv(.c) c_int = null,
    may_block: ?*const fn (self: [*c]struct__cef_write_handler_t) callconv(.c) c_int = null,
};

pub const cef_write_handler_t = struct__cef_write_handler_t;

pub const cef_stream_writer_t = struct__cef_stream_writer_t;

pub const cef_drag_data_t = struct__cef_drag_data_t;

pub const cef_domvisitor_t = struct__cef_domvisitor_t;

pub const cef_domdocument_t = struct__cef_domdocument_t;

pub const cef_domnode_t = struct__cef_domnode_t;

pub const cef_shared_memory_region_t = struct__cef_shared_memory_region_t;

pub const cef_process_message_t = struct__cef_process_message_t;

pub const cef_request_t = struct__cef_request_t;

pub const cef_post_data_t = struct__cef_post_data_t;

pub const cef_post_data_element_t = struct__cef_post_data_element_t;

pub const cef_string_visitor_t = struct__cef_string_visitor_t;

pub const cef_frame_t = struct__cef_frame_t;

pub const cef_x509_cert_principal_t = struct__cef_x509_cert_principal_t;

pub const cef_x509_certificate_t = struct__cef_x509_certificate_t;

pub const cef_sslstatus_t = struct__cef_sslstatus_t;

pub const cef_navigation_entry_t = struct__cef_navigation_entry_t;

pub const cef_registration_t = struct__cef_registration_t;

pub const cef_callback_t = struct__cef_callback_t;

pub const cef_completion_callback_t = struct__cef_completion_callback_t;

pub const cef_cookie_manager_t = struct__cef_cookie_manager_t;

pub const cef_cookie_visitor_t = struct__cef_cookie_visitor_t;

pub const cef_set_cookie_callback_t = struct__cef_set_cookie_callback_t;

pub const cef_delete_cookies_callback_t = struct__cef_delete_cookies_callback_t;

pub const cef_media_router_t = struct__cef_media_router_t;

pub const cef_media_observer_t = struct__cef_media_observer_t;

pub const cef_media_route_t = struct__cef_media_route_t;

pub const cef_media_route_create_callback_t = struct__cef_media_route_create_callback_t;

pub const cef_media_sink_t = struct__cef_media_sink_t;

pub const cef_media_sink_device_info_callback_t = struct__cef_media_sink_device_info_callback_t;

pub const cef_media_source_t = struct__cef_media_source_t;

pub const struct__cef_preference_registrar_t = extern struct {
    base: cef_base_scoped_t = @import("std").mem.zeroes(cef_base_scoped_t),
    add_preference: ?*const fn (self: [*c]struct__cef_preference_registrar_t, name: [*c]const cef_string_t, default_value: [*c]struct__cef_value_t) callconv(.c) c_int = null,
    set_default_preference: ?*const fn (self: [*c]struct__cef_preference_registrar_t, name: [*c]const cef_string_t, value: [*c]struct__cef_value_t, @"error": [*c]cef_string_t) callconv(.c) c_int = null,
    get_default_preference: ?*const fn (self: [*c]struct__cef_preference_registrar_t, name: [*c]const cef_string_t) callconv(.c) [*c]struct__cef_value_t = null,
};

pub const cef_preference_registrar_t = struct__cef_preference_registrar_t;

pub const cef_preference_observer_t = struct__cef_preference_observer_t;

pub const cef_resolve_callback_t = struct__cef_resolve_callback_t;

pub const cef_setting_observer_t = struct__cef_setting_observer_t;

pub const cef_request_context_t = struct__cef_request_context_t;

pub const cef_browser_t = struct__cef_browser_t;

pub const cef_run_file_dialog_callback_t = struct__cef_run_file_dialog_callback_t;

pub const cef_navigation_entry_visitor_t = struct__cef_navigation_entry_visitor_t;

pub const cef_pdf_print_callback_t = struct__cef_pdf_print_callback_t;

pub const cef_download_image_callback_t = struct__cef_download_image_callback_t;

pub const cef_browser_host_t = struct__cef_browser_host_t;

pub const cef_audio_handler_t = struct__cef_audio_handler_t;

pub const cef_command_handler_t = struct__cef_command_handler_t;

pub const struct__cef_menu_model_delegate_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    execute_command: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t, command_id: c_int, event_flags: cef_event_flags_t) callconv(.c) void = null,
    mouse_outside_menu: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t, screen_point: [*c]const cef_point_t) callconv(.c) void = null,
    unhandled_open_submenu: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t, is_rtl: c_int) callconv(.c) void = null,
    unhandled_close_submenu: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t, is_rtl: c_int) callconv(.c) void = null,
    menu_will_show: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t) callconv(.c) void = null,
    menu_closed: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t) callconv(.c) void = null,
    format_label: ?*const fn (self: [*c]struct__cef_menu_model_delegate_t, menu_model: [*c]struct__cef_menu_model_t, label: [*c]cef_string_t) callconv(.c) c_int = null,
};

pub const cef_menu_model_delegate_t = struct__cef_menu_model_delegate_t;

pub const cef_menu_model_t = struct__cef_menu_model_t;

pub const cef_run_context_menu_callback_t = struct__cef_run_context_menu_callback_t;

pub const cef_run_quick_menu_callback_t = struct__cef_run_quick_menu_callback_t;

pub const cef_context_menu_handler_t = struct__cef_context_menu_handler_t;

pub const cef_context_menu_params_t = struct__cef_context_menu_params_t;

pub const cef_file_dialog_callback_t = struct__cef_file_dialog_callback_t;

pub const cef_dialog_handler_t = struct__cef_dialog_handler_t;

pub const cef_display_handler_t = struct__cef_display_handler_t;

pub const cef_download_item_t = struct__cef_download_item_t;

pub const cef_before_download_callback_t = struct__cef_before_download_callback_t;

pub const cef_download_item_callback_t = struct__cef_download_item_callback_t;

pub const cef_download_handler_t = struct__cef_download_handler_t;

pub const cef_drag_handler_t = struct__cef_drag_handler_t;

pub const cef_find_handler_t = struct__cef_find_handler_t;

pub const cef_focus_handler_t = struct__cef_focus_handler_t;

pub const cef_frame_handler_t = struct__cef_frame_handler_t;

pub const cef_jsdialog_callback_t = struct__cef_jsdialog_callback_t;

pub const cef_jsdialog_handler_t = struct__cef_jsdialog_handler_t;

pub const cef_keyboard_handler_t = struct__cef_keyboard_handler_t;

pub const cef_life_span_handler_t = struct__cef_life_span_handler_t;

pub const cef_load_handler_t = struct__cef_load_handler_t;

pub const cef_media_access_callback_t = struct__cef_media_access_callback_t;

pub const cef_permission_prompt_callback_t = struct__cef_permission_prompt_callback_t;

pub const cef_permission_handler_t = struct__cef_permission_handler_t;

pub const cef_print_settings_t = struct__cef_print_settings_t;

pub const cef_print_dialog_callback_t = struct__cef_print_dialog_callback_t;

pub const cef_print_job_callback_t = struct__cef_print_job_callback_t;

pub const cef_print_handler_t = struct__cef_print_handler_t;

pub const cef_accessibility_handler_t = struct__cef_accessibility_handler_t;

pub const cef_render_handler_t = struct__cef_render_handler_t;

pub const cef_auth_callback_t = struct__cef_auth_callback_t;

pub const cef_response_t = struct__cef_response_t;

pub const cef_resource_skip_callback_t = struct__cef_resource_skip_callback_t;

pub const cef_resource_read_callback_t = struct__cef_resource_read_callback_t;

pub const cef_resource_handler_t = struct__cef_resource_handler_t;

pub const cef_response_filter_t = struct__cef_response_filter_t;

pub const cef_resource_request_handler_t = struct__cef_resource_request_handler_t;

pub const cef_cookie_access_filter_t = struct__cef_cookie_access_filter_t;

pub const cef_sslinfo_t = struct__cef_sslinfo_t;

pub const cef_unresponsive_process_callback_t = struct__cef_unresponsive_process_callback_t;

pub const cef_select_client_certificate_callback_t = struct__cef_select_client_certificate_callback_t;

pub const cef_request_handler_t = struct__cef_request_handler_t;

pub const cef_client_t = struct__cef_client_t;

pub const struct__cef_command_line_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) c_int = null,
    is_read_only: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) c_int = null,
    copy: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) [*c]struct__cef_command_line_t = null,
    init_from_argv: ?*const fn (self: [*c]struct__cef_command_line_t, argc: c_int, argv: [*c]const [*c]const u8) callconv(.c) void = null,
    init_from_string: ?*const fn (self: [*c]struct__cef_command_line_t, command_line: [*c]const cef_string_t) callconv(.c) void = null,
    reset: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) void = null,
    get_argv: ?*const fn (self: [*c]struct__cef_command_line_t, argv: cef_string_list_t) callconv(.c) void = null,
    get_command_line_string: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) cef_string_userfree_t = null,
    get_program: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) cef_string_userfree_t = null,
    set_program: ?*const fn (self: [*c]struct__cef_command_line_t, program: [*c]const cef_string_t) callconv(.c) void = null,
    has_switches: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) c_int = null,
    has_switch: ?*const fn (self: [*c]struct__cef_command_line_t, name: [*c]const cef_string_t) callconv(.c) c_int = null,
    get_switch_value: ?*const fn (self: [*c]struct__cef_command_line_t, name: [*c]const cef_string_t) callconv(.c) cef_string_userfree_t = null,
    get_switches: ?*const fn (self: [*c]struct__cef_command_line_t, switches: cef_string_map_t) callconv(.c) void = null,
    append_switch: ?*const fn (self: [*c]struct__cef_command_line_t, name: [*c]const cef_string_t) callconv(.c) void = null,
    append_switch_with_value: ?*const fn (self: [*c]struct__cef_command_line_t, name: [*c]const cef_string_t, value: [*c]const cef_string_t) callconv(.c) void = null,
    has_arguments: ?*const fn (self: [*c]struct__cef_command_line_t) callconv(.c) c_int = null,
    get_arguments: ?*const fn (self: [*c]struct__cef_command_line_t, arguments: cef_string_list_t) callconv(.c) void = null,
    append_argument: ?*const fn (self: [*c]struct__cef_command_line_t, argument: [*c]const cef_string_t) callconv(.c) void = null,
    prepend_wrapper: ?*const fn (self: [*c]struct__cef_command_line_t, wrapper: [*c]const cef_string_t) callconv(.c) void = null,
    remove_switch: ?*const fn (self: [*c]struct__cef_command_line_t, name: [*c]const cef_string_t) callconv(.c) void = null,
};

pub const cef_command_line_t = struct__cef_command_line_t;

pub const cef_request_context_handler_t = struct__cef_request_context_handler_t;

pub const struct__cef_browser_process_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_register_custom_preferences: ?*const fn (self: [*c]struct__cef_browser_process_handler_t, @"type": cef_preferences_type_t, registrar: [*c]struct__cef_preference_registrar_t) callconv(.c) void = null,
    on_context_initialized: ?*const fn (self: [*c]struct__cef_browser_process_handler_t) callconv(.c) void = null,
    on_before_child_process_launch: ?*const fn (self: [*c]struct__cef_browser_process_handler_t, command_line: [*c]struct__cef_command_line_t) callconv(.c) void = null,
    on_already_running_app_relaunch: ?*const fn (self: [*c]struct__cef_browser_process_handler_t, command_line: [*c]struct__cef_command_line_t, current_directory: [*c]const cef_string_t) callconv(.c) c_int = null,
    on_schedule_message_pump_work: ?*const fn (self: [*c]struct__cef_browser_process_handler_t, delay_ms: i64) callconv(.c) void = null,
    get_default_client: ?*const fn (self: [*c]struct__cef_browser_process_handler_t) callconv(.c) [*c]struct__cef_client_t = null,
    get_default_request_context_handler: ?*const fn (self: [*c]struct__cef_browser_process_handler_t) callconv(.c) [*c]struct__cef_request_context_handler_t = null,
};

pub const cef_browser_process_handler_t = struct__cef_browser_process_handler_t;

pub const cef_task_t = struct__cef_task_t;

pub const cef_task_runner_t = struct__cef_task_runner_t;

pub const struct__cef_v8_backing_store_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    data: ?*const fn (self: [*c]struct__cef_v8_backing_store_t) callconv(.c) ?*anyopaque = null,
    byte_length: ?*const fn (self: [*c]struct__cef_v8_backing_store_t) callconv(.c) usize = null,
    is_valid: ?*const fn (self: [*c]struct__cef_v8_backing_store_t) callconv(.c) c_int = null,
};

pub const struct__cef_v8_stack_frame_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) c_int = null,
    get_script_name: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) cef_string_userfree_t = null,
    get_script_name_or_source_url: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) cef_string_userfree_t = null,
    get_function_name: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) cef_string_userfree_t = null,
    get_line_number: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) c_int = null,
    get_column: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) c_int = null,
    is_eval: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) c_int = null,
    is_constructor: ?*const fn (self: [*c]struct__cef_v8_stack_frame_t) callconv(.c) c_int = null,
};

pub const cef_v8_context_t = struct__cef_v8_context_t;

pub const cef_v8_handler_t = struct__cef_v8_handler_t;

pub const struct__cef_v8_accessor_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get: ?*const fn (self: [*c]struct__cef_v8_accessor_t, name: [*c]const cef_string_t, object: [*c]struct__cef_v8_value_t, retval: [*c][*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
    set: ?*const fn (self: [*c]struct__cef_v8_accessor_t, name: [*c]const cef_string_t, object: [*c]struct__cef_v8_value_t, value: [*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
};

pub const cef_v8_accessor_t = struct__cef_v8_accessor_t;

pub const struct__cef_v8_interceptor_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_byname: ?*const fn (self: [*c]struct__cef_v8_interceptor_t, name: [*c]const cef_string_t, object: [*c]struct__cef_v8_value_t, retval: [*c][*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
    get_byindex: ?*const fn (self: [*c]struct__cef_v8_interceptor_t, index: c_int, object: [*c]struct__cef_v8_value_t, retval: [*c][*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
    set_byname: ?*const fn (self: [*c]struct__cef_v8_interceptor_t, name: [*c]const cef_string_t, object: [*c]struct__cef_v8_value_t, value: [*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
    set_byindex: ?*const fn (self: [*c]struct__cef_v8_interceptor_t, index: c_int, object: [*c]struct__cef_v8_value_t, value: [*c]struct__cef_v8_value_t, exception: [*c]cef_string_t) callconv(.c) c_int = null,
};

pub const cef_v8_interceptor_t = struct__cef_v8_interceptor_t;

pub const cef_v8_exception_t = struct__cef_v8_exception_t;

pub const cef_v8_array_buffer_release_callback_t = struct__cef_v8_array_buffer_release_callback_t;

pub const cef_v8_backing_store_t = struct__cef_v8_backing_store_t;

pub const cef_v8_value_t = struct__cef_v8_value_t;

pub const struct__cef_v8_stack_trace_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    is_valid: ?*const fn (self: [*c]struct__cef_v8_stack_trace_t) callconv(.c) c_int = null,
    get_frame_count: ?*const fn (self: [*c]struct__cef_v8_stack_trace_t) callconv(.c) c_int = null,
    get_frame: ?*const fn (self: [*c]struct__cef_v8_stack_trace_t, index: c_int) callconv(.c) [*c]struct__cef_v8_stack_frame_t = null,
};

pub const cef_v8_stack_trace_t = struct__cef_v8_stack_trace_t;

pub const cef_v8_stack_frame_t = struct__cef_v8_stack_frame_t;

pub const struct__cef_render_process_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_web_kit_initialized: ?*const fn (self: [*c]struct__cef_render_process_handler_t) callconv(.c) void = null,
    on_browser_created: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t, extra_info: [*c]struct__cef_dictionary_value_t) callconv(.c) void = null,
    on_browser_destroyed: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t) callconv(.c) void = null,
    get_load_handler: ?*const fn (self: [*c]struct__cef_render_process_handler_t) callconv(.c) [*c]struct__cef_load_handler_t = null,
    on_context_created: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, context: [*c]struct__cef_v8_context_t) callconv(.c) void = null,
    on_context_released: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, context: [*c]struct__cef_v8_context_t) callconv(.c) void = null,
    on_uncaught_exception: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, context: [*c]struct__cef_v8_context_t, exception: [*c]struct__cef_v8_exception_t, stackTrace: [*c]struct__cef_v8_stack_trace_t) callconv(.c) void = null,
    on_focused_node_changed: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, node: [*c]struct__cef_domnode_t) callconv(.c) void = null,
    on_process_message_received: ?*const fn (self: [*c]struct__cef_render_process_handler_t, browser: [*c]struct__cef_browser_t, frame: [*c]struct__cef_frame_t, source_process: cef_process_id_t, message: [*c]struct__cef_process_message_t) callconv(.c) c_int = null,
};

pub const cef_render_process_handler_t = struct__cef_render_process_handler_t;

pub const struct__cef_resource_bundle_handler_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    get_localized_string: ?*const fn (self: [*c]struct__cef_resource_bundle_handler_t, string_id: c_int, string: [*c]cef_string_t) callconv(.c) c_int = null,
    get_data_resource: ?*const fn (self: [*c]struct__cef_resource_bundle_handler_t, resource_id: c_int, data: [*c]?*anyopaque, data_size: [*c]usize) callconv(.c) c_int = null,
    get_data_resource_for_scale: ?*const fn (self: [*c]struct__cef_resource_bundle_handler_t, resource_id: c_int, scale_factor: cef_scale_factor_t, data: [*c]?*anyopaque, data_size: [*c]usize) callconv(.c) c_int = null,
};

pub const cef_resource_bundle_handler_t = struct__cef_resource_bundle_handler_t;

pub const struct__cef_scheme_registrar_t = extern struct {
    base: cef_base_scoped_t = @import("std").mem.zeroes(cef_base_scoped_t),
    add_custom_scheme: ?*const fn (self: [*c]struct__cef_scheme_registrar_t, scheme_name: [*c]const cef_string_t, options: c_int) callconv(.c) c_int = null,
};

pub const cef_scheme_registrar_t = struct__cef_scheme_registrar_t;

pub const cef_scheme_handler_factory_t = struct__cef_scheme_handler_factory_t;

pub const struct__cef_app_t = extern struct {
    base: cef_base_ref_counted_t = @import("std").mem.zeroes(cef_base_ref_counted_t),
    on_before_command_line_processing: ?*const fn (self: [*c]struct__cef_app_t, process_type: [*c]const cef_string_t, command_line: [*c]struct__cef_command_line_t) callconv(.c) void = null,
    on_register_custom_schemes: ?*const fn (self: [*c]struct__cef_app_t, registrar: [*c]struct__cef_scheme_registrar_t) callconv(.c) void = null,
    get_resource_bundle_handler: ?*const fn (self: [*c]struct__cef_app_t) callconv(.c) [*c]struct__cef_resource_bundle_handler_t = null,
    get_browser_process_handler: ?*const fn (self: [*c]struct__cef_app_t) callconv(.c) [*c]struct__cef_browser_process_handler_t = null,
    get_render_process_handler: ?*const fn (self: [*c]struct__cef_app_t) callconv(.c) [*c]struct__cef_render_process_handler_t = null,
};

pub const cef_app_t = struct__cef_app_t;

pub const CEF_API_VERSION = @as(c_int, 15600);

pub const CEF_X11 = @as(c_int, 1);

pub const CEF_V8_ENABLE_SANDBOX = @as(c_int, 1);

pub const CEF_CALLBACK = "";

pub const CEF_STRING_TYPE_UTF16 = @as(c_int, 1);

pub const CEF_API_VERSION_13300 = @as(c_int, 13300);

pub const CEF_API_HASH_13300 = "2508f3f0b0e5dfa191036fa6c04f8dcfa18c94b9";

pub const CEF_API_VERSION_13301 = @as(c_int, 13301);

pub const CEF_API_HASH_13301 = "aa073dd1c586812503ca293c718358460d8c2dd6";

pub const CEF_API_VERSION_13302 = @as(c_int, 13302);

pub const CEF_API_HASH_13302 = "d5597ebfa30081953425e897209a8387b9584205";

pub const CEF_API_VERSION_13303 = @as(c_int, 13303);

pub const CEF_API_HASH_13303 = "f3a696ee30ce1e00490a58df017393c126c89709";

pub const CEF_API_VERSION_13304 = @as(c_int, 13304);

pub const CEF_API_HASH_13304 = "f1ababb4ff51ecbf77c481cee3721ef0eca9c8ca";

pub const CEF_API_VERSION_13400 = @as(c_int, 13400);

pub const CEF_API_HASH_13400 = "ea2106b5bc012c25d735521e0c7fb719d433ea4a";

pub const CEF_API_VERSION_13401 = @as(c_int, 13401);

pub const CEF_API_HASH_13401 = "b14bee2c0fd250da67faea421f620b58e5dea9a2";

pub const CEF_API_VERSION_13500 = @as(c_int, 13500);

pub const CEF_API_HASH_13500 = "5b7c2284ed2542cf6212981d62ca9122fb2a4e88";

pub const CEF_API_VERSION_13600 = @as(c_int, 13600);

pub const CEF_API_HASH_13600 = "eb353ba7b8b9bcbef890217971cd8ec41efeaa75";

pub const CEF_API_VERSION_13601 = @as(c_int, 13601);

pub const CEF_API_HASH_13601 = "40b224f295a20694241c5db49721bc90a3796f30";

pub const CEF_API_VERSION_13700 = @as(c_int, 13700);

pub const CEF_API_HASH_13700 = "e5ac12b1bd88b9ece6ceaa57848aaba61ab85242";

pub const CEF_API_VERSION_13800 = @as(c_int, 13800);

pub const CEF_API_HASH_13800 = "72c83a1455706c0f964505a6edcbf00c4a00575d";

pub const CEF_API_VERSION_13900 = @as(c_int, 13900);

pub const CEF_API_HASH_13900 = "fd0b7f8ab5869224972340454690a42e91939488";

pub const CEF_API_VERSION_14000 = @as(c_int, 14000);

pub const CEF_API_HASH_14000 = "a9f5630f5a4fd8f43e003aff6f8a2cba7bcff18f";

pub const CEF_API_VERSION_14100 = @as(c_int, 14100);

pub const CEF_API_HASH_14100 = "f0f231efab94eb818114490804b13fce61ab7f4e";

pub const CEF_API_VERSION_14200 = @as(c_int, 14200);

pub const CEF_API_HASH_14200 = "18761cd4725392883e0d77a1db53b08a4cae7ac6";

pub const CEF_API_VERSION_14300 = @as(c_int, 14300);

pub const CEF_API_HASH_14300 = "ad459cb758e4783c779771ed36185e8c9fd41132";

pub const CEF_API_VERSION_14400 = @as(c_int, 14400);

pub const CEF_API_HASH_14400 = "c64b3f0e5ddf11f2e7d296c4067cd887aa50878c";

pub const CEF_API_VERSION_14500 = @as(c_int, 14500);

pub const CEF_API_HASH_14500 = "f57e722cb70b5ba2567aaaabfda35ab24d1bdf10";

pub const CEF_API_VERSION_14600 = @as(c_int, 14600);

pub const CEF_API_HASH_14600 = "7cec742972d6735aa8a955fc2e098a1f6669c3d5";

pub const CEF_API_VERSION_14700 = @as(c_int, 14700);

pub const CEF_API_HASH_14700 = "ca03ee7aa4d9a766d43302c03689684de0b78966";

pub const CEF_API_VERSION_14800 = @as(c_int, 14800);

pub const CEF_API_HASH_14800 = "aa2de54c143e9ffffd183177f14c325820b5916a";

pub const CEF_API_VERSION_14900 = @as(c_int, 14900);

pub const CEF_API_HASH_14900 = "778f64e58ff024840e29fb49bb7b9c3819f12191";

pub const CEF_API_VERSION_15000 = @as(c_int, 15000);

pub const CEF_API_HASH_15000 = "210767725a6feb2e4becd3956b648cab6a006712";

pub const CEF_API_VERSION_15100 = @as(c_int, 15100);

pub const CEF_API_HASH_15100 = "c1421cb32d35fc3837f9996ede08e224de9db4eb";

pub const CEF_API_VERSION_15101 = @as(c_int, 15101);

pub const CEF_API_HASH_15101 = "5a32041cf2d7c50c5faad893cadda6c0cb7aecfc";

pub const CEF_API_VERSION_15200 = @as(c_int, 15200);

pub const CEF_API_HASH_15200 = "9dd75967c3694b8755dc1730a0097a63a2ebfe44";

pub const CEF_API_VERSION_15400 = @as(c_int, 15400);

pub const CEF_API_HASH_15400 = "5c8344ae7d7f6421bc801401e35d4dbf6d38e101";

pub const CEF_API_VERSION_15600 = @as(c_int, 15600);

pub const CEF_API_HASH_15600 = "6dc09eb2834fe5b61d7d8c42bbb8d8c27a2bb1b6";

pub const CEF_API_HASH_999998 = "6dc09eb2834fe5b61d7d8c42bbb8d8c27a2bb1b6";

pub const CEF_API_HASH_999999 = "c90d62adf436038d9633b3bd18225126357b35ac";

pub const CEF_API_VERSION_MIN = CEF_API_VERSION_13300;

pub const CEF_API_VERSION_LAST = CEF_API_VERSION_15600;

