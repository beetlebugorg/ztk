//! The build of ztk: the module, the `ztk` program, the tests, and the run step.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// Compiles one shader with glslc and returns the SPIR-V file. A machine with no `glslc` needs the package `shaderc`.
/// For an Android target it is the glslc of the NDK in ANDROID_NDK_HOME.
fn shader(b: *std.Build, target: std.Build.ResolvedTarget, stage: []const u8, src: []const u8, out: []const u8) std.Build.LazyPath {
    const run = b.addSystemCommand(&.{ glslc(b, target), b.fmt("-fshader-stage={s}", .{stage}), "-o" });
    const spv = run.addOutputFileArg(out);
    run.addFileArg(b.path(src));
    return spv;
}

/// The folder of the prebuilt tools of the NDK for this host, or null.
fn ndkHost(b: *std.Build) ?[]const u8 {
    return switch (b.graph.host.result.os.tag) {
        .linux => "linux-x86_64",
        .macos => "darwin-x86_64",
        .windows => "windows-x86_64",
        else => null,
    };
}

fn glslc(b: *std.Build, target: std.Build.ResolvedTarget) []const u8 {
    if (!target.result.abi.isAndroid()) return "glslc";
    const ndk = b.graph.environ_map.get("ANDROID_NDK_HOME") orelse return "glslc";
    const host = ndkHost(b) orelse return "glslc";
    const exe = if (b.graph.host.result.os.tag == .windows) "glslc.exe" else "glslc";
    return b.pathJoin(&.{ ndk, "shader-tools", host, exe });
}

const Protocol = struct { xml: []const u8, name: []const u8 };

const protocols = [_]Protocol{
    .{ .xml = "stable/xdg-shell/xdg-shell.xml", .name = "xdg-shell" },
    .{ .xml = "unstable/xdg-decoration/xdg-decoration-unstable-v1.xml", .name = "xdg-decoration-unstable-v1" },
    .{ .xml = "stable/viewporter/viewporter.xml", .name = "viewporter" },
    .{ .xml = "staging/fractional-scale/fractional-scale-v1.xml", .name = "fractional-scale-v1" },
    .{ .xml = "stable/tablet/tablet-v2.xml", .name = "tablet-v2" },
    .{ .xml = "staging/cursor-shape/cursor-shape-v1.xml", .name = "cursor-shape-v1" },
};

/// A static Linux program (musl) opens the Vulkan loader with the ELF
/// loader of `src/sys/elf`, which gives the libraries the glibc functions
/// of `shim.c`.
fn addElfShim(b: *std.Build, m: *std.Build.Module, target: std.Build.ResolvedTarget) void {
    if (target.result.os.tag != .linux or !target.result.abi.isMusl() or (target.result.cpu.arch != .x86_64 and target.result.cpu.arch != .aarch64)) return;
    m.addCSourceFile(.{ .file = b.path("src/sys/elf/shim.c"), .flags = &.{ "-std=c11", "-Wall", "-Wno-unused-result" } });
}

/// The module `vulkan_c`: the translation of `src/render/vulkan_c.h` with the
/// pinned Vulkan headers.
/// The decoders of JPEG and WebP: libjpeg-turbo and libwebp from their pinned
/// packages (build.zig.zon), compiled from source with no SIMD of their own
/// assembly and linked statically, with the C file of ztk that calls them
/// (src/base/codecs/decode.c). docs/references/dependencies.md has the
/// versions and the licenses.
fn imageCodecs(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Step.Compile {
    const jpeg = b.dependency("libjpeg_turbo", .{});
    const webp = b.dependency("libwebp", .{});
    // The runtime of Android is a shared library, so its C code is
    // position-independent: the linker of arm64 refuses the other form.
    // PIC, so the shared libraries (libztk, libztkapi) can link it too.
    const pic: ?bool = if (target.result.os.tag == .windows) null else true;
    const mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true, .pic = pic });
    const lib = b.addLibrary(.{ .name = "ztkimage", .root_module = mod, .linkage = .static });
    // Zig has no C headers of iOS: they come from the SDK of Xcode.
    if (target.result.os.tag == .ios) {
        const sdk = std.zig.system.darwin.getSdk(b.allocator, b.graph.io, &target.result) orelse
            @panic("the image decoders of iOS need the iOS SDK of Xcode: set DEVELOPER_DIR to the Developer folder of Xcode");
        mod.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/include" }) });
    }
    // Nor of Android: they come from the bionic of the NDK. With no NDK,
    // `androidLink` fails the build with the reason.
    if (target.result.abi.isAndroid()) {
        if (b.graph.environ_map.get("ANDROID_NDK_HOME")) |ndk| if (ndkHost(b)) |host|
            lib.setLibCFile(androidLibC(b, ndk, host, target.result));
    }
    const jconfig = b.addConfigHeader(.{ .style = .{ .cmake = jpeg.path("src/jconfig.h.in") }, .include_path = "jconfig.h" }, .{
        .JPEG_LIB_VERSION = 62,
        .VERSION = "3.2.1",
        .LIBJPEG_TURBO_VERSION_NUMBER = 3002001,
        .C_ARITH_CODING_SUPPORTED = true,
        .D_ARITH_CODING_SUPPORTED = true,
        .WITH_SIMD = null,
        .RIGHT_SHIFT_IS_UNSIGNED = null,
    });
    const jconfigint = b.addConfigHeader(.{ .style = .{ .cmake = jpeg.path("src/jconfigint.h.in") }, .include_path = "jconfigint.h" }, .{
        .BUILD = "ztk",
        .HIDDEN = "__attribute__((visibility(\"hidden\")))",
        .INLINE = "inline __attribute__((always_inline))",
        .THREAD_LOCAL = "_Thread_local",
        .CMAKE_PROJECT_NAME = "libjpeg-turbo",
        .VERSION = "3.2.1",
        .SIZE_T = target.result.ptrBitWidth() / 8,
        .HAVE_BUILTIN_CTZL = true,
        .HAVE_INTRIN_H = null,
        .C_ARITH_CODING_SUPPORTED = true,
        .D_ARITH_CODING_SUPPORTED = true,
        .WITH_SIMD = null,
        .SIMD_ARCHITECTURE = "NONE",
        .WITH_SIMDE = null,
        .WITH_PROFILE = null,
    });
    const jversion = b.addConfigHeader(.{ .style = .{ .cmake = jpeg.path("src/jversion.h.in") }, .include_path = "jversion.h" }, .{
        .COPYRIGHT_YEAR = "1991-2025",
    });
    for ([_]*std.Build.Step.ConfigHeader{ jconfig, jconfigint, jversion }) |h| mod.addConfigHeader(h);
    mod.addIncludePath(jpeg.path("src"));
    mod.addCSourceFiles(.{ .root = jpeg.path("src"), .files = &jpeg_sources, .flags = &.{"-fno-sanitize=undefined"} });
    mod.addIncludePath(webp.path(""));
    mod.addIncludePath(webp.path("src"));
    mod.addCSourceFiles(.{ .root = webp.path("src"), .files = &webp_sources, .flags = &.{"-fno-sanitize=undefined"} });
    mod.addCSourceFile(.{ .file = b.path("src/base/codecs/decode.c"), .flags = &.{} });
    return lib;
}

/// The decoder of HEIF of `-Dheif`: libheif and libde265 from their pinned
/// packages (build.zig.zon, lazy, so a build with no -Dheif fetches
/// neither), compiled from source with no SIMD of their own and linked
/// statically, with the C file of ztk that calls libheif
/// (src/base/codecs/heif_lib.c). Both have the license LGPL-3.0, and the
/// owner of ztk allowed them as an opt-in, off by default
/// (docs/references/dependencies.md). libheif gets the decoder of
/// libde265 built in, and no other codec and no loading of plugins.
fn heifCodec(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) ?*std.Build.Step.Compile {
    const heif = b.lazyDependency("libheif", .{}) orelse return null;
    const de265 = b.lazyDependency("libde265", .{}) orelse return null;
    // PIC, so the shared libraries (libztk, libztkapi) can link it too.
    const pic: ?bool = if (target.result.os.tag == .windows) null else true;
    const mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true, .link_libcpp = true, .pic = pic });
    const lib = b.addLibrary(.{ .name = "ztkheif", .root_module = mod, .linkage = .static });
    if (target.result.os.tag == .ios) {
        const sdk = std.zig.system.darwin.getSdk(b.allocator, b.graph.io, &target.result) orelse
            @panic("the image decoders of iOS need the iOS SDK of Xcode: set DEVELOPER_DIR to the Developer folder of Xcode");
        mod.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/include" }) });
    }
    if (target.result.abi.isAndroid()) {
        if (b.graph.environ_map.get("ANDROID_NDK_HOME")) |ndk| if (ndkHost(b)) |host|
            lib.setLibCFile(androidLibC(b, ndk, host, target.result));
    }
    const de265_version = b.addConfigHeader(.{ .style = .{ .cmake = de265.path("libde265/de265-version.h.in") }, .include_path = "libde265/de265-version.h" }, .{
        .NUMERIC_VERSION = "0x01001300",
        .PACKAGE_VERSION = "1.0.19",
    });
    const heif_version = b.addConfigHeader(.{ .style = .{ .cmake = heif.path("libheif/api/libheif/heif_version.h.in") }, .include_path = "libheif/heif_version.h" }, .{
        .PROJECT_VERSION_MAJOR = 1,
        .PROJECT_VERSION_MINOR = 23,
        .PROJECT_VERSION_PATCH = 7,
        .PLUGIN_DIRECTORY = "",
    });
    mod.addConfigHeader(de265_version);
    mod.addConfigHeader(heif_version);
    mod.addIncludePath(de265.path(""));
    mod.addIncludePath(de265.path("libde265"));
    mod.addIncludePath(heif.path("libheif"));
    mod.addIncludePath(heif.path("libheif/api"));
    const defs = [_][]const u8{ "-DLIBDE265_STATIC_BUILD", "-DLIBHEIF_STATIC_BUILD", "-DHAVE_LIBDE265=1", "-fno-sanitize=undefined" };
    // posix_memalign is in each C library of a target of ztk but Windows,
    // which has its own branch in image.cc.
    const memalign: []const u8 = if (target.result.os.tag == .windows) "-std=c++11" else "-DHAVE_POSIX_MEMALIGN";
    mod.addCSourceFiles(.{ .root = de265.path("libde265"), .files = &de265_sources, .flags = &(defs ++ [_][]const u8{ "-std=c++11", memalign }) });
    if (target.result.os.tag == .windows) mod.addCSourceFile(.{ .file = de265.path("extra/win32cond.c"), .flags = &defs });
    mod.addCSourceFiles(.{ .root = heif.path("libheif"), .files = &heif_sources, .flags = &(defs ++ [_][]const u8{"-std=c++20"}) });
    mod.addCSourceFile(.{ .file = b.path("src/base/codecs/heif_lib.c"), .flags = &defs });
    return lib;
}

const de265_sources = [_][]const u8{
    "alloc_pool.cc", "bitstream.cc", "cabac.cc",        "contextmodel.cc",    "de265.cc",      "deblock.cc",
    "decctx.cc",     "dpb.cc",       "fallback-dct.cc", "fallback-motion.cc", "fallback.cc",   "image-io.cc",
    "image.cc",      "intrapred.cc", "md5.cc",          "motion.cc",          "nal-parser.cc", "nal.cc",
    "pps.cc",        "quality.cc",   "refpic.cc",       "sao.cc",             "scan.cc",       "sei.cc",
    "slice.cc",      "sps.cc",       "threads.cc",      "transform.cc",       "util.cc",       "visualize.cc",
    "vps.cc",        "vui.cc",
};

const heif_sources = [_][]const u8{
    "bitstream.cc",                       "box.cc",                            "error.cc",                     "context.cc",
    "file.cc",                            "file_layout.cc",                    "image/pixelimage.cc",          "image/image_description.cc",
    "plugin_registry.cc",                 "nclx.cc",                           "security_limits.cc",           "init.cc",
    "logging.cc",                         "compression.cc",                    "compression_brotli.cc",        "compression_zlib.cc",
    "common_utils.cc",                    "region.cc",                         "brands.cc",                    "id_creator.cc",
    "text.cc",                            "mini.cc",                           "omaf_boxes.cc",                "api/libheif/heif.cc",
    "api/libheif/heif_library.cc",        "api/libheif/heif_image.cc",         "api/libheif/heif_color.cc",    "api/libheif/heif_regions.cc",
    "api/libheif/heif_plugin.cc",         "api/libheif/heif_properties.cc",    "api/libheif/heif_items.cc",    "api/libheif/heif_sequences.cc",
    "api/libheif/heif_tai_timestamps.cc", "api/libheif/heif_brands.cc",        "api/libheif/heif_metadata.cc", "api/libheif/heif_aux_images.cc",
    "api/libheif/heif_entity_groups.cc",  "api/libheif/heif_security.cc",      "api/libheif/heif_encoding.cc", "api/libheif/heif_decoding.cc",
    "api/libheif/heif_image_handle.cc",   "api/libheif/heif_context.cc",       "api/libheif/heif_tiling.cc",   "api/libheif/heif_components.cc",
    "api/libheif/heif_uncompressed.cc",   "api/libheif/heif_text.cc",          "api/libheif/heif_omaf.cc",     "codecs/decoder.cc",
    "codecs/encoder.cc",                  "image-items/hevc.cc",               "codecs/hevc_boxes.cc",         "codecs/hevc_dec.cc",
    "codecs/hevc_enc.cc",                 "image-items/avif.cc",               "codecs/avif_enc.cc",           "codecs/avif_dec.cc",
    "codecs/avif_boxes.cc",               "image-items/jpeg.cc",               "codecs/jpeg_boxes.cc",         "codecs/jpeg_dec.cc",
    "codecs/jpeg_enc.cc",                 "image-items/jpeg2000.cc",           "codecs/jpeg2000_dec.cc",       "codecs/jpeg2000_enc.cc",
    "codecs/jpeg2000_boxes.cc",           "image-items/vvc.cc",                "codecs/vvc_dec.cc",            "codecs/vvc_enc.cc",
    "codecs/vvc_boxes.cc",                "image-items/avc.cc",                "codecs/avc_boxes.cc",          "codecs/avc_dec.cc",
    "codecs/avc_enc.cc",                  "image-items/mask_image.cc",         "image-items/image_item.cc",    "image-items/grid.cc",
    "image-items/overlay.cc",             "image-items/iden.cc",               "image-items/tiled.cc",         "color-conversion/colorconversion.cc",
    "color-conversion/rgb2yuv.cc",        "color-conversion/rgb2yuv_sharp.cc", "color-conversion/yuv2rgb.cc",  "color-conversion/rgb2rgb.cc",
    "color-conversion/monochrome.cc",     "color-conversion/hdr_sdr.cc",       "color-conversion/alpha.cc",    "color-conversion/chroma_sampling.cc",
    "color-conversion/bayer_bilinear.cc", "sequences/seq_boxes.cc",            "sequences/chunk.cc",           "sequences/track.cc",
    "sequences/track_visual.cc",          "sequences/track_metadata.cc",       "plugins/decoder_libde265.cc",  "plugins/encoder_mask.cc",
};

const jpeg_sources = [_][]const u8{
    "jcapimin.c",            "wrapper/jcapistd-8.c",  "wrapper/jcapistd-12.c", "wrapper/jcapistd-16.c",
    "wrapper/jccoefct-8.c",  "wrapper/jccoefct-12.c", "wrapper/jccolor-8.c",   "wrapper/jccolor-12.c",
    "wrapper/jccolor-16.c",  "wrapper/jcdctmgr-8.c",  "wrapper/jcdctmgr-12.c", "wrapper/jcdiffct-8.c",
    "wrapper/jcdiffct-12.c", "wrapper/jcdiffct-16.c", "jchuff.c",              "jcicc.c",
    "jcinit.c",              "jclhuff.c",             "wrapper/jclossls-8.c",  "wrapper/jclossls-12.c",
    "wrapper/jclossls-16.c", "wrapper/jcmainct-8.c",  "wrapper/jcmainct-12.c", "wrapper/jcmainct-16.c",
    "jcmarker.c",            "jcmaster.c",            "jcomapi.c",             "jcparam.c",
    "jcphuff.c",             "wrapper/jcprepct-8.c",  "wrapper/jcprepct-12.c", "wrapper/jcprepct-16.c",
    "wrapper/jcsample-8.c",  "wrapper/jcsample-12.c", "wrapper/jcsample-16.c", "jctrans.c",
    "jdapimin.c",            "wrapper/jdapistd-8.c",  "wrapper/jdapistd-12.c", "wrapper/jdapistd-16.c",
    "jdatadst.c",            "jdatasrc.c",            "wrapper/jdcoefct-8.c",  "wrapper/jdcoefct-12.c",
    "wrapper/jdcolor-8.c",   "wrapper/jdcolor-12.c",  "wrapper/jdcolor-16.c",  "wrapper/jddctmgr-8.c",
    "wrapper/jddctmgr-12.c", "wrapper/jddiffct-8.c",  "wrapper/jddiffct-12.c", "wrapper/jddiffct-16.c",
    "jdhuff.c",              "jdicc.c",               "jdinput.c",             "jdlhuff.c",
    "wrapper/jdlossls-8.c",  "wrapper/jdlossls-12.c", "wrapper/jdlossls-16.c", "wrapper/jdmainct-8.c",
    "wrapper/jdmainct-12.c", "wrapper/jdmainct-16.c", "jdmarker.c",            "jdmaster.c",
    "wrapper/jdmerge-8.c",   "wrapper/jdmerge-12.c",  "jdphuff.c",             "wrapper/jdpostct-8.c",
    "wrapper/jdpostct-12.c", "wrapper/jdpostct-16.c", "wrapper/jdsample-8.c",  "wrapper/jdsample-12.c",
    "wrapper/jdsample-16.c", "jdtrans.c",             "jerror.c",              "jfdctflt.c",
    "wrapper/jfdctfst-8.c",  "wrapper/jfdctfst-12.c", "wrapper/jfdctint-8.c",  "wrapper/jfdctint-12.c",
    "wrapper/jidctflt-8.c",  "wrapper/jidctflt-12.c", "wrapper/jidctfst-8.c",  "wrapper/jidctfst-12.c",
    "wrapper/jidctint-8.c",  "wrapper/jidctint-12.c", "wrapper/jidctred-8.c",  "wrapper/jidctred-12.c",
    "jmemmgr.c",             "jmemnobs.c",            "jpeg_nbits.c",          "wrapper/jquant1-8.c",
    "wrapper/jquant1-12.c",  "wrapper/jquant2-8.c",   "wrapper/jquant2-12.c",  "wrapper/jutils-8.c",
    "wrapper/jutils-12.c",   "wrapper/jutils-16.c",   "jaricom.c",             "jcarith.c",
    "jdarith.c",
};

/// The decoder of libwebp, with the SIMD files of each CPU: SSE2, SSE4.1,
/// AVX2, and NEON. A SIMD file for a CPU that the target lacks compiles to
/// an empty object, and dsp/cpu.c picks the others at run time.
const webp_sources = [_][]const u8{
    "dec/alpha_dec.c",                "dec/buffer_dec.c",             "dec/frame_dec.c",             "dec/idec_dec.c",
    "dec/io_dec.c",                   "dec/quant_dec.c",              "dec/tree_dec.c",              "dec/vp8_dec.c",
    "dec/vp8l_dec.c",                 "dec/webp_dec.c",               "dsp/alpha_processing.c",      "dsp/cpu.c",
    "dsp/dec.c",                      "dsp/dec_clip_tables.c",        "dsp/filters.c",               "dsp/lossless.c",
    "dsp/rescaler.c",                 "dsp/upsampling.c",             "dsp/yuv.c",                   "dsp/alpha_processing_sse2.c",
    "dsp/dec_sse2.c",                 "dsp/filters_sse2.c",           "dsp/lossless_sse2.c",         "dsp/rescaler_sse2.c",
    "dsp/upsampling_sse2.c",          "dsp/yuv_sse2.c",               "dsp/alpha_processing_neon.c", "dsp/dec_neon.c",
    "dsp/filters_neon.c",             "dsp/lossless_neon.c",          "dsp/rescaler_neon.c",         "dsp/upsampling_neon.c",
    "dsp/yuv_neon.c",                 "dsp/alpha_processing_sse41.c", "dsp/dec_sse41.c",             "dsp/lossless_sse41.c",
    "dsp/upsampling_sse41.c",         "dsp/yuv_sse41.c",              "dsp/lossless_avx2.c",         "utils/bit_reader_utils.c",
    "utils/color_cache_utils.c",      "utils/filters_utils.c",        "utils/huffman_utils.c",       "utils/palette.c",
    "utils/quant_levels_dec_utils.c", "utils/rescaler_utils.c",       "utils/random_utils.c",        "utils/thread_utils.c",
    "utils/utils.c",
};

fn vulkanC(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    // Android: the C headers come from the bionic of the NDK. With the
    // libc of Zig, translate-c of a Linux host reads the headers of glibc
    // of the host and fails (`gnu/stubs-32.h`).
    const ndk_inc: ?[2][]const u8 = if (target.result.abi.isAndroid()) ndkIncludes(b, target.result) else null;
    const tc = b.addTranslateC(.{ .root_source_file = b.path("src/render/vulkan_c.h"), .target = target, .optimize = optimize, .link_libc = ndk_inc == null });
    tc.addIncludePath(b.dependency("vulkan_headers", .{}).path("include"));
    if (ndk_inc) |dirs| {
        for (dirs) |d| tc.addSystemIncludePath(.{ .cwd_relative = d });
        // Bionic wants the API level, which the triple of translate-c
        // lacks: clang defines this macro from a versioned triple.
        tc.defineCMacro("__ANDROID_MIN_SDK_VERSION__", b.fmt("{d}", .{target.result.os.version_range.linux.android}));
    }
    return tc.createModule();
}

/// The folders of the C headers of the bionic of the NDK for `t`: the
/// common one and the one of the triple. Null with no NDK: `androidLink`
/// fails the build with the reason.
fn ndkIncludes(b: *std.Build, t: std.Target) ?[2][]const u8 {
    const ndk = b.graph.environ_map.get("ANDROID_NDK_HOME") orelse return null;
    const host = ndkHost(b) orelse return null;
    const inc = b.pathJoin(&.{ ndk, "toolchains", "llvm", "prebuilt", host, "sysroot", "usr", "include" });
    return .{ inc, b.pathJoin(&.{ inc, b.fmt("{s}-linux-android", .{@tagName(t.cpu.arch)}) }) };
}

/// The backends of one build of the ztk module, and the Vulkan renderer.
/// `cext`: the ztcl of the module has the C API of Tcl (libztk).
/// `tcl_api`: the Tcl C API level of the ztcl of libztk (`-Dtcl-api` of
/// ztcl, ztk#883).
const Config = struct { backends: []const u8, vulkan: bool, loop: bool = false, test_filters: []const []const u8 = &.{}, drop: []const u8 = "", ztcl_drop: []const u8 = "", cext: bool = false, heif: bool = false, tcl_api: []const u8 = "9.1" };

/// The full GUI backend of each platform: Wayland, X11, and the direct
/// backend with Vulkan on Linux, AppKit with Metal on macOS, and Win32
/// with Direct3D 12 on Windows. The Win32 backend has no flag: each
/// Windows build has it.
fn fullConfig(t: std.Target) Config {
    // Android draws with the CPU renderer into the native window (ztk#305).
    if (t.abi.isAndroid()) return .{ .backends = "android,headless", .vulkan = true };
    return switch (t.os.tag) {
        .linux => .{ .backends = "wayland,direct,headless", .vulkan = true },
        .macos => .{ .backends = "appkit,headless", .vulkan = false },
        .ios => .{ .backends = "uikit,headless", .vulkan = false },
        else => .{ .backends = "headless", .vulkan = false },
    };
}

/// The SPIR-V files of the Vulkan renderer. They are the same for each target.
const Shaders = struct { vert: std.Build.LazyPath, frag: std.Build.LazyPath, mesh_vert: std.Build.LazyPath, mesh_frag: std.Build.LazyPath, solid_vert: std.Build.LazyPath, solid_frag: std.Build.LazyPath, grad_vert: std.Build.LazyPath, grad_frag: std.Build.LazyPath, ramp_vert: std.Build.LazyPath, ramp_frag: std.Build.LazyPath };

/// The ztk module of one target and one configuration, with its ztcl.
const Built = struct {
    ztcl: *std.Build.Module,
    ztk: *std.Build.Module,
    libc: bool,
    use_llvm: bool,
    use_lld: bool,
};

/// `public`: other packages import the module as "ztk".
/// The pixel loops of the CPU renderer (src/render/raster/raster.zig), a
/// module of its own so that the web build can make it ReleaseFast.
fn rasterModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const m = b.createModule(.{ .root_source_file = b.path("src/render/raster/raster.zig"), .target = target, .optimize = optimize });
    m.addImport("prim_lanes", primLanesModule(b, target, optimize));
    return m;
}

fn primLanesModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return b.createModule(.{ .root_source_file = primLanes(b), .target = target, .optimize = optimize });
}

var prim_lanes: ?std.Build.LazyPath = null;

/// The primitives of the integer raster spec for the CPU: tools/prim-gen
/// compiles the QPU shaders of src/render/raster/shaders/ to Zig with the
/// shader compiler of ztcl (docs/dev/raster-spec.md).
fn primLanes(b: *std.Build) std.Build.LazyPath {
    if (prim_lanes) |p| return p;
    const host = b.graph.host;
    const gen = b.addExecutable(.{ .name = "prim-gen", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/prim-gen/main.zig"),
        .target = host,
        .optimize = .debug,
        .imports = &.{.{ .name = "ztcl", .module = b.dependency("ztcl", .{ .target = host, .optimize = .debug }).module("ztcl") }},
    }) });
    const run = b.addRunArtifact(gen);
    const out = run.addOutputFileArg("prim_lanes.zig");
    run.addDirectoryArg(b.path("src/render/raster/shaders"));
    prim_lanes = out;
    return out;
}

fn addZtk(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, cfg: Config, shaders: Shaders, public: bool) Built {
    const ztcl = if (cfg.cext)
        b.dependency("ztcl", .{ .target = target, .optimize = optimize, .drop = cfg.ztcl_drop, .cext = true, .@"tcl-api" = cfg.tcl_api }).module("ztcl")
    else
        b.dependency("ztcl", .{ .target = target, .optimize = optimize, .drop = cfg.ztcl_drop }).module("ztcl");
    const is_linux = target.result.os.tag == .linux;
    const is_macos = target.result.os.tag == .macos;
    // The Wayland and X11 code exists for Linux only.
    const wayland_on = is_linux and !target.result.abi.isAndroid() and std.mem.indexOf(u8, cfg.backends, "wayland") != null;
    // The AppKit backend links the frameworks through the text stubs in
    // `src/sys/macos-stubs`, so a build on each host has it.
    const appkit_on = is_macos and std.mem.indexOf(u8, cfg.backends, "appkit") != null;
    // The UIKit backend links the frameworks of the iOS SDK of Xcode.
    const uikit_on = target.result.os.tag == .ios and std.mem.indexOf(u8, cfg.backends, "uikit") != null;
    const vulkan_on = cfg.vulkan;
    const opts = b.addOptions();
    opts.addOptionPathUntracked("repo_root", b.path("."));
    opts.addOption(bool, "vulkan", vulkan_on);
    opts.addOption([]const u8, "drop", cfg.drop);
    opts.addOption(bool, "wayland", wayland_on);
    opts.addOption(bool, "appkit", appkit_on);
    opts.addOption(bool, "uikit", uikit_on);
    const android_on = target.result.abi.isAndroid() and std.mem.indexOf(u8, cfg.backends, "android") != null;
    opts.addOption(bool, "android", android_on);
    // The decoders of JPEG and WebP need a C library: each native target
    // has one.
    const codecs_on = target.result.os.tag != .freestanding;
    opts.addOption(bool, "image_codecs", codecs_on);
    const heif_on = codecs_on and cfg.heif;
    opts.addOption(bool, "heif", heif_on);
    opts.addOption([]const []const u8, "test_filters", cfg.test_filters);
    opts.addOption([]const u8, "version", @import("build.zig.zon").version);
    opts.addOption([]const u8, "commit", commitOption(b));
    // The public key of the signature of the manifests of the runtimes
    // (`ztk runtime`, src/bundle/runtimes.zig): -Druntime-key=HEX, else
    // src/bundle/runtime-key.txt. With no key, ztk installs no runtime.
    opts.addOption([]const u8, "runtime_key", runtimeKey(b));

    const mod_opts: std.Build.Module.CreateOptions = .{
        .root_source_file = b.path("src/ztk.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ztcl", .module = ztcl }},
    };
    const ztk = if (public) b.addModule("ztk", mod_opts) else b.createModule(mod_opts);
    ztk.addOptions("build_options", opts);
    ztk.addImport("raster", rasterModule(b, target, optimize));
    // A Debug build links the pixel loops of the CPU renderer as a library
    // in ReleaseFast: in Debug they drew a frame of 1877 by 2115 pixels in
    // about 350 ms, five to seven times the time of ReleaseSafe (ztk#881).
    const raster_lib_on = optimize == .debug and target.result.os.tag != .freestanding;
    opts.addOption(bool, "raster_lib", raster_lib_on);
    if (raster_lib_on) {
        const raster_lib = b.addLibrary(.{ .name = "ztk-raster", .linkage = .static, .root_module = b.createModule(.{
            .root_source_file = b.path("src/render/raster/export.zig"),
            .target = target,
            .optimize = .fast,
            .pic = true,
        }) });
        raster_lib.root_module.addImport("prim_lanes", primLanesModule(b, target, .fast));
        ztk.linkLibrary(raster_lib);
    }
    if (vulkan_on) {
        // The Vulkan loader opens at run time. The headers come from a pinned package, and the
        // shaders compile with glslc (package shaderc).
        ztk.link_libc = true;
        ztk.addIncludePath(b.dependency("vulkan_headers", .{}).path("include"));
        ztk.addImport("vulkan_c", vulkanC(b, target, optimize));
        addElfShim(b, ztk, target);
        ztk.addAnonymousImport("quad_vert_spv", .{ .root_source_file = shaders.vert });
        ztk.addAnonymousImport("quad_frag_spv", .{ .root_source_file = shaders.frag });
        ztk.addAnonymousImport("mesh_vert_spv", .{ .root_source_file = shaders.mesh_vert });
        ztk.addAnonymousImport("mesh_frag_spv", .{ .root_source_file = shaders.mesh_frag });
        ztk.addAnonymousImport("solid_vert_spv", .{ .root_source_file = shaders.solid_vert });
        ztk.addAnonymousImport("solid_frag_spv", .{ .root_source_file = shaders.solid_frag });
        ztk.addAnonymousImport("grad_vert_spv", .{ .root_source_file = shaders.grad_vert });
        ztk.addAnonymousImport("grad_frag_spv", .{ .root_source_file = shaders.grad_frag });
        ztk.addAnonymousImport("ramp_vert_spv", .{ .root_source_file = shaders.ramp_vert });
        ztk.addAnonymousImport("ramp_frag_spv", .{ .root_source_file = shaders.ramp_frag });
    }
    if (android_on) {
        ztk.link_libc = true;
    }
    if (appkit_on) {
        ztk.link_libc = true;
        ztk.addLibraryPath(b.path("src/sys/macos-stubs/usr/lib"));
        ztk.addFrameworkPath(b.path("src/sys/macos-stubs/Frameworks"));
        ztk.linkSystemLibrary("objc", .{});
        ztk.linkFramework("Foundation", .{});
        ztk.linkFramework("Metal", .{});
        ztk.linkFramework("QuartzCore", .{});
        ztk.linkFramework("CoreGraphics", .{});
        ztk.linkFramework("CoreText", .{});
        ztk.linkFramework("AppKit", .{});
        // The hot keys of `ztk::hotkey` (src/platform/macos/machotkey.zig).
        ztk.linkFramework("Carbon", .{});
    }
    if (uikit_on) {
        const sdk = std.zig.system.darwin.getSdk(b.allocator, b.graph.io, &target.result) orelse
            @panic("the UIKit backend needs the iOS SDK of Xcode: set DEVELOPER_DIR to the Developer folder of Xcode");
        if (target.result.abi != .simulator) {
            const own = arm64Sdk(b, sdk);
            ztk.addSystemFrameworkPath(.{ .cwd_relative = b.pathJoin(&.{ own, "System/Library/Frameworks" }) });
            ztk.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ own, "usr/lib" }) });
        }
        ztk.addSystemFrameworkPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "System/Library/Frameworks" }) });
        ztk.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/lib" }) });
        ztk.link_libc = true;
        ztk.linkSystemLibrary("objc", .{});
        for ([_][]const u8{ "Foundation", "CoreFoundation", "UIKit", "PhotosUI", "UniformTypeIdentifiers", "Metal", "QuartzCore", "CoreGraphics", "CoreText", "ImageIO" }) |f| ztk.linkFramework(f, .{});
    }
    if (codecs_on) {
        ztk.link_libc = true;
        ztk.linkLibrary(imageCodecs(b, target, optimize));
        if (heif_on) if (heifCodec(b, target, optimize)) |lib| ztk.linkLibrary(lib);
    }
    // HEIC goes through ImageIO on macOS (src/base/codecs/heif_apple.zig),
    // linked through the stubs, so a build with no AppKit has it too.
    if (is_macos) {
        ztk.link_libc = true;
        if (!appkit_on) ztk.addFrameworkPath(b.path("src/sys/macos-stubs/Frameworks"));
        for ([_][]const u8{ "CoreFoundation", "CoreGraphics", "ImageIO" }) |f| ztk.linkFramework(f, .{});
    }
    ztk.addAnonymousImport("inter_regular", .{ .root_source_file = b.path("assets/fonts/Inter-Regular.ttf") });
    ztk.addAnonymousImport("inter_bold", .{ .root_source_file = b.path("assets/fonts/Inter-Bold.ttf") });
    ztk.addAnonymousImport("mono_variable", .{ .root_source_file = b.path("assets/fonts/JetBrainsMonoVariable.ttf") });
    ztk.addAnonymousImport("symbols_font", .{ .root_source_file = b.path("assets/fonts/ztkSymbols-Regular.ttf") });
    // Only the tests read the static regular face of JetBrains Mono.
    ztk.addAnonymousImport("mono_regular", .{ .root_source_file = b.path("assets/fonts/JetBrainsMono-Regular.ttf") });
    // The program has the variable face. Only the tests read the two
    // static faces, to compare (docs/dev/variable-fonts.md).
    ztk.addAnonymousImport("inter_variable", .{ .root_source_file = b.path("assets/fonts/InterVariable.ttf") });
    // The pixel font of the theme Pixel (src/themes/themes.zig).
    ztk.addAnonymousImport("pixel_font", .{ .root_source_file = b.path("assets/fonts/PressStart2P-Regular.ttf") });
    // The faces of Courier, Helvetica, and Times in the Tk themes
    // (src/text/font.zig): Liberation, in assets/fonts as Inter is.
    for (tk_font_files) |tf| ztk.addAnonymousImport(tf[0], .{ .root_source_file = b.path(b.pathJoin(&.{ "assets/fonts", tf[1] })) });
    // The emoji of the on-screen keyboard (src/osk/emoji.zig).
    ztk.addAnonymousImport("emoji_table", .{ .root_source_file = emojiTable(b) });

    // Android links bionic of the NDK, and its binaries link with LLVM and LLD (`androidLink`).
    const libc_on = vulkan_on or appkit_on or uikit_on or target.result.abi.isAndroid();
    // The self-hosted backend covers x86-64 Linux. Each other target uses LLVM.
    const use_llvm = libc_on or !is_linux or target.result.cpu.arch != .x86_64;
    return .{
        .ztcl = ztcl,
        .ztk = ztk,
        .libc = libc_on,
        .use_llvm = use_llvm,
        // Zig links Mach-O files with its own linker.
        .use_lld = use_llvm and target.result.ofmt != .macho,
    };
}

/// The libraries and frameworks of the UIKit backend that the iOS SDK
/// gives as text stubs (`.tbd`).
const ios_stubs = [_][]const u8{
    "usr/lib/libSystem.B.tbd",
    "usr/lib/libobjc.A.tbd",
    "System/Library/Frameworks/Foundation.framework/Foundation.tbd",
    "System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd",
    "System/Library/Frameworks/UIKit.framework/UIKit.tbd",
    "System/Library/Frameworks/Metal.framework/Metal.tbd",
    "System/Library/Frameworks/QuartzCore.framework/QuartzCore.tbd",
    "System/Library/Frameworks/CoreGraphics.framework/CoreGraphics.tbd",
    "System/Library/Frameworks/CoreText.framework/CoreText.tbd",
};

/// The iOS 27 SDK gives the stubs of the system for `arm64e-ios` only.
/// The linker of Apple links an `arm64` program against them, and the
/// linker of Zig accepts only a stub that names the target of the program.
/// So the device build gets an SDK folder of its own in the cache, made
/// when the build is configured: copies of the stubs with `arm64-ios`
/// added to each list of targets, and the headers of the SDK. Gives the
/// path of that folder.
fn arm64Sdk(b: *std.Build, sdk: []const u8) []const u8 {
    const io = b.graph.io;
    // The configure step runs in the folder of build.zig.
    const here = std.process.currentPathAlloc(io, b.allocator) catch @panic("no current folder");
    const dir = b.pathJoin(&.{ here, ".zig-cache", "ios-arm64-sdk" });
    const cwd = std.Io.Dir.cwd();
    // The settings of the SDK, which the linker of Zig reads for its version.
    const settings = cwd.readFileAlloc(io, b.pathJoin(&.{ sdk, "SDKSettings.json" }), b.allocator, .limited(1 << 20)) catch @panic("the iOS SDK has no SDKSettings.json");
    cwd.createDirPath(io, dir) catch @panic("cannot make the folder of the iOS stubs");
    cwd.writeFile(io, .{ .sub_path = b.pathJoin(&.{ dir, "SDKSettings.json" }), .data = settings }) catch @panic("cannot write SDKSettings.json");
    for (ios_stubs ++ [_][]const u8{ "usr/lib/libSystem.tbd", "usr/lib/libobjc.tbd" }) |rel| {
        const text = cwd.readFileAlloc(io, b.pathJoin(&.{ sdk, rel }), b.allocator, .limited(64 << 20)) catch continue;
        const fixed = std.mem.replaceOwned(u8, b.allocator, text, "[ arm64e-ios,", "[ arm64-ios, arm64e-ios,") catch @panic("OOM");
        const out = b.pathJoin(&.{ dir, rel });
        cwd.createDirPath(io, std.fs.path.dirname(out).?) catch @panic("cannot make the folder of the iOS stubs");
        cwd.writeFile(io, .{ .sub_path = out, .data = fixed }) catch @panic("cannot write an iOS stub");
    }
    const libc = b.fmt(
        \\include_dir={0s}/usr/include
        \\sys_include_dir={0s}/usr/include
        \\crt_dir={1s}/usr/lib
        \\msvc_lib_dir=
        \\kernel32_lib_dir=
        \\gcc_dir=
        \\darwin_sdk_dir={1s}
        \\
    , .{ sdk, dir });
    cwd.writeFile(io, .{ .sub_path = b.pathJoin(&.{ dir, "libc.txt" }), .data = libc }) catch @panic("cannot write libc.txt");
    return dir;
}

/// A project folder of examples/: its name, and its .tcl and .css files,
/// one path for each line, from the folder.
const ExampleFolder = struct { name: []const u8, files: []const u8 };

/// The folders of examples/ with a main.tcl, for the web build.
fn exampleFolders(b: *std.Build) []const ExampleFolder {
    const io = b.graph.io;
    var out: std.ArrayListUnmanaged(ExampleFolder) = .empty;
    var top = b.root.root_dir.handle.openDir(io, b.root.joinString(b.allocator, "examples") catch @panic("OOM"), .{ .iterate = true }) catch return &.{};
    defer top.close(io);
    var it = top.iterate();
    while (it.next(io) catch null) |e| {
        if (e.kind != .directory) continue;
        var dir = top.openDir(io, e.name, .{ .iterate = true }) catch continue;
        defer dir.close(io);
        dir.access(io, "main.tcl", .{}) catch continue;
        var text: std.ArrayListUnmanaged(u8) = .empty;
        var w = dir.walk(b.allocator) catch @panic("OOM");
        defer w.deinit();
        while (w.next(io) catch null) |f| {
            if (f.kind != .file) continue;
            const ext = std.fs.path.extension(f.path);
            if (!std.mem.eql(u8, ext, ".tcl") and !std.mem.eql(u8, ext, ".css")) continue;
            text.appendSlice(b.allocator, f.path) catch @panic("OOM");
            text.append(b.allocator, '\n') catch @panic("OOM");
        }
        out.append(b.allocator, .{ .name = b.dupe(e.name), .files = text.items }) catch @panic("OOM");
    }
    return out.items;
}

/// The table of the areas of the unit tests: lines of `AREA PATH ...`.
const test_areas = @embedFile("src/tests/areas.txt");

/// The areas of each `-Dtest-group`. Group 5 has the tests of the C ABI,
/// which compile src/abi.zig and the generated code of src/abi_export.zig.
/// The first group has each area that the others do not name.
const area_groups = [_][]const u8{
    "",
    "bundle,platform,mobile,a11y,desk,app",
    "text,draw,image,render,anim,event,debug,core",
    "layout,button,scale,entry,listbox,menu,textw,ttk,treeview,canvas,terminal,webview,lifetime",
    "api",
};

fn groupAreas(b: *std.Build, group: u8) []const u8 {
    if (group > area_groups.len) std.process.fatal("-Dtest-group must be 1 to {d}", .{area_groups.len});
    if (group > 1) return area_groups[group - 1];
    var out: std.ArrayList(u8) = .empty;
    var it = areaRows();
    while (it.next()) |row| {
        if (listHas(out.items, row.area)) continue;
        for (area_groups[1..]) |g| {
            if (listHas(g, row.area)) break;
        } else out.print(b.allocator, "{s},", .{row.area}) catch @panic("OOM");
    }
    return out.items;
}

fn listHas(list: []const u8, name: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, list, ',');
    while (it.next()) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}

const AreaRow = struct { area: []const u8, path: []const u8 };

/// Each pair of an area and a path of the table.
const AreaRows = struct {
    lines: std.mem.TokenIterator(u8, .scalar),
    area: []const u8 = "",
    words: std.mem.TokenIterator(u8, .any),

    fn next(r: *AreaRows) ?AreaRow {
        while (true) {
            if (r.words.next()) |path| return .{ .area = r.area, .path = path };
            const line = r.lines.next() orelse return null;
            if (line[0] == '#') continue;
            r.words = std.mem.tokenizeAny(u8, line, " \t\r");
            r.area = r.words.next() orelse continue;
            // `also AREA PATH ...` and `indirect PATH ...` are only for
            // tools/test.tcl.
            if (std.mem.eql(u8, r.area, "also") or std.mem.eql(u8, r.area, "indirect")) r.words.index = r.words.buffer.len;
        }
    }
};

fn areaRows() AreaRows {
    return .{ .lines = std.mem.tokenizeScalar(u8, test_areas, '\n'), .words = std.mem.tokenizeAny(u8, "", " ") };
}

/// The area of a file of src/: the one of the longest path of the table
/// that fits it.
fn areaOf(file: []const u8) ?[]const u8 {
    var best: ?AreaRow = null;
    var it = areaRows();
    while (it.next()) |row| {
        const fits = if (std.mem.endsWith(u8, row.path, "/")) std.mem.startsWith(u8, file, row.path) else std.mem.eql(u8, file, row.path);
        if (fits and (best == null or row.path.len > best.?.path.len)) best = row;
    }
    return if (best) |r| r.area else null;
}

/// The filters of the compiler for the tests of a list of areas. The name
/// of a test starts with the path of its file, so `tests.menu.test.`
/// selects the tests of src/tests/menu.zig. The compiler looks for the text
/// at each place of a name, so `pi.test.` also selects the tests of
/// src/tests/api.zig: an area can have a few tests of another one.
fn areaFilters(b: *std.Build, list: []const u8) []const []const u8 {
    var names = std.mem.tokenizeScalar(u8, list, ',');
    while (names.next()) |name| {
        var it = areaRows();
        while (it.next()) |row| {
            if (std.mem.eql(u8, row.area, name)) break;
        } else std.process.fatal("-Dtest-area: src/tests/areas.txt has no area \"{s}\"", .{name});
    }
    const io = b.graph.io;
    var out: std.ArrayList([]const u8) = .empty;
    var top = b.root.root_dir.handle.openDir(io, b.root.joinString(b.allocator, "src") catch @panic("OOM"), .{ .iterate = true }) catch @panic("cannot open src");
    defer top.close(io);
    // A new file in a folder runs this function again.
    b.dependOnDirectoryMetadata(b.path("src"));
    var w = top.walk(b.allocator) catch @panic("OOM");
    defer w.deinit();
    while (w.next(io) catch @panic("cannot read src")) |f| {
        const path = b.fmt("src/{s}", .{f.path});
        std.mem.replaceScalar(u8, path, '\\', '/');
        if (f.kind == .directory) b.dependOnDirectoryMetadata(b.path(path));
        if (f.kind != .file or !std.mem.endsWith(u8, path, ".zig")) continue;
        if (!listHas(list, areaOf(path) orelse continue)) continue;
        // The raster is the root of a module, whose names start there.
        const raster = "src/render/raster/";
        const from: usize = if (std.mem.startsWith(u8, path, raster)) raster.len else "src/".len;
        const name = path[from .. path.len - ".zig".len];
        std.mem.replaceScalar(u8, name, '/', '.');
        out.append(b.allocator, b.fmt("{s}.test.", .{name})) catch @panic("OOM");
    }
    // The compiler takes an empty list as each test.
    if (out.items.len == 0) std.process.fatal("-Dtest-area: no file in \"{s}\"", .{list});
    return out.items;
}

/// The `ztk` program of one target.
fn addProgram(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, cfg: Config, strip: ?bool, shaders: Shaders) *std.Build.Step.Compile {
    const m = addZtk(b, target, optimize, cfg, shaders, false);
    const exe = b.addExecutable(.{ .name = "ztk", .use_llvm = m.use_llvm, .use_lld = m.use_lld, .root_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip,
        .link_libc = m.libc,
        .imports = &.{
            .{ .name = "ztcl", .module = m.ztcl },
            .{ .name = "ztk", .module = m.ztk },
        },
    }) });
    // Space after the load commands, for the code signature that
    // `ztk bundle --target` adds to a Mach-O file.
    if (target.result.os.tag == .macos) exe.headerpad_size = 0x1000;
    // `-Dloop`: the incremental compile of Zig, for `zig build --watch`.
    // Only this program: a tool of the build that it links incrementally
    // stays open, and its run fails with FileBusy.
    if (cfg.loop and !m.use_llvm) exe.incremental = true;
    // The controls of version 6, the DPI, and UTF-8 for the ztk program
    // on Windows, as an app of `ztk bundle` gets them.
    if (target.result.os.tag == .windows) exe.win32_manifest = b.path("packaging/windows/ztk.manifest");
    // An iOS device: the libc of the SDK folder of `arm64Sdk`.
    if (target.result.os.tag == .ios and target.result.abi != .simulator and m.libc) {
        if (std.zig.system.darwin.getSdk(b.allocator, b.graph.io, &target.result)) |sdk|
            exe.setLibCFile(.{ .cwd_relative = b.pathJoin(&.{ arm64Sdk(b, sdk), "libc.txt" }) });
    }
    return exe;
}

const features_table = @import("src/features_table.zig");

const Drop = struct { ztk: []const u8, ztcl: []const u8 };

/// Splits a drop list: the names of src/features_table.zig stay in ztk,
/// and the rest go to ztcl, whose build checks them. A kept terminal
/// keeps the `vt` module of ztcl.
fn splitDrop(b: *std.Build, list: []const u8) Drop {
    var ztk_list: std.ArrayList(u8) = .empty;
    var ztcl_list: std.ArrayList(u8) = .empty;
    const keep_vt = !features_table.listHas(list, "terminal");
    var parts = std.mem.tokenizeScalar(u8, list, ',');
    while (parts.next()) |p| {
        const into = if (features_table.index(p) != null) &ztk_list else &ztcl_list;
        if (into == &ztcl_list and keep_vt and std.mem.eql(u8, p, "vt")) continue;
        if (into.items.len > 0) into.append(b.allocator, ',') catch @panic("OOM");
        into.appendSlice(b.allocator, p) catch @panic("OOM");
    }
    return .{ .ztk = ztk_list.items, .ztcl = ztcl_list.items };
}

/// The libraries of a Tcl and Tk level of libztk (ztk#883): the names
/// that `_tkinter` links, and the version macros of tk.h.
const TkLevel = struct { tcl: []const u8, tk: []const u8, major: []const u8, minor: []const u8, serial: []const u8, patch: []const u8 };

fn tkLevel(api: []const u8, os: std.Target.Os.Tag) ?TkLevel {
    const win = os == .windows;
    if (std.mem.eql(u8, api, "8.6")) return .{ .tcl = if (win) "tcl86t" else "tcl8.6", .tk = if (win) "tk86t" else "tk8.6", .major = "8", .minor = "6", .serial = "16", .patch = "8.6.16" };
    if (std.mem.eql(u8, api, "9.0")) return .{ .tcl = if (win) "tcl90" else "tcl9.0", .tk = if (win) "tcl9tk90" else "tcl9tk9.0", .major = "9", .minor = "0", .serial = "4", .patch = "9.0.4" };
    if (std.mem.eql(u8, api, "9.1")) return .{ .tcl = if (win) "tcl91" else "tcl9.1", .tk = if (win) "tcl9tk91" else "tcl9tk9.1", .major = "9", .minor = "1", .serial = "0", .patch = "9.1.0" };
    return null;
}

/// tk.h of libztk with the version macros of the level `l`. The file in
/// packaging/libztk/include has the macros of 8.6.
fn tkHeader(b: *std.Build, l: TkLevel) std.Build.LazyPath {
    var text: []const u8 = @embedFile("packaging/libztk/include/tk.h");
    const lines = [_][2][]const u8{
        .{ "#define TK_MAJOR_VERSION 8", b.fmt("#define TK_MAJOR_VERSION {s}", .{l.major}) },
        .{ "#define TK_MINOR_VERSION 6", b.fmt("#define TK_MINOR_VERSION {s}", .{l.minor}) },
        .{ "#define TK_RELEASE_SERIAL 16", b.fmt("#define TK_RELEASE_SERIAL {s}", .{l.serial}) },
        .{ "#define TK_VERSION \"8.6\"", b.fmt("#define TK_VERSION \"{s}.{s}\"", .{ l.major, l.minor }) },
        .{ "#define TK_PATCH_LEVEL \"8.6.16\"", b.fmt("#define TK_PATCH_LEVEL \"{s}\"", .{l.patch}) },
    };
    for (lines) |r| {
        if (std.mem.count(u8, text, r[0]) != 1) @panic("packaging/libztk/include/tk.h: each version macro of 8.6 must be there once");
        text = std.mem.replaceOwned(u8, b.allocator, text, r[0], r[1]) catch @panic("OOM");
    }
    return b.addWriteFiles().add("tk.h", text);
}

/// `zig build libztk` (ztk#223): libtcl9.1 with ztcl and ztk, and a small
/// libtcl9tk9.1 with the Tk names, for Python's `_tkinter` and other
/// programs that link Tk (ztk#2368). `-Dtcl-api=8.6` or `9.0` builds the
/// libraries of that
/// level (ztk#883). `docs/python-tkinter.md` has the steps.
fn addLibztk(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, cfg: Config, strip: ?bool, shaders: Shaders) void {
    const step = b.step("libztk", "Build libztk: the Tcl and Tk libraries of -Dtcl-api (libtcl9.1 and libtcl9tk9.1, tcl91.dll and tcl9tk91.dll by default) for Python's tkinter");
    const os = target.result.os.tag;
    if (os != .linux and os != .macos and os != .windows) {
        step.dependOn(&b.addFail("libztk builds for Linux, macOS, and Windows only for now").step);
        return;
    }
    const level = tkLevel(cfg.tcl_api, os) orelse {
        step.dependOn(&b.addFail("-Dtcl-api must be 8.6, 9.0, or 9.1").step);
        return;
    };
    // lld links ELF and COFF; the linker of Zig links Mach-O.
    const lld = os != .macos;
    const tcl_name = level.tcl;
    const tk_name = level.tk;
    var lcfg = cfg;
    lcfg.cext = true;
    const m = addZtk(b, target, optimize, lcfg, shaders, false);
    // The C ABI from api-gen: the files of bindings/ in a folder of the
    // cache. The run reads folders, which the cache does not watch, so it
    // runs in each build; it takes less than a second.
    const gen_run = b.addRunArtifact(apiGen(b, cfg, shaders));
    gen_run.addDirectoryArg(b.path("bindings"));
    gen_run.addDirectoryArg(b.path("src"));
    gen_run.addDirectoryArg(b.path("tools/api-gen/templates"));
    const c_abi = gen_run.addOutputDirectoryArg("bindings");
    gen_run.has_side_effects = true;
    const lib = b.addLibrary(.{
        .name = tcl_name,
        .linkage = .dynamic,
        .use_llvm = true,
        .use_lld = lld,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/libztk.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .pic = true,
            .strip = strip,
            .imports = &.{
                .{ .name = "ztcl", .module = m.ztcl },
                .{ .name = "ztk", .module = m.ztk },
            },
        }),
    });
    // A program finds the libraries through its run path (`ztk sdk env`):
    // on macOS each library names itself @rpath/NAME, and libtk finds
    // libtcl in its own folder.
    // A native build adds each library folder, such as the stubs of
    // macOS, to the run path, unless each_lib_rpath is off (ztk#2382).
    lib.each_lib_rpath = false;
    if (os == .macos) {
        lib.install_name = b.fmt("@rpath/lib{s}.dylib", .{tcl_name});
        lib.headerpad_size = 0x1000;
    }
    step.dependOn(&b.addInstallArtifact(lib, .{}).step);
    // ztk.h of the native C ABI, and its headers in ztk/.
    step.dependOn(&b.addInstallFileWithDir(c_abi.path(b, "c/ztk.h"), .header, "ztk.h").step);
    step.dependOn(&b.addInstallDirectory(.{ .source_dir = c_abi.path(b, "c/ztk"), .install_dir = .header, .install_subdir = "ztk" }).step);
    // libtk8.6.so: the Tk names, each a jump into libtcl8.6.so.
    const tk = b.addLibrary(.{ .name = tk_name, .linkage = .dynamic, .use_llvm = true, .use_lld = lld, .root_module = b.createModule(.{
        .root_source_file = b.path("src/libztk_tk.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .strip = strip,
    }) });
    // linkLibrary adds the folder of libtcl in .zig-cache to the run path
    // of libtk. The file of libtcl links with no run path (ztk#2382).
    tk.root_module.addObjectFile(lib.getEmittedBin());
    tk.each_lib_rpath = false;
    if (os == .macos) {
        tk.install_name = b.fmt("@rpath/lib{s}.dylib", .{tk_name});
        tk.root_module.addRPathSpecial("@loader_path");
    } else if (os == .linux) tk.root_module.addRPathSpecial("$ORIGIN");
    step.dependOn(&b.addInstallArtifact(tk, .{}).step);
    // tk.h of the part of the Tk API that libztk has, beside the headers
    // of Tcl from the kit of ztcl.
    step.dependOn(&b.addInstallFileWithDir(tkHeader(b, level), .header, "tk.h").step);
    // The headers of Tcl of the level, from the package of ztcl: 9.1 or
    // 8.6. 9.0 has none of its own; a program of 9.0 uses those of 9.1.
    const tcl_inc = if (std.mem.eql(u8, level.major, "8")) "packaging/libztcl/include" else "packaging/libztcl/include9.1";
    step.dependOn(&b.addInstallDirectory(.{ .source_dir = b.dependency("ztcl", .{}).path(tcl_inc), .install_dir = .header, .install_subdir = "" }).step);
    // lib/pkgconfig/ztk.pc: the Go binding links through pkg-config
    // (ztk#1854), so a local build is PKG_CONFIG_PATH=zig-out/lib/pkgconfig.
    const rpath = if (os == .windows) "" else " -Wl,-rpath,${libdir}";
    const pc = b.addWriteFiles().add("ztk.pc", b.fmt(
        \\prefix=${{pcfiledir}}/../..
        \\libdir=${{prefix}}/lib
        \\includedir=${{prefix}}/include
        \\
        \\Name: ztk
        \\Description: Tk on ztcl: the C ABI of ztk and the C API of Tcl and Tk, a local build
        \\Version: {s}
        \\URL: https://beetlebug.org/ztk/
        \\Libs: -L${{libdir}}{s} -l{s} -l{s}
        \\Cflags: -I${{includedir}}{s}
        \\
    , .{ @import("build.zig.zon").version, rpath, tk_name, tcl_name, if (std.mem.eql(u8, level.major, "9")) " -DZTK_TCL9" else "" }));
    step.dependOn(&b.addInstallFileWithDir(pc, .lib, "pkgconfig/ztk.pc").step);
}

/// api-gen (tools/api-gen/) for the host, in Debug: one program for each
/// build.
var api_gen: ?*std.Build.Step.Compile = null;

var emoji_table: ?std.Build.LazyPath = null;

/// The emoji table of the on-screen keyboard: tools/emoji-gen writes it
/// from the Unicode file assets/unicode/emoji-test.txt (ztk#2430).
fn emojiTable(b: *std.Build) std.Build.LazyPath {
    if (emoji_table) |t| return t;
    const gen = b.addExecutable(.{ .name = "emoji-gen", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/emoji-gen/main.zig"),
        .target = b.graph.host,
        .optimize = .debug,
    }) });
    const run = b.addRunArtifact(gen);
    run.addFileArg(b.path("assets/unicode/emoji-test.txt"));
    const out = run.addOutputFileArg("emoji_table.zig");
    emoji_table = out;
    return out;
}

fn apiGen(b: *std.Build, cfg: Config, shaders: Shaders) *std.Build.Step.Compile {
    if (api_gen) |g| return g;
    const host = b.graph.host;
    const m = addZtk(b, host, .debug, cfg, shaders, false);
    const gen = b.addExecutable(.{ .name = "api-gen", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/api-gen/main.zig"),
        .target = host,
        .optimize = .debug,
        .imports = &.{ .{ .name = "ztk", .module = m.ztk }, .{ .name = "ztcl", .module = m.ztcl } },
    }) });
    api_gen = gen;
    return gen;
}

/// `zig build bindings`: writes the Go, Rust, and C files of the bindings
/// (bindings/) and bindings/langs.json from `src/api/` with
/// tools/api-gen/. The files are not in git (ztk#2327): the tests of the
/// bindings, the docs build, and the tag of a release run this step.
fn addBindings(b: *std.Build, cfg: Config, shaders: Shaders) void {
    const step = b.step("bindings", "Write the Go, Rust, and C files of the bindings from src/api/");
    const gen = apiGen(b, cfg, shaders);
    // The tests of api-gen, such as the rules of the names of the API
    // (tools/api-gen/style.zig).
    const tests = b.addTest(.{ .name = "api-gen-test", .root_module = gen.root_module });
    step.dependOn(&b.addRunArtifact(tests).step);
    const run = b.addRunArtifact(gen);
    run.addDirectoryArg(b.path("bindings"));
    run.addDirectoryArg(b.path("src"));
    run.addDirectoryArg(b.path("tools/api-gen/templates"));
    run.has_side_effects = true;
    step.dependOn(&run.step);
}

/// `zig build widget-examples`: the program ztk-widget-examples, with the
/// Zig version of each example of the widget pages
/// (examples/widgets/zig/main.zig lists them). `ztk-widget-examples NAME`
/// runs the example NAME. tools/widget-langs.tcl builds and checks it.
fn addWidgetExamples(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, m: Built) void {
    const exe = b.addExecutable(.{ .name = "ztk-widget-examples", .use_llvm = m.use_llvm, .use_lld = m.use_lld, .root_module = b.createModule(.{
        .root_source_file = b.path("examples/widgets/zig/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = m.libc,
        .imports = &.{.{ .name = "ztk", .module = m.ztk }},
    }) });
    b.step("widget-examples", "Build the Zig examples of the widget pages (examples/widgets/zig/)").dependOn(&b.addInstallArtifact(exe, .{}).step);
}

/// `zig build doc-snippets -Ddoc-snippets=FILE`: compiles the file of the
/// Zig snippets of the docs that tools/doc-snippets.tcl writes.
fn addDocSnippets(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, m: Built) void {
    const step = b.step("doc-snippets", "Compile the Zig snippets of the docs (tools/doc-snippets.tcl)");
    const file = b.option([]const u8, "doc-snippets", "The file of tools/doc-snippets.tcl") orelse return;
    const exe = b.addExecutable(.{ .name = "ztk-doc-snippets", .use_llvm = m.use_llvm, .use_lld = m.use_lld, .root_module = b.createModule(.{
        .root_source_file = .{ .cwd_relative = file },
        .target = target,
        .optimize = optimize,
        .link_libc = m.libc,
        .imports = &.{.{ .name = "ztk", .module = m.ztk }},
    }) });
    step.dependOn(&b.addInstallArtifact(exe, .{}).step);
}

/// The targets of `ztk bundle --target`, and of `zig build runtimes`.
// No aarch64-windows: the file layer of ztcl has Windows for x86-64 only.
const runtime_targets = [_][]const u8{ "x86_64-linux", "aarch64-linux", "x86_64-macos", "aarch64-macos", "x86_64-windows" };
/// The iOS targets of `ztk bundle -o Name.app --target T`.
const ios_runtime_targets = [_][]const u8{ "aarch64-ios", "aarch64-ios-simulator", "x86_64-ios-simulator" };

/// The base of a web build: the target, the optimize mode, and the ztcl
/// module of the pin, for the browser. A package that depends on ztk
/// makes the module of its native commands with this `ztcl`, so that
/// the commands take the same `*ztcl.Interp` as ztk (docs/web.md,
/// "Native commands of a Zig package").
pub const Web = struct {
    /// The builder of ztk: its own in this file, `dep.builder` in a
    /// package that depends on ztk.
    zb: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    lto: bool,
    ztcl: *std.Build.Module,
};

pub const WebOptions = struct {
    optimize: std.builtin.OptimizeMode = .small,
    lto: bool = true,
    /// The features of ztcl to leave out (`-Ddrop`).
    ztcl_drop: []const u8 = "",
};

/// The base of a web build. `zb` is the builder of ztk.
pub fn webBase(zb: *std.Build, opts: WebOptions) Web {
    const target = zb.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    // `memfs`: the files and channels of the root folder in memory
    // (web.zig, ztcl `-Dmemfs`).
    const ztcl = zb.dependency("ztcl", .{ .target = target, .optimize = opts.optimize, .drop = opts.ztcl_drop, .memfs = true }).module("ztcl");
    return .{ .zb = zb, .target = target, .optimize = opts.optimize, .lto = opts.lto, .ztcl = ztcl };
}

pub const WasmOptions = struct {
    /// The features of ztk to leave out (`-Ddrop`).
    drop: []const u8 = "",
    /// The module of the native commands of a package. Its root has
    /// `pub fn register(it: *ztcl.Interp) !void`, which `ztk_init` calls
    /// after the App starts and before the first script. Null: the
    /// module of ztk alone, the same file as `zig build wasm`.
    extensions: ?*std.Build.Module = null,
};

/// The base of an Android build: the target, the optimize mode, and the
/// modules ztk and ztcl of a dependency on ztk made for an Android target.
/// A package makes the module of its native commands with this `ztcl`, so
/// that the commands take the same `*ztcl.Interp` as ztk
/// (docs/platforms/android/develop.md, "Native commands of a Zig package").
pub const Android = struct {
    /// The builder of ztk: its own in this file, `dep.builder` in a
    /// package that depends on ztk.
    zb: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    ztk: *std.Build.Module,
    ztcl: *std.Build.Module,
};

/// The base of an Android build, from `b.dependency("ztk", .{ .target =
/// T, .optimize = O })` with T aarch64-linux-android or
/// x86_64-linux-android.
pub fn androidBase(dep: *std.Build.Dependency) Android {
    const ztk = dep.module("ztk");
    return .{
        .zb = dep.builder,
        .target = ztk.resolved_target.?,
        .optimize = ztk.optimize.?,
        .ztk = ztk,
        .ztcl = ztk.import_table.get("ztcl").?,
    };
}

pub const AndroidOptions = struct {
    /// The module of the native commands of a package. Its root has
    /// `pub fn register(it: *ztcl.Interp) !void`, which
    /// src/android_main.zig calls after the App starts and before the
    /// first script. Null: the runtime of `zig build android`.
    extensions: ?*std.Build.Module = null,
};

/// libztk.so, the runtime of an Android app: src/android_main.zig with
/// the native commands of `opts.extensions`. It needs the NDK in
/// ANDROID_NDK_HOME.
pub fn androidRuntime(b: *std.Build, android: Android, opts: AndroidOptions) *std.Build.Step.Compile {
    const zb = android.zb;
    const lib = b.addLibrary(.{
        .name = "ztk",
        .linkage = .dynamic,
        .use_llvm = true,
        .use_lld = true,
        .root_module = b.createModule(.{
            .root_source_file = zb.path("src/android_main.zig"),
            .target = android.target,
            .optimize = android.optimize,
            // No debug info in a release: the DWARF of a build has the
            // absolute paths of the sources on the host, so the bytes of the
            // runtime and of each APK differed between hosts. A Debug build
            // keeps it.
            .strip = android.optimize != .debug,
            .link_libc = true,
            .imports = &.{
                .{ .name = "ztcl", .module = android.ztcl },
                .{ .name = "ztk", .module = android.ztk },
                .{ .name = "android_extensions", .module = opts.extensions orelse b.createModule(.{ .root_source_file = zb.path("src/web_ext_none.zig") }) },
            },
        }),
    });
    androidLink(b, lib);
    return lib;
}

/// Installs the runtime `lib` as lib/ztk/runtime/TRIPLE/libztk.so, where
/// `ztk bundle --target TRIPLE` finds it, and where `--runner` can name it.
pub fn installAndroid(b: *std.Build, android: Android, lib: *std.Build.Step.Compile) *std.Build.Step {
    const triple = b.fmt("{s}-linux-android", .{@tagName(android.target.result.cpu.arch)});
    return &b.addInstallArtifact(lib, .{ .dest_dir = .{ .override = .{ .custom = b.fmt("lib/ztk/runtime/{s}", .{triple}) } } }).step;
}

/// `ztk.wasm`: the core, the headless backend, and src/web.zig, with the
/// native commands of `opts.extensions`.
pub fn webWasm(b: *std.Build, web: Web, opts: WasmOptions) *std.Build.Step.Compile {
    const m = webModule(web, opts);
    m.root.linkLibrary(m.raster);
    const wasm = b.addExecutable(.{ .name = "ztk", .root_module = m.root });
    wasm.entry = .disabled;
    wasm.rdynamic = true;
    // Twice the stack that the interpreter can use (`native_stack` in
    // src/web.zig). The linker gives 1 MiB, and a deep recursion wrote past
    // it and ended the module (ztk#2479).
    wasm.stack_size = 2 << 20;
    if (web.lto) wasm.lto = .full;
    return wasm;
}

const WebModule = struct { root: *std.Build.Module, raster: *std.Build.Step.Compile };

fn webModule(web: Web, opts: WasmOptions) WebModule {
    const zb = web.zb;
    const wasm_opts = zb.addOptions();
    wasm_opts.addOption([]const u8, "repo_root", ".");
    wasm_opts.addOption(bool, "vulkan", false);
    wasm_opts.addOption(bool, "wayland", false);
    wasm_opts.addOption(bool, "image_codecs", false);
    wasm_opts.addOption(bool, "heif", false);
    wasm_opts.addOption([]const u8, "drop", opts.drop);
    wasm_opts.addOption([]const u8, "version", @import("build.zig.zon").version);
    wasm_opts.addOption([]const u8, "commit", "");
    wasm_opts.addOption(bool, "raster_lib", true);
    // The page fetches the fonts (zig-out/web/fonts/): ztk#845.
    wasm_opts.addOption(bool, "fonts_external", true);
    const wasm_mod = zb.createModule(.{
        .root_source_file = zb.path("src/web.zig"),
        .target = web.target,
        .optimize = web.optimize,
        .strip = true,
        .imports = &.{
            .{ .name = "ztcl", .module = web.ztcl },
            .{ .name = "web_extensions", .module = opts.extensions orelse zb.createModule(.{ .root_source_file = zb.path("src/web_ext_none.zig") }) },
        },
    });
    wasm_mod.addOptions("build_options", wasm_opts);
    // The CPU renderer draws each frame of a page with no WebGPU and no
    // WebGL 2. Its pixel loops stay ReleaseFast in a library of their
    // own: ReleaseSmall made a frame up to 3.8 times slower. Zig
    // optimizes one compilation at one level, so a module with
    // another mode in the same compilation changes nothing.
    wasm_mod.addImport("raster", rasterModule(zb, web.target, web.optimize));
    const raster_lib = zb.addLibrary(.{ .name = "ztk-raster", .linkage = .static, .root_module = zb.createModule(.{
        .root_source_file = zb.path("src/render/raster/export.zig"),
        .target = web.target,
        .optimize = .fast,
        .strip = true,
    }) });
    raster_lib.root_module.addImport("prim_lanes", primLanesModule(zb, web.target, .fast));
    // The web build has no embedded font (fonts_external). The names
    // stay for the files that name them in a test.
    wasm_mod.addAnonymousImport("inter_regular", .{ .root_source_file = zb.path("assets/fonts/Inter-Regular.ttf") });
    wasm_mod.addAnonymousImport("inter_bold", .{ .root_source_file = zb.path("assets/fonts/Inter-Bold.ttf") });
    wasm_mod.addAnonymousImport("inter_variable", .{ .root_source_file = zb.path("assets/fonts/InterVariable.ttf") });
    wasm_mod.addAnonymousImport("pixel_font", .{ .root_source_file = zb.path("assets/fonts/PressStart2P-Regular.ttf") });
    wasm_mod.addAnonymousImport("mono_variable", .{ .root_source_file = zb.path("assets/fonts/JetBrainsMonoVariable.ttf") });
    wasm_mod.addAnonymousImport("emoji_table", .{ .root_source_file = emojiTable(zb) });
    return .{ .root = wasm_mod, .raster = raster_lib };
}

/// The folder of the web build in parts (ztk#845): `ztk.wasm`, and
/// `parts/` with the files that the page loads at their first use
/// (tools/wasm-split.zig, tools/wasm-parts.txt). The page downloads less
/// at its start. The split needs the relocations of the link, and Zig
/// does not pass `--emit-relocs` to the linker of wasm, so this step runs
/// the linker of Zig itself. The options of the link are those that Zig
/// gives for `webWasm`.
pub fn webSplit(b: *std.Build, web: Web, opts: WasmOptions) std.Build.LazyPath {
    const m = webModule(web, opts);
    const lib = b.addLibrary(.{ .name = "ztk-web", .linkage = .static, .root_module = m.root });
    lib.bundle_compiler_rt = true;
    if (web.lto) lib.lto = .full;
    const link = b.addSystemCommand(&.{ b.graph.zig_exe, "wasm-ld", "--error-limit=0", "-O2", "--export-memory", "--stack-first", "--export-dynamic", "--no-entry", "-z", "stack-size=2097152", "--build-id=none", "--emit-relocs", "-o" });
    const linked = link.addOutputFileArg("ztk.wasm");
    link.addArtifactArg(m.raster);
    // Nothing names the members of the archive, so the link takes all.
    link.addArg("--whole-archive");
    link.addArtifactArg(lib);
    const split = b.addRunArtifact(wasmSplit(b, web.zb));
    split.addFileArg(web.zb.path("tools/wasm-parts.txt"));
    split.addArg("ztk_part_wait");
    split.addFileArg(linked);
    return split.addOutputDirectoryArg("web");
}

fn wasmSplit(b: *std.Build, zb: *std.Build) *std.Build.Step.Compile {
    return b.addExecutable(.{ .name = "wasm-split", .root_module = wasmSplitModule(b, zb) });
}

fn wasmSplitModule(b: *std.Build, zb: *std.Build) *std.Build.Module {
    const pack = b.createModule(.{ .root_source_file = zb.dependency("ztcl", .{}).path("tools/wasm/wasm-pack.zig"), .target = b.graph.host, .optimize = .safe });
    return b.createModule(.{ .root_source_file = zb.path("tools/wasm-split.zig"), .target = b.graph.host, .optimize = .safe, .imports = &.{.{ .name = "wasm-pack", .module = pack }} });
}

/// `wasm` packed: the linker writes most numbers of the code in five
/// bytes, and the tool of ztcl writes their shortest form, 4 % smaller
/// (ztk#845). Each web build goes through it.
pub fn webPack(b: *std.Build, web: Web, wasm: *std.Build.Step.Compile) std.Build.LazyPath {
    const pack = b.addRunArtifact(b.addExecutable(.{ .name = "wasm-pack", .root_module = b.createModule(.{
        .root_source_file = web.zb.dependency("ztcl", .{}).path("tools/wasm/wasm-pack.zig"),
        .target = b.graph.host,
        .optimize = .safe,
    }) }));
    pack.addArtifactArg(wasm);
    return pack.addOutputFileArg("ztk.wasm");
}

/// Installs `wasm`, packed, with the page module (`ztk.js`, `webgpu.js`) and the
/// fonts into the folder `dir` of the prefix of `b`: the files that a
/// page needs to mount an app.
pub fn installWeb(b: *std.Build, web: Web, wasm: *std.Build.Step.Compile, dir: []const u8) *std.Build.Step {
    const step = b.step(b.fmt("install-web-{s}", .{dir}), "Install a web build");
    const into: std.Build.InstallDir = .{ .custom = dir };
    step.dependOn(&b.addInstallFileWithDir(webPack(b, web, wasm), into, "ztk.wasm").step);
    for ([_][]const u8{ "ztk.js", "webgpu.js" }) |js| {
        step.dependOn(&b.addInstallFileWithDir(web.zb.path(b.fmt("web/{s}", .{js})), into, js).step);
    }
    for ([_][]const u8{ "InterVariable.ttf", "JetBrainsMonoVariable.ttf", "LICENSE-Inter.txt", "LICENSE-JetBrainsMono.txt" }) |font| {
        step.dependOn(&b.addInstallFileWithDir(web.zb.path(b.fmt("assets/fonts/{s}", .{font})), into, b.fmt("fonts/{s}", .{font})).step);
    }
    return step;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const filter = b.option([]const []const u8, "test-filter", "Run only the tests whose name has this text; more than one -Dtest-filter runs the tests of each");
    const test_stacks = b.option(bool, "test-stacks", "On macOS: name the lines when a test fails. The tests are 4 times slower with it") orelse false;
    // `zig build test -Dtest-area=menu,entry` builds and runs only the
    // tests of the areas of src/tests/areas.txt (ztk#2506).
    const test_area = b.option([]const u8, "test-area", "Run only the unit tests of these areas of src/tests/areas.txt, separated by commas");
    // `-Dtest-group=N` is one of 5 fixed lists of areas: one compile of all
    // the tests needs more than 6 GB of address space, so CI and the
    // release run the parts one by one.
    const test_group = b.option(u8, "test-group", "Run only the part N (1 to 5) of the unit tests") orelse 0;
    const area_list = test_area orelse if (test_group > 0) groupAreas(b, test_group) else null;
    const test_fast = b.option(bool, "test-fast", "Compile the unit tests with no LLVM and no Vulkan, on x86_64 Linux only (default: false)") orelse false;
    const full = fullConfig(target.result);
    const backends = b.option([]const u8, "backends", "The backends to build, separated by commas: wayland, direct, appkit, uikit, headless (default: wayland, direct, and headless on Linux, appkit and headless on macOS, uikit and headless on iOS, headless elsewhere)") orelse full.backends;
    // `zig build --watch -Dloop` keeps the compiler awake, and an edit is
    // in zig-out/bin/ztk after about a second. The own backend of Zig does
    // it on x86_64 Linux only, and with no Vulkan, so Vulkan is off.
    const loop = b.option(bool, "loop", "Build the ztk program with the incremental compile of Zig, for `zig build --watch -Dloop` (x86_64 Linux; no Vulkan by default)") orelse false;
    const vulkan_on = b.option(bool, "vulkan", "Build the Vulkan renderer (default: true on Linux)") orelse (if (loop) false else full.vulkan);
    const strip = b.option(bool, "strip", "Remove the debug sections from the program");
    // `-Ddrop=a,b` leaves out features: the widget classes of
    // src/features_table.zig, and the features of ztcl, which go to the
    // ztcl dependency. It is the build of `ztk bundle --strip`.
    const drop = splitDrop(b, b.option([]const u8, "drop", "The features of ztk and ztcl to leave out, separated by commas (docs/strip.md)") orelse "");
    // `-Dheif` compiles in libheif and libde265 (LGPL-3.0) for HEIC where
    // the system has no decoder: off by default (heifCodec).
    const heif_on = b.option(bool, "heif", "Compile in libheif and libde265 (LGPL-3.0) for HEIC where the system has no decoder (default: false)") orelse false;
    // `-Dtcl-api`: the Tcl and Tk level of `zig build libztk` (ztk#883).
    const tcl_api = b.option([]const u8, "tcl-api", "The Tcl and Tk level of libztk: 9.1 (the default), 9.0, or 8.6") orelse "9.1";
    const cfg: Config = .{ .backends = backends, .vulkan = vulkan_on, .loop = loop, .drop = drop.ztk, .ztcl_drop = drop.ztcl, .heif = heif_on, .tcl_api = tcl_api, .test_filters = filter orelse &.{} };
    if (loop and (target.result.os.tag != .linux or target.result.cpu.arch != .x86_64 or vulkan_on)) {
        const fail = b.addFail("-Dloop needs x86_64 Linux and no Vulkan: Zig 0.17 compiles incrementally only there");
        b.getInstallStep().dependOn(&fail.step);
    }
    const shaders: Shaders = .{
        .vert = shader(b, target, "vertex", "src/render/shaders/quad.vert", "quad.vert.spv"),
        .frag = shader(b, target, "fragment", "src/render/shaders/quad.frag", "quad.frag.spv"),
        .mesh_vert = shader(b, target, "vertex", "src/render/shaders/mesh.vert", "mesh.vert.spv"),
        .mesh_frag = shader(b, target, "fragment", "src/render/shaders/mesh.frag", "mesh.frag.spv"),
        .solid_vert = shader(b, target, "vertex", "src/render/shaders/solid.vert", "solid.vert.spv"),
        .solid_frag = shader(b, target, "fragment", "src/render/shaders/solid.frag", "solid.frag.spv"),
        .grad_vert = shader(b, target, "vertex", "src/render/shaders/grad.vert", "grad.vert.spv"),
        .grad_frag = shader(b, target, "fragment", "src/render/shaders/grad.frag", "grad.frag.spv"),
        .ramp_vert = shader(b, target, "vertex", "src/render/shaders/ramp.vert", "ramp.vert.spv"),
        .ramp_frag = shader(b, target, "fragment", "src/render/shaders/ramp.frag", "ramp.frag.spv"),
    };

    const main_ztk = addZtk(b, target, optimize, cfg, shaders, true);
    const ztk = main_ztk.ztk;

    const exe = addProgram(b, target, optimize, cfg, strip, shaders);
    // An Android app runs ztk only as the library of `zig build android`.
    if (!target.result.abi.isAndroid()) b.installArtifact(exe);

    // `zig build android -Dtarget=aarch64-linux-android` (or x86_64):
    // libztk.so, the runtime of an Android app, in
    // lib/ztk/runtime/TARGET/, where `ztk bundle -o Name.apk` takes it
    // (ztk#305). It needs the NDK in ANDROID_NDK_HOME.
    const android_step = b.step("android", "Build lib/ztk/runtime/TARGET/libztk.so, the runtime of an Android app (-Dtarget=aarch64-linux-android or x86_64-linux-android, with ANDROID_NDK_HOME)");
    if (target.result.abi.isAndroid()) {
        const android: Android = .{ .zb = b, .target = target, .optimize = optimize, .ztk = ztk, .ztcl = main_ztk.ztcl };
        android_step.dependOn(installAndroid(b, android, androidRuntime(b, android, .{})));
    } else {
        android_step.dependOn(&b.addFail("zig build android needs -Dtarget=aarch64-linux-android or -Dtarget=x86_64-linux-android").step);
    }

    // `zig build runtimes`: the ztk program of each target of
    // `ztk bundle --target`, with the full GUI backend of its platform, in
    // ReleaseFast and stripped, in lib/ztk/runtime/TARGET/. `ztk bundle`
    // finds it there next to bin/ztk. `-Druntime-targets` builds a part of
    // the list.
    const runtimes = b.step("runtimes", "Build the ztk program of each target of ztk bundle into lib/ztk/runtime");
    const rt_only = b.option([]const u8, "runtime-targets", "The targets of zig build runtimes, separated by commas (default: the six of Linux, macOS, and Windows; the iOS targets and web only by name)");
    // The iOS targets need the iOS SDK of Xcode, so only a list of
    // -Druntime-targets that names them builds them.
    for (runtime_targets ++ ios_runtime_targets, 0..) |name, ri| {
        if (ri >= runtime_targets.len and rt_only == null) continue;
        if (rt_only) |list| {
            var it = std.mem.splitScalar(u8, list, ',');
            const found = while (it.next()) |t| {
                if (std.mem.eql(u8, t, name)) break true;
            } else false;
            if (!found) continue;
        }
        const rt = b.resolveTargetQuery(std.Target.Query.parse(.{ .arch_os_abi = name }) catch unreachable);
        var rcfg = fullConfig(rt.result);
        rcfg.drop = drop.ztk;
        rcfg.ztcl_drop = drop.ztcl;
        rcfg.heif = heif_on;
        const rexe = addProgram(b, rt, .ReleaseFast, rcfg, true, shaders);
        const inst = b.addInstallArtifact(rexe, .{ .dest_dir = .{ .override = .{ .custom = b.fmt("lib/ztk/runtime/{s}", .{name}) } } });
        runtimes.dependOn(&inst.step);
    }

    // The image of ztk for the Raspberry Pi with no operating system
    // (ztcl#2440): src/pi.zig on the board layer of ztcl (`ztcl.pi`),
    // the headless backend, and the CPU renderer. `zig build pi` writes
    // kernel8.img and config.txt into zig-out/pi/ for the boot partition.
    {
        const pi_target = b.resolveTargetQuery(.{
            .cpu_arch = .aarch64,
            .os_tag = .freestanding,
            .abi = .none,
            .cpu_model = .{ .explicit = &std.Target.aarch64.cpu.cortex_a53 },
            // The BCM2710A1 of the Pi Zero 2 W has no Cryptographic
            // Extension: ID_AA64ISAR0_EL1 reads 0 in its AES and SHA
            // fields (measured: `tclos::cpu isar0`). An AES or SHA
            // instruction there is undefined, and it stops the core.
            .cpu_features_sub = std.Target.aarch64.featureSet(&.{ .aes, .sha2, .sha3, .sm4, .crypto }),
        });
        const pi_script = b.option([]const u8, "pi-script", "The script of the image of zig build pi") orelse "tests/pi/hello.tcl";
        const pi_width = b.option(u32, "pi-width", "The width of the framebuffer of zig build pi (0: the display)") orelse 800;
        const pi_height = b.option(u32, "pi-height", "The height of the framebuffer of zig build pi (0: the display)") orelse 480;
        const pi_opts = b.addOptions();
        pi_opts.addOption([]const u8, "repo_root", ".");
        pi_opts.addOption(bool, "vulkan", false);
        pi_opts.addOption(bool, "wayland", false);
        pi_opts.addOption(bool, "image_codecs", false);
        pi_opts.addOption(bool, "heif", false);
        pi_opts.addOption([]const u8, "drop", drop.ztk);
        pi_opts.addOption([]const u8, "version", @import("build.zig.zon").version);
        pi_opts.addOption([]const u8, "commit", "");
        pi_opts.addOption(bool, "raster_lib", false);
        pi_opts.addOption(bool, "fonts_external", false);
        pi_opts.addOption(u32, "pi_width", pi_width);
        pi_opts.addOption(u32, "pi_height", pi_height);
        // The width of the view of the script: the window has this width in
        // its own pixels and the framebuffer width in device pixels, so the
        // scale is their ratio (0: the scale is 1).
        pi_opts.addOption(u32, "pi_view_width", b.option(u32, "pi-view-width", "The width of the window of zig build pi in its own pixels (0: the framebuffer width)") orelse 0);
        pi_opts.addOption([]const u8, "pi_label", b.option([]const u8, "pi-label", "The name of the build that the chrome of TclOS shows, such as a test version") orelse "");
        pi_opts.addOption(bool, "pi5_touch_log", b.option(bool, "pi5-touch-log", "The image of zig build pi5 keeps each report of the touch panel in its log in memory") orelse false);
        pi_opts.addOption(i64, "pi5_seconds", b.option(i64, "pi5-seconds", "The seconds until the image of zig build pi5 ends and the board starts again (default 120)") orelse 120);
        pi_opts.addOption(bool, "pi5_gpu", b.option(bool, "pi5-gpu", "Draw the image of zig build pi5 with the GPU (default)") orelse true);
        // An app that is a product shows no strip of the OS, and has each row.
        pi_opts.addOption(bool, "pi_strip", b.option(bool, "pi-strip", "Show the strip of TclOS with its counts below the app of zig build pi (default); false gives the app the whole screen") orelse true);
        // ReleaseSafe keeps the safety checks; ReleaseFast is the speed of a demo.
        const pi_fast = b.option(bool, "pi-fast", "Build zig build pi as ReleaseFast, with no safety checks") orelse false;
        const pi_debug = b.option(bool, "pi-debug", "Build zig build pi as Debug: a fast build with each safety check, for work on drivers") orelse false;
        const pi_optimize: std.builtin.OptimizeMode = if (pi_debug) .Debug else if (pi_fast) .ReleaseFast else .ReleaseSafe;
        const pi_dep = b.dependency("ztcl", .{ .target = pi_target, .optimize = pi_optimize, .drop = drop.ztcl, .memfs = true });
        const pi_mod = b.createModule(.{
            .root_source_file = b.path("src/pi.zig"),
            .target = pi_target,
            .optimize = pi_optimize,
            .single_threaded = true,
            .stack_check = false,
            .pic = false,
            .imports = &.{.{ .name = "ztcl", .module = pi_dep.module("ztcl") }},
        });
        pi_mod.addOptions("build_options", pi_opts);
        pi_mod.addImport("raster", rasterModule(b, pi_target, pi_optimize));
        pi_mod.addAnonymousImport("pi_script", .{ .root_source_file = b.path(pi_script) });
        // An app as a zip payload of appbin.zig (files + `.ztcl/manifest`),
        // mounted at //zipfs:/app in place of the script. Empty: the script.
        const pi_app = b.option([]const u8, "pi-app", "A zip payload of an app for the image of zig build pi (its manifest names the scripts); tools/pi-app.tcl writes one");
        pi_mod.addAnonymousImport("pi_app", .{ .root_source_file = if (pi_app) |z| b.path(z) else b.addWriteFiles().add("empty-app.zip", "") });
        // The closed firmware of the Wi-Fi chip, from a folder of the
        // build host (never in git): 43430b0.bin and 43430b0.txt. With no
        // folder the image has no firmware, and the Wi-Fi stops at the chip id.
        const wifi_dir = b.option([]const u8, "pi-wifi-fw", "A folder with the closed firmware of the Wi-Fi chip of zig build pi (43430b0.bin, 43430b0.txt)");
        const empty_file = b.addWriteFiles().add("empty", "");
        inline for (.{ .{ "wifi_fw", "43430b0.bin" }, .{ "wifi_nvram", "43430b0.txt" }, .{ "wifi_clm", "43430b0.clm_blob" }, .{ "wifi_host", "host" } }) |e| {
            const lp: std.Build.LazyPath = if (wifi_dir) |d| .{ .cwd_relative = b.pathJoin(&.{ d, e[1] }) } else empty_file;
            pi_mod.addAnonymousImport(e[0], .{ .root_source_file = lp });
        }
        // The network of a board stays on its card (`WIFI.TXT`, written by
        // `tclos::wifi join`). Only an image for a card with no network
        // yet takes one from a folder (`ssid` and `pass`): its first join
        // writes them to the card. With no folder the image holds no
        // name and no password.
        const net_dir = b.option([]const u8, "pi-wifi-net", "A folder with ssid and pass, for an image that starts a card with no Wi-Fi network yet");
        inline for (.{ .{ "wifi_ssid", "ssid" }, .{ "wifi_pass", "pass" } }) |e| {
            const lp: std.Build.LazyPath = if (net_dir) |d| .{ .cwd_relative = b.pathJoin(&.{ d, e[1] }) } else empty_file;
            pi_mod.addAnonymousImport(e[0], .{ .root_source_file = lp });
        }
        pi_mod.addAnonymousImport("inter_regular", .{ .root_source_file = b.path("assets/fonts/Inter-Regular.ttf") });
        pi_mod.addAnonymousImport("inter_bold", .{ .root_source_file = b.path("assets/fonts/Inter-Bold.ttf") });
        pi_mod.addAnonymousImport("inter_variable", .{ .root_source_file = b.path("assets/fonts/InterVariable.ttf") });
        pi_mod.addAnonymousImport("pixel_font", .{ .root_source_file = b.path("assets/fonts/PressStart2P-Regular.ttf") });
        pi_mod.addAnonymousImport("mono_variable", .{ .root_source_file = b.path("assets/fonts/JetBrainsMonoVariable.ttf") });
        pi_mod.addAnonymousImport("symbols_font", .{ .root_source_file = b.path("assets/fonts/ztkSymbols-Regular.ttf") });
        pi_mod.addAnonymousImport("mono_regular", .{ .root_source_file = b.path("assets/fonts/JetBrainsMono-Regular.ttf") });
        for (tk_font_files) |tf| pi_mod.addAnonymousImport(tf[0], .{ .root_source_file = b.path(b.pathJoin(&.{ "assets/fonts", tf[1] })) });
        pi_mod.addAnonymousImport("emoji_table", .{ .root_source_file = emojiTable(b) });
        {
            // `zig build pi5`: the image for the Raspberry Pi 5 (src/pi5.zig).
            const target5 = b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .freestanding, .abi = .none, .cpu_model = .{ .explicit = &std.Target.aarch64.cpu.cortex_a76 } });
            const dep5 = b.dependency("ztcl", .{ .target = target5, .optimize = pi_optimize, .drop = drop.ztcl, .memfs = true });
            const mod5 = b.createModule(.{
                .root_source_file = b.path("src/pi5.zig"),
                .target = target5,
                .optimize = pi_optimize,
                .single_threaded = true,
                .stack_check = false,
                .pic = false,
                .imports = &.{.{ .name = "ztcl", .module = dep5.module("ztcl") }},
            });
            for (pi_mod.import_table.keys(), pi_mod.import_table.values()) |name, m| {
                if (!std.mem.eql(u8, name, "ztcl") and !std.mem.eql(u8, name, "raster")) mod5.addImport(name, m);
            }
            mod5.addImport("raster", rasterModule(b, target5, pi_optimize));
            const exe5 = b.addExecutable(.{ .name = "kernel5", .root_module = mod5 });
            exe5.pie = false;
            exe5.entry = .{ .symbol_name = "_start" };
            exe5.setLinkerScript(dep5.path("src/uk/pi/link.ld"));
            exe5.bundle_compiler_rt = true;
            const img5 = b.addObjCopy(exe5.getEmittedBin(), .{ .format = .binary });
            const step5 = b.step("pi5", "Build the image of ztk for the Raspberry Pi 5 with no operating system into zig-out/pi5");
            step5.dependOn(&b.addInstallFileWithDir(img5.getOutput(), .{ .custom = "pi5" }, "ztk5.img").step);
            step5.dependOn(&b.addInstallFileWithDir(exe5.getEmittedBin(), .{ .custom = "pi5" }, "ztk5.elf").step);
        }
        const pi_exe = b.addExecutable(.{ .name = "kernel8", .root_module = pi_mod });
        pi_exe.pie = false;
        pi_exe.entry = .{ .symbol_name = "_start" };
        pi_exe.setLinkerScript(pi_dep.path("src/uk/pi/link.ld"));
        pi_exe.bundle_compiler_rt = true;
        // -Dpi-llvm=false: the arm64 backend of Zig, with no LLVM, for a
        // fast Debug build.
        if (b.option(bool, "pi-llvm", "Build zig build pi with LLVM (default); false uses the arm64 backend of Zig") == false) {
            pi_exe.use_llvm = false;
            pi_exe.use_lld = false;
        }
        const pi_img = b.addObjCopy(pi_exe.getEmittedBin(), .{ .format = .binary });
        const pi_step = b.step("pi", "Build the image of ztk for the Raspberry Pi with no operating system into zig-out/pi");
        pi_step.dependOn(&b.addInstallFileWithDir(pi_img.getOutput(), .{ .custom = "pi" }, "kernel8.img").step);
        pi_step.dependOn(&b.addInstallFileWithDir(pi_exe.getEmittedBin(), .{ .custom = "pi" }, "kernel8.elf").step);
        pi_step.dependOn(&b.addInstallFileWithDir(pi_dep.path("src/uk/pi/config.txt"), .{ .custom = "pi" }, "config.txt").step);
        // The runtime `pi-zero2` of `ztk bundle --target pi-zero2`
        // (ztk#2446), only by name in -Druntime-targets: the kernel with
        // no app, no network, and no firmware of the Wi-Fi chip, as
        // lib/ztk/runtime/pi-zero2/ztk.img. The card brings each of them.
        if (rt_only) |list| if (std.mem.indexOf(u8, b.fmt(",{s},", .{list}), ",pi-zero2,") != null) {
            runtimes.dependOn(&b.addInstallFileWithDir(pi_img.getOutput(), .{ .custom = "lib/ztk/runtime/pi-zero2" }, "ztk.img").step);
        };
    }

    // The WebAssembly build for the browser: the core, the headless backend, and src/web.zig.
    {
        // ReleaseSmall with LTO: 36 % smaller than ReleaseFast (ztk#845).
        // tools/web-bench.mjs: a frame of the scene is 1.4 to 2.1 times
        // slower, under 0.4 ms; the CPU renderer, the last renderer of a
        // page with no WebGPU and no WebGL 2, is 1.6 to 3.8 times slower.
        const wasm_optimize = b.option(@TypeOf(optimize), "wasm-optimize", "The optimize mode of the web build (default: small)") orelse .small;
        const wasm_lto = b.option(bool, "wasm-lto", "Link the web build with LTO (default: true)") orelse true;
        const web = webBase(b, .{ .optimize = wasm_optimize, .lto = wasm_lto, .ztcl_drop = drop.ztcl });
        const wasm = webWasm(b, web, .{ .drop = drop.ztk });
        const wasm_step = b.step("wasm", "Build ztk for the browser into zig-out/web");
        const wasm_file = webPack(b, web, wasm);
        // The web build in parts: a link of its own, so only the release
        // and its tests build it.
        const split_dir = webSplit(b, web, .{ .drop = drop.ztk });
        const tool_step = b.step("wasm-split-tool", "Build bin/wasm-split, the tool of tests/wasm-split.sh");
        tool_step.dependOn(&b.addInstallArtifact(wasmSplit(b, b), .{}).step);
        const split_step = b.step("wasm-split", "Build ztk for the browser in parts into zig-out/web-split: ztk.wasm and parts/");
        split_step.dependOn(&b.addInstallDirectory(.{ .source_dir = split_dir, .install_dir = .{ .custom = "web-split" }, .install_subdir = "" }).step);
        wasm_step.dependOn(&b.addInstallFileWithDir(wasm_file, .{ .custom = "web" }, "ztk.wasm").step);
        wasm_step.dependOn(&b.addInstallDirectory(.{ .source_dir = b.path("web"), .install_dir = .{ .custom = "web" }, .install_subdir = "" }).step);
        for ([_][]const u8{ "InterVariable.ttf", "JetBrainsMonoVariable.ttf", "LICENSE-Inter.txt", "LICENSE-JetBrainsMono.txt" }) |font| {
            wasm_step.dependOn(&b.addInstallFileWithDir(b.path(b.fmt("assets/fonts/{s}", .{font})), .{ .custom = "web" }, b.fmt("fonts/{s}", .{font})).step);
        }
        wasm_step.dependOn(&b.addInstallDirectory(.{ .source_dir = b.path("examples"), .install_dir = .{ .custom = "web" }, .install_subdir = "examples", .include_extensions = &.{ ".tcl", ".css" } }).step);
        // A project folder of examples/ has a main.tcl. The page of the
        // web build lists its files in files.txt, and loads them before
        // it runs main.tcl (ztk#2424).
        for (exampleFolders(b)) |f| {
            const wf = b.addWriteFiles();
            const list = wf.add("files.txt", f.files);
            wasm_step.dependOn(&b.addInstallFileWithDir(list, .{ .custom = "web" }, b.fmt("examples/{s}/files.txt", .{f.name})).step);
        }
        // ztcl.mjs of the pinned ztcl, for the DomHost of `Interp` of
        // ztk.js with the grant "dom" (ztk#1404). Its checks match the
        // command `dom` of the same ztcl.
        wasm_step.dependOn(&b.addInstallFileWithDir(b.dependency("ztcl", .{}).path("web/ztcl.mjs"), .{ .custom = "web" }, "ztcl.mjs").step);
        // The bridge of `web::` of the pinned ztcl and its table of the Web
        // IDL, for the grants "web:GROUP", such as "web:websocket" for
        // ztcl::websocket on the WebSocket of the page. ztcl writes the
        // table at build time from its .webidl files, so it is made here.
        {
            const zdep = b.dependency("ztcl", .{});
            wasm_step.dependOn(&b.addInstallFileWithDir(zdep.path("web/ztcl-web.mjs"), .{ .custom = "web" }, "ztcl-web.mjs").step);
            const webidl_exe = b.addExecutable(.{ .name = "webidl", .root_module = b.createModule(.{
                .root_source_file = zdep.path("tools/wasm/webidl/main.zig"),
                .target = b.graph.host,
                .optimize = .Debug,
            }) });
            const webidl_run = b.addRunArtifact(webidl_exe);
            webidl_run.addDirectoryArg(zdep.path("tools/wasm/webidl/idl"));
            const table = webidl_run.addOutputFileArg("webidl-table.mjs");
            wasm_step.dependOn(&b.addInstallFileWithDir(table, .{ .custom = "web" }, "webidl-table.mjs").step);
        }
        // The threads of the grant "thread" (ztk#2262): each one is a
        // worker of ztcl-thread-worker.mjs with ztcl-async.wasm.
        const thread_files = [_]struct { std.Build.LazyPath, []const u8 }{
            .{ b.dependency("ztcl", .{}).path("web/ztcl-thread-worker.mjs"), "ztcl-thread-worker.mjs" },
            .{ b.dependency("ztcl", .{}).namedLazyPath("ztcl-async.wasm"), "ztcl-async.wasm" },
        };
        for (thread_files) |f| wasm_step.dependOn(&b.addInstallFileWithDir(f[0], .{ .custom = "web" }, f[1]).step);
        // The runtime `web` of `ztk bundle --target web` (ztk#1370), only
        // by name in -Druntime-targets: ztk.wasm, ztk.js, webgpu.js, and
        // the fonts in lib/ztk/runtime/web/.
        if (rt_only) |list| if (std.mem.indexOf(u8, b.fmt(",{s},", .{list}), ",web,") != null) {
            const dir: std.Build.InstallDir = .{ .custom = "lib/ztk/runtime/web" };
            runtimes.dependOn(&b.addInstallFileWithDir(wasm_file, dir, "ztk.wasm").step);
            runtimes.dependOn(&b.addInstallDirectory(.{ .source_dir = split_dir, .install_dir = dir, .install_subdir = "split" }).step);
            for ([_][]const u8{ "ztk.js", "webgpu.js" }) |js| {
                runtimes.dependOn(&b.addInstallFileWithDir(b.path(b.fmt("web/{s}", .{js})), dir, js).step);
            }
            for (thread_files) |f| runtimes.dependOn(&b.addInstallFileWithDir(f[0], dir, f[1]).step);
            for ([_][]const u8{ "InterVariable.ttf", "JetBrainsMonoVariable.ttf", "LICENSE-Inter.txt", "LICENSE-JetBrainsMono.txt" }) |font| {
                runtimes.dependOn(&b.addInstallFileWithDir(b.path(b.fmt("assets/fonts/{s}", .{font})), dir, b.fmt("fonts/{s}", .{font})).step);
            }
        };
    }

    addLibztk(b, target, optimize, cfg, strip, shaders);
    addBindings(b, cfg, shaders);
    addWidgetExamples(b, target, optimize, main_ztk);
    addDocSnippets(b, target, optimize, main_ztk);

    // The icons of the built-in programs of Workshop, drawn by its Tcl
    // code at the size of the screen into share/ztk/workshop/art.
    {
        const size = b.option(u32, "workshop-art-size", "The size in pixels of the icons of `zig build workshop-art` (224)") orelse 224;
        const art = b.addRunArtifact(exe);
        art.addArgs(&.{ "--headless", "--allow", "file,channels,clock,event" });
        art.addFileArg(b.path("examples/workshop/art/make.tcl"));
        const out = art.addOutputDirectoryArg("art");
        art.addArg(b.fmt("{d}", .{size}));
        const inst = b.addInstallDirectory(.{ .source_dir = out, .install_dir = .prefix, .install_subdir = "share/ztk/workshop/art" });
        b.step("workshop-art", "Draw the icons of the built-in programs of Workshop into share/ztk/workshop/art (-Dworkshop-art-size)").dependOn(&inst.step);
    }

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run a script: zig build run -- script.tcl").dependOn(&run.step);

    // The benchmark builds in ReleaseFast, whatever the optimize option is.
    const bench_m = addZtk(b, target, .fast, cfg, shaders, false);
    const bench = b.addExecutable(.{ .name = "ztk-bench", .use_llvm = bench_m.use_llvm, .use_lld = bench_m.use_lld, .root_module = b.createModule(.{
        .root_source_file = b.path("bench/bench.zig"),
        .target = target,
        .optimize = .fast,
        .link_libc = bench_m.libc,
        .imports = &.{
            .{ .name = "ztcl", .module = bench_m.ztcl },
            .{ .name = "ztk", .module = bench_m.ztk },
        },
    }) });
    // `zig build native-ref -- OUTDIR`: the reference renders and measures
    // of AppKit controls for the native look of macOS (ztk#154).
    if (target.result.os.tag == .macos) {
        const ref = b.addExecutable(.{ .name = "native-ref", .use_llvm = main_ztk.use_llvm, .use_lld = main_ztk.use_lld, .root_module = b.createModule(.{
            .root_source_file = b.path("tools/native-ref/macos/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{.{ .name = "ztk", .module = ztk }},
        }) });
        const ref_run = b.addRunArtifact(ref);
        ref_run.addPassthruArgs();
        b.step("native-ref", "Render AppKit controls offscreen as the references of the macOS look").dependOn(&ref_run.step);
    }
    const bench_run = b.addRunArtifact(bench);
    bench_run.addPassthruArgs();
    bench_run.setCwd(b.path("."));
    b.step("bench", "Run the benchmark (ReleaseFast)").dependOn(&bench_run.step);

    // The virtual pointer of tests/wayland-drag.sh, in zig-out/bin.
    const wire_mod = b.createModule(.{ .root_source_file = b.path("src/platform/wl/wire.zig"), .target = target, .optimize = optimize });
    const test_pointer = b.addExecutable(.{ .name = "ztk-test-pointer", .root_module = b.createModule(.{
        .root_source_file = b.path("tests/wayland/pointer.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "wire", .module = wire_mod }},
    }) });
    b.step("test-pointer", "Build the virtual pointer of the Wayland drag test").dependOn(&b.addInstallArtifact(test_pointer, .{}).step);

    // The long run of the damaged pictures and fonts (tools/damaged.zig).
    const damaged = b.addExecutable(.{ .name = "ztk-damaged", .use_llvm = main_ztk.use_llvm, .use_lld = main_ztk.use_lld, .root_module = b.createModule(.{
        .root_source_file = b.path("tools/damaged.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "ztk", .module = main_ztk.ztk }},
    }) });
    const damaged_run = b.addRunArtifact(damaged);
    damaged_run.addPassthruArgs();
    b.step("damaged", "Read damaged pictures and fonts, one process for each file: zig build damaged -- --seeds 100").dependOn(&damaged_run.step);

    // The unit tests. `-Dtest-area` and `-Dtest-group` select the files of
    // the tests with the filters of the compiler, so the tests of the
    // other files do not compile. `-Dtest-fast` has a ztk module of its
    // own with no Vulkan: the program needs libc for Vulkan, and LLVM for
    // libc.
    const test_ztk = if (test_fast or (target.result.os.tag == .macos and !test_stacks)) addZtk(b, target, optimize, .{ .backends = backends, .vulkan = vulkan_on and !test_fast, .drop = drop.ztk, .ztcl_drop = drop.ztcl, .heif = heif_on, .tcl_api = tcl_api, .test_filters = filter orelse &.{} }, shaders, false) else main_ztk;
    // On macOS the allocator of the tests walks the call stack of each
    // allocation with the DWARF data of the program, and that is most of the
    // time: 12 minutes in place of 3. With no debug data it keeps no stack,
    // so a test that fails names no line. `-Dtest-stacks` brings the lines.
    // The module is one of its own, as the program keeps its debug data.
    const no_stacks = target.result.os.tag == .macos and !test_stacks;
    if (no_stacks) test_ztk.ztk.strip = true;
    const filters: []const []const u8 = filter orelse if (area_list) |l| areaFilters(b, l) else &.{};
    const tests = b.addTest(.{
        .use_llvm = test_ztk.use_llvm,
        .use_lld = test_ztk.use_lld,
        .root_module = test_ztk.ztk,
        .filters = filters,
    });
    // The raster is a module of its own, in the area render: its tests run
    // here too.
    const raster_tests = b.addTest(.{ .name = "raster-test", .root_module = rasterModule(b, target, optimize), .filters = filters });
    const test_step = b.step("test", "Run the unit tests");
    // `zig build test-bin`: the same programs with no run, to check the
    // compile of another target or to run one test in a debugger.
    const test_bin = b.step("test-bin", "Build the unit tests into zig-out/test, with no run");
    for ([_]*std.Build.Step.Compile{ tests, raster_tests }) |t| {
        if (t == raster_tests and filter == null and area_list != null and !listHas(area_list.?, "render")) continue;
        test_step.dependOn(&b.addRunArtifact(t).step);
        test_bin.dependOn(&b.addInstallArtifact(t, .{ .dest_dir = .{ .override = .{ .custom = "test" } } }).step);
    }
    if (test_fast and test_ztk.use_llvm) {
        const fail = b.addFail("-Dtest-fast compiles with no LLVM, for x86_64 Linux only: leave it out on this target");
        tests.step.dependOn(&fail.step);
        raster_tests.step.dependOn(&fail.step);
    }
}

/// Links an Android library with LLVM and LLD, with its segments aligned
/// to 16 KiB (Android 15 and later can run with pages of 16 KiB), against
/// the bionic of the NDK in ANDROID_NDK_HOME: the headers and the
/// libraries of the sysroot for the target and its API level. Zig has no
/// bionic of its own, and its own ELF linker writes no PT_PHDR. With no
/// NDK, the step fails with the reason.
fn androidLink(b: *std.Build, c: *std.Build.Step.Compile) void {
    c.use_llvm = true;
    c.use_lld = true;
    c.link_z_max_page_size = 16384;
    const t = c.rootModuleTarget();
    const ndk = b.graph.environ_map.get("ANDROID_NDK_HOME") orelse {
        c.step.dependOn(&b.addFail("an Android build needs the NDK: set ANDROID_NDK_HOME to its folder (NDK r28c or later)").step);
        return;
    };
    const host = ndkHost(b) orelse {
        c.step.dependOn(&b.addFail("the NDK has no toolchain for this host").step);
        return;
    };
    const crt = androidCrt(b, ndk, host, t);
    c.setLibCFile(androidLibC(b, ndk, host, t));
    // libandroid.so and liblog.so of the system, as inputs of the link:
    // LLD on Windows finds no `-l:` with a full path.
    c.root_module.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ crt, "libandroid.so" }) });
    c.root_module.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ crt, "liblog.so" }) });
}

/// The folder of the C runtime of the NDK for the target and its API level.
fn androidCrt(b: *std.Build, ndk: []const u8, host: []const u8, t: std.Target) []const u8 {
    const triple = b.fmt("{s}-linux-android", .{@tagName(t.cpu.arch)});
    const sysroot = b.pathJoin(&.{ ndk, "toolchains", "llvm", "prebuilt", host, "sysroot" });
    return b.pathJoin(&.{ sysroot, "usr", "lib", triple, b.fmt("{d}", .{t.os.version_range.linux.android}) });
}

/// The libc file of the bionic of the NDK for the target: the headers and
/// the C runtime of the sysroot.
fn androidLibC(b: *std.Build, ndk: []const u8, host: []const u8, t: std.Target) std.Build.LazyPath {
    const triple = b.fmt("{s}-linux-android", .{@tagName(t.cpu.arch)});
    const sysroot = b.pathJoin(&.{ ndk, "toolchains", "llvm", "prebuilt", host, "sysroot" });
    const crt = androidCrt(b, ndk, host, t);
    // Zig 0.17 wants each key in the file, and a cc_dir for Linux.
    const text = b.fmt(
        \\include_dir={s}
        \\sys_include_dir={s}
        \\cc_dir={s}
        \\crt_dir={s}
        \\msvc_lib_dir=
        \\kernel32_lib_dir=
        \\darwin_sdk_dir=
        \\
    , .{ b.pathJoin(&.{ sysroot, "usr", "include" }), b.pathJoin(&.{ sysroot, "usr", "include", triple }), crt, crt });
    return b.addWriteFiles().add("android-libc.txt", text);
}

/// The value of `-Druntime-key`, else the key of src/bundle/runtime-key.txt
/// (64 hex digits, or empty). The build declares the option one time.
fn runtimeKey(b: *std.Build) []const u8 {
    const State = struct {
        var value: ?[]const u8 = null;
    };
    if (State.value) |v| return v;
    const v = b.option([]const u8, "runtime-key", "The Ed25519 public key in hex of the manifests of the runtimes (default: src/bundle/runtime-key.txt)") orelse
        std.mem.trim(u8, @embedFile("src/bundle/runtime-key.txt"), " \t\r\n");
    State.value = v;
    return v;
}

/// The value of `-Dcommit`. The build declares the option one time, and
/// each program gets the same value.
var commit_value: ?[]const u8 = null;
fn commitOption(b: *std.Build) []const u8 {
    if (commit_value == null) commit_value = b.option([]const u8, "commit", "The commit that `ztk version` prints (default: none)") orelse "";
    return commit_value.?;
}

/// The import name and the file of each face of Liberation 2.1.5 that the
/// Tk themes use: the regular and the bold face of Mono, Sans, and Serif.
const tk_font_files = [_][2][]const u8{
    .{ "tk_mono_regular", "LiberationMono-Regular.ttf" },
    .{ "tk_mono_bold", "LiberationMono-Bold.ttf" },
    .{ "tk_sans_regular", "LiberationSans-Regular.ttf" },
    .{ "tk_sans_bold", "LiberationSans-Bold.ttf" },
    .{ "tk_serif_regular", "LiberationSerif-Regular.ttf" },
    .{ "tk_serif_bold", "LiberationSerif-Bold.ttf" },
};
