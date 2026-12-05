//! The Vulkan renderer. It draws a scene with one instanced draw call:
//! each `Quad` is one instance, and the vertex shader makes the four
//! corners of a triangle strip. The program does not link the Vulkan
//! loader. `init` opens `libvulkan.so.1` with `DynLib`, or in a static
//! program with the ELF loader of `src/sys/elf/loader.zig`, reads
//! `vkGetInstanceProcAddr`, and reads each other function from it and
//! from `vkGetDeviceProcAddr` into two tables. Without the loader, `init`
//! gives `error.NoVulkan`, and `reason` gives the cause. The code uses Vulkan 1.0 core only. A draw
//! submits one command buffer and waits for the queue, so the CPU and the
//! GPU never share a buffer. The instance buffer grows by a factor of two.
//! The atlas page is one R8 image that uploads again when the generation
//! of the atlas changes. With validation on, a debug messenger counts the
//! messages, and the tests expect zero. `createExported` makes a target
//! that exports as a dma-buf (VK_KHR_external_memory_fd and
//! VK_EXT_external_memory_dma_buf), for the Wayland backend: with linear
//! memory, or with a DRM format modifier of the compositor through
//! VK_EXT_image_drm_format_modifier. The device enables these extensions
//! only when it has all of them. `Options.drm_device` picks the device of
//! a DRM node through VK_EXT_physical_device_drm.
//!
//! On Android the renderer draws into a swapchain of the surface of the
//! native window (`attachAndroid`, `present`). The swapchain images are
//! R8G8B8A8_UNORM, the format of the render pass, so the one pipeline draws
//! into them. The swapchain has the transform of the display
//! (`preTransform` = `currentTransform`), so the compositor does not rotate
//! the frame: the extent has the sides of the display in its natural
//! orientation, and the push constant `rot` turns the position in the
//! vertex shader by a quarter turn per step. The fragment shader turns
//! `gl_FragCoord` back to the point of the scene. With `rot` 0 both shaders
//! compute what they did before. A new size of the scene,
//! VK_ERROR_OUT_OF_DATE_KHR, or a new transform after VK_SUBOPTIMAL_KHR
//! makes a new swapchain.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const is_android = builtin.abi.isAndroid();
const scene_mod = @import("../scene.zig");
const renderer_mod = @import("renderer.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const Image = renderer_mod.Image;
const Rect = renderer_mod.Rect;

pub const c = @import("vulkan_c");

pub const available = true;

const elfload = @import("../sys/elf/loader.zig");

var reason_buf: [512]u8 = undefined;
var reason_len: usize = 0;

/// The cause of the last `error.NoVulkan` of `init`.
pub fn reason() []const u8 {
    return reason_buf[0..reason_len];
}

fn setReason(comptime fmt: []const u8, args: anytype) void {
    const out: []u8 = std.fmt.bufPrint(&reason_buf, fmt, args) catch &reason_buf;
    reason_len = out.len;
}

/// The Vulkan loader: `std.DynLib`, or the ELF loader in a static program.
const Lib = if (elfload.supported) struct {
    h: elfload.Handle,

    fn open(name: []const u8) !Lib {
        const h = elfload.open(name) catch |e| {
            setReason("{s}", .{elfload.lastError()});
            return e;
        };
        return .{ .h = h };
    }

    fn lookup(l: *Lib, comptime T: type, name: [:0]const u8) ?T {
        return @ptrCast(@alignCast(elfload.sym(l.h, name) orelse return null));
    }

    fn close(_: *Lib) void {}
} else struct {
    d: std.DynLib,

    fn open(name: []const u8) !Lib {
        const d = std.DynLib.open(name) catch |e| {
            setReason("{s}: {s}", .{ name, @errorName(e) });
            return e;
        };
        return .{ .d = d };
    }

    fn lookup(l: *Lib, comptime T: type, name: [:0]const u8) ?T {
        return l.d.lookup(T, name);
    }

    fn close(l: *Lib) void {
        l.d.close();
    }
};

const vert_spv = @embedFile("quad_vert_spv");
const frag_spv = @embedFile("quad_frag_spv");

pub const Options = struct {
    /// The index of the physical device, or null for the default.
    device_index: ?u32 = null,
    /// The name of the Vulkan loader. A name that does not exist gives `error.NoVulkan`.
    library_name: []const u8 = "libvulkan.so.1",
    /// Instance extensions that the backend needs for its surface.
    instance_extensions: []const [*:0]const u8 = &.{},
    /// The device gets VK_KHR_swapchain, or `init` fails with `error.NoSwapchain`.
    swapchain: bool = false,
    validate: bool = false,
    /// The dev_t of a DRM node (primary or render) that the device should
    /// have, from the dma-buf feedback of a compositor. A device with
    /// VK_EXT_physical_device_drm and this node wins over the default.
    /// `device_index` and ZTK_GPU win over it.
    drm_device: ?u64 = null,
};

const GetProc = *const fn (c.VkInstance, [*c]const u8) callconv(.c) c.PFN_vkVoidFunction;

const Error = error{ NoVulkan, VulkanFailed, NoDevice, NoMemoryType, OutOfMemory, NoSwapchain };

fn check(r: c.VkResult) Error!void {
    if (r != c.VK_SUCCESS) return error.VulkanFailed;
}

fn zero(comptime T: type, stype: c_uint) T {
    var v = std.mem.zeroes(T);
    v.sType = @intCast(stype);
    return v;
}

/// The functions of the loader and the instance.
const InstanceFns = struct {
    vkDestroyInstance: c.PFN_vkDestroyInstance = null,
    vkEnumeratePhysicalDevices: c.PFN_vkEnumeratePhysicalDevices = null,
    vkGetPhysicalDeviceProperties: c.PFN_vkGetPhysicalDeviceProperties = null,
    vkGetPhysicalDeviceQueueFamilyProperties: c.PFN_vkGetPhysicalDeviceQueueFamilyProperties = null,
    vkGetPhysicalDeviceMemoryProperties: c.PFN_vkGetPhysicalDeviceMemoryProperties = null,
    vkCreateDevice: c.PFN_vkCreateDevice = null,
    vkGetDeviceProcAddr: c.PFN_vkGetDeviceProcAddr = null,
    vkGetPhysicalDeviceDisplayPropertiesKHR: c.PFN_vkGetPhysicalDeviceDisplayPropertiesKHR = null,
    vkGetDisplayModePropertiesKHR: c.PFN_vkGetDisplayModePropertiesKHR = null,
    vkGetPhysicalDeviceDisplayPlanePropertiesKHR: c.PFN_vkGetPhysicalDeviceDisplayPlanePropertiesKHR = null,
    vkGetDisplayPlaneSupportedDisplaysKHR: c.PFN_vkGetDisplayPlaneSupportedDisplaysKHR = null,
    vkCreateDisplayPlaneSurfaceKHR: c.PFN_vkCreateDisplayPlaneSurfaceKHR = null,
    vkGetPhysicalDeviceSurfacePresentModesKHR: c.PFN_vkGetPhysicalDeviceSurfacePresentModesKHR = null,
    vkCreateDebugUtilsMessengerEXT: c.PFN_vkCreateDebugUtilsMessengerEXT = null,
    vkDestroyDebugUtilsMessengerEXT: c.PFN_vkDestroyDebugUtilsMessengerEXT = null,
    vkEnumerateDeviceExtensionProperties: c.PFN_vkEnumerateDeviceExtensionProperties = null,
    vkDestroySurfaceKHR: c.PFN_vkDestroySurfaceKHR = null,
    vkGetPhysicalDeviceSurfaceSupportKHR: c.PFN_vkGetPhysicalDeviceSurfaceSupportKHR = null,
    vkGetPhysicalDeviceSurfaceCapabilitiesKHR: c.PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR = null,
    vkGetPhysicalDeviceSurfaceFormatsKHR: c.PFN_vkGetPhysicalDeviceSurfaceFormatsKHR = null,
    vkGetPhysicalDeviceProperties2KHR: c.PFN_vkGetPhysicalDeviceProperties2KHR = null,
    vkGetPhysicalDeviceFormatProperties2KHR: c.PFN_vkGetPhysicalDeviceFormatProperties2KHR = null,
    vkCreateAndroidSurfaceKHR: if (is_android) c.PFN_vkCreateAndroidSurfaceKHR else ?*const fn () callconv(.c) void = null,
};

const DeviceFns = struct {
    vkDestroyDevice: c.PFN_vkDestroyDevice = null,
    vkGetDeviceQueue: c.PFN_vkGetDeviceQueue = null,
    vkCreateCommandPool: c.PFN_vkCreateCommandPool = null,
    vkDestroyCommandPool: c.PFN_vkDestroyCommandPool = null,
    vkAllocateCommandBuffers: c.PFN_vkAllocateCommandBuffers = null,
    vkBeginCommandBuffer: c.PFN_vkBeginCommandBuffer = null,
    vkEndCommandBuffer: c.PFN_vkEndCommandBuffer = null,
    vkResetCommandBuffer: c.PFN_vkResetCommandBuffer = null,
    vkQueueSubmit: c.PFN_vkQueueSubmit = null,
    vkQueueWaitIdle: c.PFN_vkQueueWaitIdle = null,
    vkDeviceWaitIdle: c.PFN_vkDeviceWaitIdle = null,
    vkAllocateMemory: c.PFN_vkAllocateMemory = null,
    vkFreeMemory: c.PFN_vkFreeMemory = null,
    vkMapMemory: c.PFN_vkMapMemory = null,
    vkUnmapMemory: c.PFN_vkUnmapMemory = null,
    vkCreateBuffer: c.PFN_vkCreateBuffer = null,
    vkDestroyBuffer: c.PFN_vkDestroyBuffer = null,
    vkGetBufferMemoryRequirements: c.PFN_vkGetBufferMemoryRequirements = null,
    vkBindBufferMemory: c.PFN_vkBindBufferMemory = null,
    vkCreateImage: c.PFN_vkCreateImage = null,
    vkDestroyImage: c.PFN_vkDestroyImage = null,
    vkGetImageMemoryRequirements: c.PFN_vkGetImageMemoryRequirements = null,
    vkBindImageMemory: c.PFN_vkBindImageMemory = null,
    vkCreateImageView: c.PFN_vkCreateImageView = null,
    vkDestroyImageView: c.PFN_vkDestroyImageView = null,
    vkCreateRenderPass: c.PFN_vkCreateRenderPass = null,
    vkDestroyRenderPass: c.PFN_vkDestroyRenderPass = null,
    vkCreateFramebuffer: c.PFN_vkCreateFramebuffer = null,
    vkDestroyFramebuffer: c.PFN_vkDestroyFramebuffer = null,
    vkCreateShaderModule: c.PFN_vkCreateShaderModule = null,
    vkDestroyShaderModule: c.PFN_vkDestroyShaderModule = null,
    vkCreateDescriptorSetLayout: c.PFN_vkCreateDescriptorSetLayout = null,
    vkDestroyDescriptorSetLayout: c.PFN_vkDestroyDescriptorSetLayout = null,
    vkCreateDescriptorPool: c.PFN_vkCreateDescriptorPool = null,
    vkDestroyDescriptorPool: c.PFN_vkDestroyDescriptorPool = null,
    vkAllocateDescriptorSets: c.PFN_vkAllocateDescriptorSets = null,
    vkUpdateDescriptorSets: c.PFN_vkUpdateDescriptorSets = null,
    vkCreatePipelineLayout: c.PFN_vkCreatePipelineLayout = null,
    vkDestroyPipelineLayout: c.PFN_vkDestroyPipelineLayout = null,
    vkCreateGraphicsPipelines: c.PFN_vkCreateGraphicsPipelines = null,
    vkDestroyPipeline: c.PFN_vkDestroyPipeline = null,
    vkCmdBeginRenderPass: c.PFN_vkCmdBeginRenderPass = null,
    vkCmdEndRenderPass: c.PFN_vkCmdEndRenderPass = null,
    vkCmdBindPipeline: c.PFN_vkCmdBindPipeline = null,
    vkCmdBindDescriptorSets: c.PFN_vkCmdBindDescriptorSets = null,
    vkCmdBindVertexBuffers: c.PFN_vkCmdBindVertexBuffers = null,
    vkCmdPushConstants: c.PFN_vkCmdPushConstants = null,
    vkCmdSetViewport: c.PFN_vkCmdSetViewport = null,
    vkCmdSetScissor: c.PFN_vkCmdSetScissor = null,
    vkCmdDraw: c.PFN_vkCmdDraw = null,
    vkCmdCopyImageToBuffer: c.PFN_vkCmdCopyImageToBuffer = null,
    vkCmdCopyBufferToImage: c.PFN_vkCmdCopyBufferToImage = null,
    vkCmdPipelineBarrier: c.PFN_vkCmdPipelineBarrier = null,
    vkGetImageSubresourceLayout: c.PFN_vkGetImageSubresourceLayout = null,
    vkGetMemoryFdKHR: c.PFN_vkGetMemoryFdKHR = null,
    vkCmdClearAttachments: c.PFN_vkCmdClearAttachments = null,
    vkGetMemoryFdPropertiesKHR: c.PFN_vkGetMemoryFdPropertiesKHR = null,
    vkGetImageDrmFormatModifierPropertiesEXT: c.PFN_vkGetImageDrmFormatModifierPropertiesEXT = null,
    vkCreateSwapchainKHR: c.PFN_vkCreateSwapchainKHR = null,
    vkDestroySwapchainKHR: c.PFN_vkDestroySwapchainKHR = null,
    vkGetSwapchainImagesKHR: c.PFN_vkGetSwapchainImagesKHR = null,
    vkAcquireNextImageKHR: c.PFN_vkAcquireNextImageKHR = null,
    vkQueuePresentKHR: c.PFN_vkQueuePresentKHR = null,
    vkCreateSemaphore: c.PFN_vkCreateSemaphore = null,
    vkDestroySemaphore: c.PFN_vkDestroySemaphore = null,
};

/// The most images of a swapchain that the renderer keeps.
const max_swap_images = 8;

/// The swapchain of a surface, and an image view, a framebuffer, and a
/// semaphore of the end of the draw for each image.
const Swap = struct {
    surface: c.VkSurfaceKHR = null,
    chain: c.VkSwapchainKHR = null,
    /// The size of the scene that the swapchain was made for.
    scene_w: u32 = 0,
    scene_h: u32 = 0,
    extent: c.VkExtent2D = .{ .width = 0, .height = 0 },
    transform: c.VkSurfaceTransformFlagBitsKHR = c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR,
    /// Quarter turns of the transform: 0 to 3.
    rot: u32 = 0,
    /// The quarter turns that the renderer draws for a surface with no
    /// transform of its own (a display plane), from the rotation option.
    forced_rot: ?u32 = null,
    /// The present mode: FIFO, or MAILBOX on a display plane that has it.
    mode: c.VkPresentModeKHR = c.VK_PRESENT_MODE_FIFO_KHR,
    count: u32 = 0,
    images: [max_swap_images]c.VkImage = @splat(null),
    views: [max_swap_images]c.VkImageView = @splat(null),
    fbs: [max_swap_images]c.VkFramebuffer = @splat(null),
    done: [max_swap_images]c.VkSemaphore = @splat(null),
    acquired: c.VkSemaphore = null,
    /// The swapchain needs a new build before the next frame.
    stale: bool = true,
};

const GlobalFns = struct {
    vkCreateInstance: c.PFN_vkCreateInstance = null,
    vkEnumerateInstanceLayerProperties: c.PFN_vkEnumerateInstanceLayerProperties = null,
    vkEnumerateInstanceExtensionProperties: c.PFN_vkEnumerateInstanceExtensionProperties = null,
};

/// An offscreen target: an RGBA 8-bit UNORM image with a framebuffer and a buffer to read it.
pub const Target = struct {
    width: u32,
    height: u32,
    image: c.VkImage = null,
    memory: c.VkDeviceMemory = null,
    view: c.VkImageView = null,
    framebuffer: c.VkFramebuffer = null,
    /// An exported target (`createExported`): the dma-buf descriptor of its
    /// memory and the layout of its one plane. The target owns the descriptor.
    fd: i32 = -1,
    stride: u32 = 0,
    offset: u32 = 0,
    /// The DRM format modifier of the memory layout of an exported target.
    modifier: u64 = 0,
    /// An imported target (`importDmabuf`): the memory belongs to a display.
    imported: bool = false,
    /// The quarter turns that `draw` gives the scene: the target has the
    /// size of the turned scene.
    turns: u32 = 0,
    /// The target has a whole image (a draw ended): `drawDamage` may keep it.
    drawn: bool = false,

    fn external(t: *const Target) bool {
        return t.fd >= 0 or t.imported;
    }
};

/// The DRM format of an exported target: bytes R, G, B, X in memory (XB24).
pub const drm_format_xbgr8888: u32 = 0x34324258;
/// The DRM format modifier of linear memory.
pub const drm_mod_linear: u64 = 0;
/// The modifier of a buffer with the layout of the driver and no explicit modifier.
pub const drm_mod_invalid: u64 = 0x00ffffffffffffff;

/// The major and minor numbers of a Linux dev_t.
pub fn devMajor(d: u64) u32 {
    return @truncate(((d >> 32) & 0xfffff000) | ((d >> 8) & 0xfff));
}

pub fn devMinor(d: u64) u32 {
    return @truncate(((d >> 12) & 0xffffff00) | (d & 0xff));
}

/// The extensions of the dma-buf export. Each one is optional: without the
/// three of `export_exts`, `canExport` is false.
const export_instance_exts = [_][*:0]const u8{ "VK_KHR_get_physical_device_properties2", "VK_KHR_external_memory_capabilities" };
const export_exts = [_][*:0]const u8{ "VK_KHR_external_memory", "VK_KHR_external_memory_fd", "VK_EXT_external_memory_dma_buf" };
const dedicated_exts = [_][*:0]const u8{ "VK_KHR_get_memory_requirements2", "VK_KHR_dedicated_allocation" };
/// The extensions of an export with a modifier that is not linear: the
/// extension and its dependencies in Vulkan 1.0.
const modifier_exts = [_][*:0]const u8{ "VK_EXT_image_drm_format_modifier", "VK_KHR_bind_memory2", "VK_KHR_image_format_list", "VK_KHR_maintenance1", "VK_KHR_sampler_ycbcr_conversion" };

const Buffer = struct {
    buf: c.VkBuffer = null,
    mem: c.VkDeviceMemory = null,
    size: u64 = 0,
    mapped: ?[*]u8 = null,
};

const atlas_size: u32 = Atlas.page_size;

/// The push constants of both shaders: the size of the scene, and the
/// quarter turns of the framebuffer (`quad.vert`, `quad.frag`).
const Push = extern struct { width: f32, height: f32, rot: u32, pad: u32 = 0 };
const push_stages = c.VK_SHADER_STAGE_VERTEX_BIT | c.VK_SHADER_STAGE_FRAGMENT_BIT;

pub const Vulkan = struct {
    gpa: std.mem.Allocator,
    lib: Lib,
    get_instance_proc: GetProc,
    global: GlobalFns = .{},
    ifn: InstanceFns = .{},
    dfn: DeviceFns = .{},
    instance_h: c.VkInstance = null,
    messenger: c.VkDebugUtilsMessengerEXT = null,
    /// Counts the messages of the validation layer.
    validation_messages: u32 = 0,
    phys: c.VkPhysicalDevice = null,
    mem_props: c.VkPhysicalDeviceMemoryProperties = undefined,
    device: c.VkDevice = null,
    queue: c.VkQueue = null,
    queue_family: u32 = 0,
    pool: c.VkCommandPool = null,
    cmd: c.VkCommandBuffer = null,
    render_pass: c.VkRenderPass = null,
    set_layout: c.VkDescriptorSetLayout = null,
    desc_pool: c.VkDescriptorPool = null,
    desc_set: c.VkDescriptorSet = null,
    pipe_layout: c.VkPipelineLayout = null,
    pipeline: c.VkPipeline = null,
    vert_module: c.VkShaderModule = null,
    frag_module: c.VkShaderModule = null,
    atlas_image: c.VkImage = null,
    atlas_mem: c.VkDeviceMemory = null,
    atlas_view: c.VkImageView = null,
    atlas_staging: Buffer = .{},
    atlas_generation: ?u32 = null,
    /// The RGBA image page of the atlas, at binding 1.
    image_image: c.VkImage = null,
    image_mem: c.VkDeviceMemory = null,
    image_view: c.VkImageView = null,
    image_staging: Buffer = .{},
    image_generation: ?u32 = null,
    instances: Buffer = .{},
    readback: Buffer = .{},
    target: ?*Target = null,
    name_buf: [256]u8 = undefined,
    name_len: usize = 0,
    debug_extension: bool = false,
    /// The device has the extensions of `export_exts`.
    export_on: bool = false,
    dedicated_on: bool = false,
    /// The device has the extensions of `modifier_exts`, with `export_exts` and `dedicated_exts`.
    modifier_on: bool = false,
    /// The device has VK_KHR_swapchain (`Options.swapchain`).
    swapchain_on: bool = false,
    /// The render pass of a swapchain image: as `render_pass`, with the
    /// image ready to present at the end.
    present_pass: c.VkRenderPass = null,
    /// The render pass of `drawDamage`: it keeps the pixels of the image.
    load_pass: c.VkRenderPass = null,
    swap: Swap = .{},

    pub fn init(gpa: std.mem.Allocator, opts: Options) !*Vulkan {
        var lib = Lib.open(opts.library_name) catch return error.NoVulkan;
        errdefer lib.close();
        const get_proc = lib.lookup(GetProc, "vkGetInstanceProcAddr") orelse {
            setReason("{s}: no vkGetInstanceProcAddr", .{opts.library_name});
            return error.NoVulkan;
        };
        const v = try gpa.create(Vulkan);
        errdefer gpa.destroy(v);
        v.* = .{ .gpa = gpa, .lib = lib, .get_instance_proc = get_proc };
        errdefer v.teardown();
        loadFns(GlobalFns, &v.global, get_proc, null);
        try v.createInstance(opts);
        try v.pickDevice(opts);
        try v.createDevice(opts);
        try v.createSwapIndependent();
        return v;
    }

    pub fn deinit(v: *Vulkan) void {
        const gpa = v.gpa;
        var lib = v.lib;
        v.teardown();
        gpa.destroy(v);
        lib.close();
    }

    fn teardown(v: *Vulkan) void {
        if (v.device != null) {
            _ = v.dfn.vkDeviceWaitIdle.?(v.device);
            v.detach();
            if (v.present_pass != null) v.dfn.vkDestroyRenderPass.?(v.device, v.present_pass, null);
            v.destroyBuffer(&v.instances);
            v.destroyBuffer(&v.readback);
            v.destroyBuffer(&v.atlas_staging);
            v.destroyBuffer(&v.image_staging);
            if (v.image_view != null) v.dfn.vkDestroyImageView.?(v.device, v.image_view, null);
            if (v.image_image != null) v.dfn.vkDestroyImage.?(v.device, v.image_image, null);
            if (v.image_mem != null) v.dfn.vkFreeMemory.?(v.device, v.image_mem, null);
            if (v.atlas_view != null) v.dfn.vkDestroyImageView.?(v.device, v.atlas_view, null);
            if (v.atlas_image != null) v.dfn.vkDestroyImage.?(v.device, v.atlas_image, null);
            if (v.atlas_mem != null) v.dfn.vkFreeMemory.?(v.device, v.atlas_mem, null);
            if (v.pipeline != null) v.dfn.vkDestroyPipeline.?(v.device, v.pipeline, null);
            if (v.pipe_layout != null) v.dfn.vkDestroyPipelineLayout.?(v.device, v.pipe_layout, null);
            if (v.vert_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.vert_module, null);
            if (v.frag_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.frag_module, null);
            if (v.desc_pool != null) v.dfn.vkDestroyDescriptorPool.?(v.device, v.desc_pool, null);
            if (v.set_layout != null) v.dfn.vkDestroyDescriptorSetLayout.?(v.device, v.set_layout, null);
            if (v.render_pass != null) v.dfn.vkDestroyRenderPass.?(v.device, v.render_pass, null);
            if (v.load_pass != null) v.dfn.vkDestroyRenderPass.?(v.device, v.load_pass, null);
            if (v.pool != null) v.dfn.vkDestroyCommandPool.?(v.device, v.pool, null);
            v.dfn.vkDestroyDevice.?(v.device, null);
            v.device = null;
        }
        if (v.messenger != null) v.ifn.vkDestroyDebugUtilsMessengerEXT.?(v.instance_h, v.messenger, null);
        if (v.instance_h != null) v.ifn.vkDestroyInstance.?(v.instance_h, null);
        v.instance_h = null;
    }

    fn loadFns(comptime T: type, table: *T, getter: anytype, handle: anytype) void {
        inline for (@typeInfo(T).@"struct".field_names) |f_name| {
            const name: [:0]const u8 = f_name;
            const p = if (@TypeOf(handle) == @TypeOf(null)) getter(null, name.ptr) else getter(handle, name.ptr);
            @field(table, f_name) = @ptrCast(p);
        }
    }

    fn hasLayer(v: *Vulkan, name: []const u8) bool {
        var n: u32 = 0;
        _ = v.global.vkEnumerateInstanceLayerProperties.?(&n, null);
        if (n == 0) return false;
        const list = v.gpa.alloc(c.VkLayerProperties, n) catch return false;
        defer v.gpa.free(list);
        _ = v.global.vkEnumerateInstanceLayerProperties.?(&n, list.ptr);
        for (list[0..n]) |lp| {
            const ln = std.mem.sliceTo(&lp.layerName, 0);
            if (std.mem.eql(u8, ln, name)) return true;
        }
        return false;
    }

    fn hasInstanceExt(v: *Vulkan, name: []const u8) bool {
        var n: u32 = 0;
        _ = v.global.vkEnumerateInstanceExtensionProperties.?(null, &n, null);
        if (n == 0) return false;
        const list = v.gpa.alloc(c.VkExtensionProperties, n) catch return false;
        defer v.gpa.free(list);
        _ = v.global.vkEnumerateInstanceExtensionProperties.?(null, &n, list.ptr);
        for (list[0..n]) |ep| if (std.mem.eql(u8, std.mem.sliceTo(&ep.extensionName, 0), name)) return true;
        return false;
    }

    /// Whether the physical device has each extension of a list.
    fn hasDeviceExts(v: *Vulkan, names: []const [*:0]const u8) bool {
        return v.hasDeviceExtsOf(v.phys, names);
    }

    fn hasDeviceExtsOf(v: *Vulkan, phys: c.VkPhysicalDevice, names: []const [*:0]const u8) bool {
        var n: u32 = 0;
        _ = v.ifn.vkEnumerateDeviceExtensionProperties.?(phys, null, &n, null);
        if (n == 0) return false;
        const list = v.gpa.alloc(c.VkExtensionProperties, n) catch return false;
        defer v.gpa.free(list);
        _ = v.ifn.vkEnumerateDeviceExtensionProperties.?(phys, null, &n, list.ptr);
        outer: for (names) |want| {
            for (list[0..n]) |ep| if (std.mem.eql(u8, std.mem.sliceTo(&ep.extensionName, 0), std.mem.span(want))) continue :outer;
            return false;
        }
        return true;
    }

    fn debugCallback(severity: c.VkDebugUtilsMessageSeverityFlagBitsEXT, _: c.VkDebugUtilsMessageTypeFlagsEXT, data: [*c]const c.VkDebugUtilsMessengerCallbackDataEXT, user: ?*anyopaque) callconv(.c) c.VkBool32 {
        const v: *Vulkan = @ptrCast(@alignCast(user.?));
        if (severity & (c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT) != 0) {
            v.validation_messages += 1;
            std.debug.print("vulkan validation: {s}\n", .{data.*.pMessage});
        }
        return c.VK_FALSE;
    }

    fn createInstance(v: *Vulkan, opts: Options) !void {
        var validate = opts.validate;
        if (std.c.getenv("ZTK_VK_VALIDATE")) |e| {
            if (std.mem.eql(u8, std.mem.span(e), "1")) validate = true;
        }
        const layer: [*:0]const u8 = "VK_LAYER_KHRONOS_validation";
        const use_layer = validate and v.hasLayer("VK_LAYER_KHRONOS_validation");
        var app = zero(c.VkApplicationInfo, c.VK_STRUCTURE_TYPE_APPLICATION_INFO);
        app.pApplicationName = "ztk";
        app.apiVersion = 1 << 22;
        var exts: [8][*:0]const u8 = undefined;
        var n_ext: usize = 0;
        for (opts.instance_extensions) |e| {
            exts[n_ext] = e;
            n_ext += 1;
        }
        for (export_instance_exts) |e| if (v.hasInstanceExt(std.mem.span(e))) {
            exts[n_ext] = e;
            n_ext += 1;
        };
        if (use_layer) {
            exts[n_ext] = "VK_EXT_debug_utils";
            n_ext += 1;
            v.debug_extension = true;
        }
        var ci = zero(c.VkInstanceCreateInfo, c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO);
        ci.pApplicationInfo = &app;
        ci.enabledExtensionCount = @intCast(n_ext);
        ci.ppEnabledExtensionNames = @ptrCast(&exts);
        if (use_layer) {
            ci.enabledLayerCount = 1;
            ci.ppEnabledLayerNames = @ptrCast(&layer);
        }
        check(v.global.vkCreateInstance.?(&ci, null, &v.instance_h)) catch return error.NoVulkan;
        loadFns(InstanceFns, &v.ifn, v.get_instance_proc, v.instance_h);
        if (use_layer and v.ifn.vkCreateDebugUtilsMessengerEXT != null) {
            var mi = zero(c.VkDebugUtilsMessengerCreateInfoEXT, c.VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT);
            mi.messageSeverity = c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT;
            mi.messageType = c.VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT | c.VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT;
            mi.pfnUserCallback = debugCallback;
            mi.pUserData = v;
            try check(v.ifn.vkCreateDebugUtilsMessengerEXT.?(v.instance_h, &mi, null, &v.messenger));
        }
    }

    /// Whether a physical device has the DRM node DEV (a dev_t), from
    /// VK_EXT_physical_device_drm. A device without the extension gives false.
    fn hasDrmNode(v: *Vulkan, pd: c.VkPhysicalDevice, dev: u64) bool {
        const get = v.ifn.vkGetPhysicalDeviceProperties2KHR orelse return false;
        if (v.ifn.vkEnumerateDeviceExtensionProperties == null) return false;
        if (!v.hasDeviceExtsOf(pd, &.{"VK_EXT_physical_device_drm"})) return false;
        var drm = zero(c.VkPhysicalDeviceDrmPropertiesEXT, c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRM_PROPERTIES_EXT);
        var p2 = zero(c.VkPhysicalDeviceProperties2, c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2);
        p2.pNext = &drm;
        get(pd, &p2);
        const major = devMajor(dev);
        const minor = devMinor(dev);
        if (drm.hasPrimary != 0 and drm.primaryMajor == major and drm.primaryMinor == minor) return true;
        return drm.hasRender != 0 and drm.renderMajor == major and drm.renderMinor == minor;
    }

    /// The names and DRM render nodes of the physical devices, one line
    /// each, for a report. The current device has a star.
    pub fn listDevices(v: *Vulkan, w: *std.Io.Writer) !void {
        var n: u32 = 0;
        try check(v.ifn.vkEnumeratePhysicalDevices.?(v.instance_h, &n, null));
        var list: [16]c.VkPhysicalDevice = undefined;
        n = @min(n, list.len);
        _ = v.ifn.vkEnumeratePhysicalDevices.?(v.instance_h, &n, &list);
        for (list[0..n], 0..) |pd, i| {
            var props: c.VkPhysicalDeviceProperties = undefined;
            v.ifn.vkGetPhysicalDeviceProperties.?(pd, &props);
            try w.print("  vulkan device {d}{s}: {s}", .{ i, if (pd == v.phys) " (used)" else "", std.mem.sliceTo(&props.deviceName, 0) });
            if (v.ifn.vkGetPhysicalDeviceProperties2KHR) |get| if (v.hasDeviceExtsOf(pd, &.{"VK_EXT_physical_device_drm"})) {
                var drm = zero(c.VkPhysicalDeviceDrmPropertiesEXT, c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRM_PROPERTIES_EXT);
                var p2 = zero(c.VkPhysicalDeviceProperties2, c.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2);
                p2.pNext = &drm;
                get(pd, &p2);
                if (drm.hasRender != 0) try w.print(", render node {d}:{d}", .{ drm.renderMajor, drm.renderMinor });
            };
            try w.print(", dma-buf export {s}, modifiers {s}\n", .{
                if (v.hasDeviceExtsOf(pd, &export_exts)) "yes" else "no",
                if (v.hasDeviceExtsOf(pd, &modifier_exts)) "yes" else "no",
            });
        }
    }

    fn pickDevice(v: *Vulkan, opts: Options) !void {
        var n: u32 = 0;
        try check(v.ifn.vkEnumeratePhysicalDevices.?(v.instance_h, &n, null));
        if (n == 0) return error.NoDevice;
        const list = try v.gpa.alloc(c.VkPhysicalDevice, n);
        defer v.gpa.free(list);
        try check(v.ifn.vkEnumeratePhysicalDevices.?(v.instance_h, &n, list.ptr));
        var want: ?u32 = opts.device_index;
        if (std.c.getenv("ZTK_GPU")) |e| want = std.fmt.parseInt(u32, std.mem.span(e), 10) catch want;
        if (want == null) if (opts.drm_device) |d| {
            for (list[0..n], 0..) |pd, i| if (v.hasDrmNode(pd, d)) {
                want = @intCast(i);
                break;
            };
        };
        var i: u32 = 0;
        while (i < n) : (i += 1) {
            if (want) |w| if (w != i) continue;
            var qn: u32 = 0;
            v.ifn.vkGetPhysicalDeviceQueueFamilyProperties.?(list[i], &qn, null);
            const qs = try v.gpa.alloc(c.VkQueueFamilyProperties, qn);
            defer v.gpa.free(qs);
            v.ifn.vkGetPhysicalDeviceQueueFamilyProperties.?(list[i], &qn, qs.ptr);
            for (qs[0..qn], 0..) |q, qi| {
                if (q.queueFlags & c.VK_QUEUE_GRAPHICS_BIT != 0) {
                    v.phys = list[i];
                    v.queue_family = @intCast(qi);
                    var props: c.VkPhysicalDeviceProperties = undefined;
                    v.ifn.vkGetPhysicalDeviceProperties.?(v.phys, &props);
                    const nm = std.mem.sliceTo(&props.deviceName, 0);
                    v.name_len = @min(nm.len, v.name_buf.len);
                    @memcpy(v.name_buf[0..v.name_len], nm[0..v.name_len]);
                    v.ifn.vkGetPhysicalDeviceMemoryProperties.?(v.phys, &v.mem_props);
                    return;
                }
            }
        }
        return error.NoDevice;
    }

    fn createDevice(v: *Vulkan, opts: Options) !void {
        const prio: f32 = 1;
        var qi = zero(c.VkDeviceQueueCreateInfo, c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO);
        qi.queueFamilyIndex = v.queue_family;
        qi.queueCount = 1;
        qi.pQueuePriorities = &prio;
        var exts: [export_exts.len + dedicated_exts.len + modifier_exts.len + 1][*:0]const u8 = undefined;
        var n_ext: usize = 0;
        if (opts.swapchain) {
            const sw = [_][*:0]const u8{"VK_KHR_swapchain"};
            if (v.ifn.vkEnumerateDeviceExtensionProperties == null or !v.hasDeviceExts(&sw)) {
                setReason("{s} has no VK_KHR_swapchain", .{v.deviceName()});
                return error.NoSwapchain;
            }
            exts[n_ext] = sw[0];
            n_ext += 1;
            v.swapchain_on = true;
        }
        if (v.ifn.vkEnumerateDeviceExtensionProperties != null and v.hasDeviceExts(&export_exts)) {
            v.export_on = true;
            for (export_exts) |e| {
                exts[n_ext] = e;
                n_ext += 1;
            }
            if (v.hasDeviceExts(&dedicated_exts)) {
                v.dedicated_on = true;
                for (dedicated_exts) |e| {
                    exts[n_ext] = e;
                    n_ext += 1;
                }
                if (v.hasDeviceExts(&modifier_exts) and v.ifn.vkGetPhysicalDeviceFormatProperties2KHR != null) {
                    v.modifier_on = true;
                    for (modifier_exts) |e| {
                        exts[n_ext] = e;
                        n_ext += 1;
                    }
                }
            }
        }
        var ci = zero(c.VkDeviceCreateInfo, c.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO);
        ci.queueCreateInfoCount = 1;
        ci.pQueueCreateInfos = &qi;
        ci.enabledExtensionCount = @intCast(n_ext);
        ci.ppEnabledExtensionNames = @ptrCast(&exts);
        try check(v.ifn.vkCreateDevice.?(v.phys, &ci, null, &v.device));
        const getter = v.ifn.vkGetDeviceProcAddr.?;
        loadFns(DeviceFns, &v.dfn, getter, v.device);
        v.dfn.vkGetDeviceQueue.?(v.device, v.queue_family, 0, &v.queue);
        if (v.dfn.vkGetMemoryFdKHR == null or v.dfn.vkGetImageSubresourceLayout == null) v.export_on = false;
        if (v.dfn.vkGetImageDrmFormatModifierPropertiesEXT == null) v.modifier_on = false;
    }

    /// One mode of a display: the size in pixels and the refresh rate in millihertz.
    pub const DisplayMode = struct { width: u32, height: u32, refresh_mhz: u32 };
    pub const DisplayEntry = struct { name: []const u8, modes: []DisplayMode };

    /// Lists the displays of the physical device and their modes. It needs the instance
    /// extensions `VK_KHR_surface` and `VK_KHR_display`. It changes no state. The caller
    /// frees the result with `freeDisplays`.
    pub fn displays(v: *Vulkan, gpa: std.mem.Allocator) ![]DisplayEntry {
        const get_props = v.ifn.vkGetPhysicalDeviceDisplayPropertiesKHR orelse return error.NoDisplayExtension;
        const get_modes = v.ifn.vkGetDisplayModePropertiesKHR orelse return error.NoDisplayExtension;
        var n: u32 = 0;
        try check(get_props(v.phys, &n, null));
        const props = try gpa.alloc(c.VkDisplayPropertiesKHR, n);
        defer gpa.free(props);
        try check(get_props(v.phys, &n, props.ptr));
        var out = try gpa.alloc(DisplayEntry, n);
        var made: usize = 0;
        errdefer {
            for (out[0..made]) |e| {
                gpa.free(e.name);
                gpa.free(e.modes);
            }
            gpa.free(out);
        }
        for (props[0..n]) |p| {
            const name = if (p.displayName) |nm| try gpa.dupe(u8, std.mem.span(nm)) else try gpa.dupe(u8, "display");
            errdefer gpa.free(name);
            var mn: u32 = 0;
            try check(get_modes(v.phys, p.display, &mn, null));
            const mprops = try gpa.alloc(c.VkDisplayModePropertiesKHR, mn);
            defer gpa.free(mprops);
            try check(get_modes(v.phys, p.display, &mn, mprops.ptr));
            const modes = try gpa.alloc(DisplayMode, mn);
            for (mprops[0..mn], modes) |mp, *m| m.* = .{ .width = mp.parameters.visibleRegion.width, .height = mp.parameters.visibleRegion.height, .refresh_mhz = mp.parameters.refreshRate };
            out[made] = .{ .name = name, .modes = modes };
            made += 1;
        }
        return out;
    }

    pub fn freeDisplays(gpa: std.mem.Allocator, list: []DisplayEntry) void {
        for (list) |e| {
            gpa.free(e.name);
            gpa.free(e.modes);
        }
        gpa.free(list);
    }

    pub fn deviceName(v: *const Vulkan) []const u8 {
        return v.name_buf[0..v.name_len];
    }

    /// The instance handle, for the backend that makes a surface.
    pub fn instance(v: *const Vulkan) *anyopaque {
        return @ptrCast(v.instance_h.?);
    }

    // ---- Memory ----

    fn memoryType(v: *const Vulkan, bits: u32, flags: c.VkMemoryPropertyFlags) !u32 {
        var i: u32 = 0;
        while (i < v.mem_props.memoryTypeCount) : (i += 1) {
            if (bits & (@as(u32, 1) << @intCast(i)) != 0 and v.mem_props.memoryTypes[i].propertyFlags & flags == flags) return i;
        }
        return error.NoMemoryType;
    }

    fn createBuffer(v: *Vulkan, b: *Buffer, size: u64, usage: c.VkBufferUsageFlags) !void {
        var bi = zero(c.VkBufferCreateInfo, c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO);
        bi.size = size;
        bi.usage = usage;
        bi.sharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
        try check(v.dfn.vkCreateBuffer.?(v.device, &bi, null, &b.buf));
        errdefer v.dfn.vkDestroyBuffer.?(v.device, b.buf, null);
        var req: c.VkMemoryRequirements = undefined;
        v.dfn.vkGetBufferMemoryRequirements.?(v.device, b.buf, &req);
        var ai = zero(c.VkMemoryAllocateInfo, c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO);
        ai.allocationSize = req.size;
        ai.memoryTypeIndex = try v.memoryType(req.memoryTypeBits, c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        try check(v.dfn.vkAllocateMemory.?(v.device, &ai, null, &b.mem));
        errdefer v.dfn.vkFreeMemory.?(v.device, b.mem, null);
        try check(v.dfn.vkBindBufferMemory.?(v.device, b.buf, b.mem, 0));
        var p: ?*anyopaque = null;
        try check(v.dfn.vkMapMemory.?(v.device, b.mem, 0, std.math.maxInt(u64), 0, &p));
        b.mapped = @ptrCast(p);
        b.size = size;
    }

    fn destroyBuffer(v: *Vulkan, b: *Buffer) void {
        if (b.buf == null) return;
        v.dfn.vkUnmapMemory.?(v.device, b.mem);
        v.dfn.vkDestroyBuffer.?(v.device, b.buf, null);
        v.dfn.vkFreeMemory.?(v.device, b.mem, null);
        b.* = .{};
    }

    fn createImage(v: *Vulkan, w: u32, h: u32, format: c.VkFormat, usage: c.VkImageUsageFlags, image: *c.VkImage, mem: *c.VkDeviceMemory) !void {
        var ii = zero(c.VkImageCreateInfo, c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO);
        ii.imageType = c.VK_IMAGE_TYPE_2D;
        ii.format = format;
        ii.extent = .{ .width = w, .height = h, .depth = 1 };
        ii.mipLevels = 1;
        ii.arrayLayers = 1;
        ii.samples = c.VK_SAMPLE_COUNT_1_BIT;
        ii.tiling = c.VK_IMAGE_TILING_OPTIMAL;
        ii.usage = usage;
        ii.sharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
        ii.initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED;
        try check(v.dfn.vkCreateImage.?(v.device, &ii, null, image));
        errdefer v.dfn.vkDestroyImage.?(v.device, image.*, null);
        var req: c.VkMemoryRequirements = undefined;
        v.dfn.vkGetImageMemoryRequirements.?(v.device, image.*, &req);
        var ai = zero(c.VkMemoryAllocateInfo, c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO);
        ai.allocationSize = req.size;
        ai.memoryTypeIndex = try v.memoryType(req.memoryTypeBits, c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        try check(v.dfn.vkAllocateMemory.?(v.device, &ai, null, mem));
        errdefer v.dfn.vkFreeMemory.?(v.device, mem.*, null);
        try check(v.dfn.vkBindImageMemory.?(v.device, image.*, mem.*, 0));
    }

    fn createView(v: *Vulkan, image: c.VkImage, format: c.VkFormat) !c.VkImageView {
        var vi = zero(c.VkImageViewCreateInfo, c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO);
        vi.image = image;
        vi.viewType = c.VK_IMAGE_VIEW_TYPE_2D;
        vi.format = format;
        vi.subresourceRange = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 };
        var view: c.VkImageView = null;
        try check(v.dfn.vkCreateImageView.?(v.device, &vi, null, &view));
        return view;
    }

    // ---- The fixed objects ----

    fn shaderModule(v: *Vulkan, code: []const u8) !c.VkShaderModule {
        var mi = zero(c.VkShaderModuleCreateInfo, c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO);
        mi.codeSize = code.len;
        // The embedded file has the alignment of a byte, so copy it to aligned memory.
        const words = try v.gpa.alloc(u32, code.len / 4);
        defer v.gpa.free(words);
        @memcpy(std.mem.sliceAsBytes(words), code);
        mi.pCode = words.ptr;
        var m: c.VkShaderModule = null;
        try check(v.dfn.vkCreateShaderModule.?(v.device, &mi, null, &m));
        return m;
    }

    fn createSwapIndependent(v: *Vulkan) !void {
        // The command pool and the command buffer.
        var pi = zero(c.VkCommandPoolCreateInfo, c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO);
        pi.queueFamilyIndex = v.queue_family;
        pi.flags = c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
        try check(v.dfn.vkCreateCommandPool.?(v.device, &pi, null, &v.pool));
        var ai = zero(c.VkCommandBufferAllocateInfo, c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO);
        ai.commandPool = v.pool;
        ai.level = c.VK_COMMAND_BUFFER_LEVEL_PRIMARY;
        ai.commandBufferCount = 1;
        try check(v.dfn.vkAllocateCommandBuffers.?(v.device, &ai, &v.cmd));

        // The render pass: clear, draw, and leave the image ready to copy.
        var att = std.mem.zeroes(c.VkAttachmentDescription);
        att.format = c.VK_FORMAT_R8G8B8A8_UNORM;
        att.samples = c.VK_SAMPLE_COUNT_1_BIT;
        att.loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR;
        att.storeOp = c.VK_ATTACHMENT_STORE_OP_STORE;
        att.stencilLoadOp = c.VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        att.stencilStoreOp = c.VK_ATTACHMENT_STORE_OP_DONT_CARE;
        att.initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED;
        att.finalLayout = c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        const ref = c.VkAttachmentReference{ .attachment = 0, .layout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL };
        var sub = std.mem.zeroes(c.VkSubpassDescription);
        sub.pipelineBindPoint = c.VK_PIPELINE_BIND_POINT_GRAPHICS;
        sub.colorAttachmentCount = 1;
        sub.pColorAttachments = &ref;
        var rp = zero(c.VkRenderPassCreateInfo, c.VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO);
        rp.attachmentCount = 1;
        rp.pAttachments = &att;
        rp.subpassCount = 1;
        rp.pSubpasses = &sub;
        try check(v.dfn.vkCreateRenderPass.?(v.device, &rp, null, &v.render_pass));
        {
            // The same attachment with its pixels kept: a pass that is
            // compatible with the framebuffers and the pipeline of the first.
            var keep = att;
            keep.loadOp = c.VK_ATTACHMENT_LOAD_OP_LOAD;
            keep.initialLayout = c.VK_IMAGE_LAYOUT_GENERAL;
            var rk = rp;
            rk.pAttachments = &keep;
            try check(v.dfn.vkCreateRenderPass.?(v.device, &rk, null, &v.load_pass));
        }
        if (v.swapchain_on) {
            // The same attachment, so the pipeline fits both passes.
            att.finalLayout = c.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
            // The draw waits for the acquire of the image.
            var dep = std.mem.zeroes(c.VkSubpassDependency);
            dep.srcSubpass = c.VK_SUBPASS_EXTERNAL;
            dep.dstSubpass = 0;
            dep.srcStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
            dep.dstStageMask = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
            dep.dstAccessMask = c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
            rp.dependencyCount = 1;
            rp.pDependencies = &dep;
            try check(v.dfn.vkCreateRenderPass.?(v.device, &rp, null, &v.present_pass));
        }

        // The descriptor set of the atlas: the coverage page at binding 0
        // and the image page at binding 1.
        var bindings: [2]c.VkDescriptorSetLayoutBinding = .{ std.mem.zeroes(c.VkDescriptorSetLayoutBinding), std.mem.zeroes(c.VkDescriptorSetLayoutBinding) };
        for (&bindings, 0..) |*binding, k| {
            binding.binding = @intCast(k);
            binding.descriptorType = c.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE;
            binding.descriptorCount = 1;
            binding.stageFlags = c.VK_SHADER_STAGE_FRAGMENT_BIT;
        }
        var li = zero(c.VkDescriptorSetLayoutCreateInfo, c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO);
        li.bindingCount = 2;
        li.pBindings = &bindings;
        try check(v.dfn.vkCreateDescriptorSetLayout.?(v.device, &li, null, &v.set_layout));
        const psize = c.VkDescriptorPoolSize{ .type = c.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, .descriptorCount = 2 };
        var dpi = zero(c.VkDescriptorPoolCreateInfo, c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO);
        dpi.maxSets = 1;
        dpi.poolSizeCount = 1;
        dpi.pPoolSizes = &psize;
        try check(v.dfn.vkCreateDescriptorPool.?(v.device, &dpi, null, &v.desc_pool));
        var dai = zero(c.VkDescriptorSetAllocateInfo, c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO);
        dai.descriptorPool = v.desc_pool;
        dai.descriptorSetCount = 1;
        dai.pSetLayouts = &v.set_layout;
        try check(v.dfn.vkAllocateDescriptorSets.?(v.device, &dai, &v.desc_set));

        // The atlas image, its view, and its staging buffer.
        try v.createImage(atlas_size, atlas_size, c.VK_FORMAT_R8_UNORM, c.VK_IMAGE_USAGE_SAMPLED_BIT | c.VK_IMAGE_USAGE_TRANSFER_DST_BIT, &v.atlas_image, &v.atlas_mem);
        v.atlas_view = try v.createView(v.atlas_image, c.VK_FORMAT_R8_UNORM);
        try v.createBuffer(&v.atlas_staging, @as(u64, atlas_size) * atlas_size, c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        try v.createImage(atlas_size, atlas_size, c.VK_FORMAT_R8G8B8A8_UNORM, c.VK_IMAGE_USAGE_SAMPLED_BIT | c.VK_IMAGE_USAGE_TRANSFER_DST_BIT, &v.image_image, &v.image_mem);
        v.image_view = try v.createView(v.image_image, c.VK_FORMAT_R8G8B8A8_UNORM);
        try v.createBuffer(&v.image_staging, @as(u64, atlas_size) * atlas_size * 4, c.VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        const infos = [2]c.VkDescriptorImageInfo{
            .{ .sampler = null, .imageView = v.atlas_view, .imageLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL },
            .{ .sampler = null, .imageView = v.image_view, .imageLayout = c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL },
        };
        var writes: [2]c.VkWriteDescriptorSet = undefined;
        for (&writes, 0..) |*wr, k| {
            wr.* = zero(c.VkWriteDescriptorSet, c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET);
            wr.dstSet = v.desc_set;
            wr.dstBinding = @intCast(k);
            wr.descriptorCount = 1;
            wr.descriptorType = c.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE;
            wr.pImageInfo = &infos[k];
        }
        v.dfn.vkUpdateDescriptorSets.?(v.device, 2, &writes, 0, null);

        // The pipeline.
        v.vert_module = try v.shaderModule(vert_spv);
        v.frag_module = try v.shaderModule(frag_spv);
        var stages: [2]c.VkPipelineShaderStageCreateInfo = undefined;
        stages[0] = zero(c.VkPipelineShaderStageCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO);
        stages[0].stage = c.VK_SHADER_STAGE_VERTEX_BIT;
        stages[0].module = v.vert_module;
        stages[0].pName = "main";
        stages[1] = zero(c.VkPipelineShaderStageCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO);
        stages[1].stage = c.VK_SHADER_STAGE_FRAGMENT_BIT;
        stages[1].module = v.frag_module;
        stages[1].pName = "main";
        const vb = c.VkVertexInputBindingDescription{ .binding = 0, .stride = @sizeOf(Quad), .inputRate = c.VK_VERTEX_INPUT_RATE_INSTANCE };
        var attrs: [10]c.VkVertexInputAttributeDescription = undefined;
        inline for (0..9) |i| attrs[i] = .{ .location = i, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = i * 16 };
        attrs[9] = .{ .location = 9, .binding = 0, .format = c.VK_FORMAT_R32_UINT, .offset = @offsetOf(Quad, "kind") };
        var vi = zero(c.VkPipelineVertexInputStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO);
        vi.vertexBindingDescriptionCount = 1;
        vi.pVertexBindingDescriptions = &vb;
        vi.vertexAttributeDescriptionCount = 10;
        vi.pVertexAttributeDescriptions = &attrs;
        var ia = zero(c.VkPipelineInputAssemblyStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO);
        ia.topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP;
        var vp = zero(c.VkPipelineViewportStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO);
        vp.viewportCount = 1;
        vp.scissorCount = 1;
        var rs = zero(c.VkPipelineRasterizationStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO);
        rs.polygonMode = c.VK_POLYGON_MODE_FILL;
        rs.cullMode = c.VK_CULL_MODE_NONE;
        rs.frontFace = c.VK_FRONT_FACE_COUNTER_CLOCKWISE;
        rs.lineWidth = 1;
        var ms = zero(c.VkPipelineMultisampleStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO);
        ms.rasterizationSamples = c.VK_SAMPLE_COUNT_1_BIT;
        var cba = std.mem.zeroes(c.VkPipelineColorBlendAttachmentState);
        cba.blendEnable = c.VK_TRUE;
        cba.srcColorBlendFactor = c.VK_BLEND_FACTOR_ONE;
        cba.dstColorBlendFactor = c.VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        cba.colorBlendOp = c.VK_BLEND_OP_ADD;
        // The alpha of the target stays 1.
        cba.srcAlphaBlendFactor = c.VK_BLEND_FACTOR_ZERO;
        cba.dstAlphaBlendFactor = c.VK_BLEND_FACTOR_ONE;
        cba.alphaBlendOp = c.VK_BLEND_OP_ADD;
        cba.colorWriteMask = c.VK_COLOR_COMPONENT_R_BIT | c.VK_COLOR_COMPONENT_G_BIT | c.VK_COLOR_COMPONENT_B_BIT | c.VK_COLOR_COMPONENT_A_BIT;
        var cb = zero(c.VkPipelineColorBlendStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO);
        cb.attachmentCount = 1;
        cb.pAttachments = &cba;
        const dyn = [_]c.VkDynamicState{ c.VK_DYNAMIC_STATE_VIEWPORT, c.VK_DYNAMIC_STATE_SCISSOR };
        var ds = zero(c.VkPipelineDynamicStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO);
        ds.dynamicStateCount = 2;
        ds.pDynamicStates = &dyn;
        const pcr = c.VkPushConstantRange{ .stageFlags = push_stages, .offset = 0, .size = @sizeOf(Push) };
        var pl = zero(c.VkPipelineLayoutCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO);
        pl.setLayoutCount = 1;
        pl.pSetLayouts = &v.set_layout;
        pl.pushConstantRangeCount = 1;
        pl.pPushConstantRanges = &pcr;
        try check(v.dfn.vkCreatePipelineLayout.?(v.device, &pl, null, &v.pipe_layout));
        var gp = zero(c.VkGraphicsPipelineCreateInfo, c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO);
        gp.stageCount = 2;
        gp.pStages = &stages;
        gp.pVertexInputState = &vi;
        gp.pInputAssemblyState = &ia;
        gp.pViewportState = &vp;
        gp.pRasterizationState = &rs;
        gp.pMultisampleState = &ms;
        gp.pColorBlendState = &cb;
        gp.pDynamicState = &ds;
        gp.layout = v.pipe_layout;
        gp.renderPass = v.render_pass;
        gp.subpass = 0;
        try check(v.dfn.vkCreateGraphicsPipelines.?(v.device, null, 1, &gp, null, &v.pipeline));
        // The instance buffer starts with room for 1024 quads.
        try v.createBuffer(&v.instances, 1024 * @sizeOf(Quad), c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    }

    // ---- Targets ----

    /// An offscreen target of a size. The format is RGBA 8-bit UNORM.
    pub fn createOffscreen(v: *Vulkan, width: u32, height: u32) !*Target {
        const t = try v.gpa.create(Target);
        errdefer v.gpa.destroy(t);
        t.* = .{ .width = width, .height = height };
        try v.createImage(width, height, c.VK_FORMAT_R8G8B8A8_UNORM, c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT, &t.image, &t.memory);
        errdefer {
            v.dfn.vkDestroyImage.?(v.device, t.image, null);
            v.dfn.vkFreeMemory.?(v.device, t.memory, null);
        }
        t.view = try v.createView(t.image, c.VK_FORMAT_R8G8B8A8_UNORM);
        errdefer v.dfn.vkDestroyImageView.?(v.device, t.view, null);
        var fi = zero(c.VkFramebufferCreateInfo, c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO);
        fi.renderPass = v.render_pass;
        fi.attachmentCount = 1;
        fi.pAttachments = &t.view;
        fi.width = width;
        fi.height = height;
        fi.layers = 1;
        try check(v.dfn.vkCreateFramebuffer.?(v.device, &fi, null, &t.framebuffer));
        if (v.target == null) v.target = t;
        return t;
    }

    /// Whether `createExported` can work: the device has the extensions of the dma-buf export.
    pub fn canExport(v: *const Vulkan) bool {
        return v.export_on;
    }

    /// The modifiers of MODS that the device can draw into and export as
    /// one plane of R8G8B8A8_UNORM, in the order of MODS. Linear comes
    /// first when MODS has it, because the linear path needs no extension.
    pub fn exportModifiers(v: *Vulkan, mods: []const u64, out: []u64) []u64 {
        var n: usize = 0;
        if (!v.export_on) return out[0..0];
        if (std.mem.indexOfScalar(u64, mods, drm_mod_linear) != null and n < out.len) {
            out[n] = drm_mod_linear;
            n += 1;
        }
        if (!v.modifier_on) return out[0..n];
        var list = zero(c.VkDrmFormatModifierPropertiesListEXT, c.VK_STRUCTURE_TYPE_DRM_FORMAT_MODIFIER_PROPERTIES_LIST_EXT);
        var fp = zero(c.VkFormatProperties2, c.VK_STRUCTURE_TYPE_FORMAT_PROPERTIES_2);
        fp.pNext = &list;
        const get = v.ifn.vkGetPhysicalDeviceFormatProperties2KHR.?;
        get(v.phys, c.VK_FORMAT_R8G8B8A8_UNORM, &fp);
        var props: [64]c.VkDrmFormatModifierPropertiesEXT = undefined;
        list.drmFormatModifierCount = @min(list.drmFormatModifierCount, props.len);
        list.pDrmFormatModifierProperties = &props;
        get(v.phys, c.VK_FORMAT_R8G8B8A8_UNORM, &fp);
        const need: u32 = c.VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | c.VK_FORMAT_FEATURE_TRANSFER_SRC_BIT;
        for (mods) |m| {
            if (m == drm_mod_linear or m == drm_mod_invalid) continue;
            for (props[0..list.drmFormatModifierCount]) |p| {
                if (p.drmFormatModifier != m or p.drmFormatModifierPlaneCount != 1) continue;
                if (p.drmFormatModifierTilingFeatures & need != need) continue;
                if (n < out.len) {
                    out[n] = m;
                    n += 1;
                }
            }
        }
        return out[0..n];
    }

    /// A target that exports as a dma-buf: one plane of the DRM format
    /// `drm_format_xbgr8888`. With linear in MODS (or MODS empty) the image
    /// has linear memory. Else the driver picks one of MODS through
    /// VK_EXT_image_drm_format_modifier, and `Target.modifier` has it.
    /// MODS comes from `exportModifiers`. A compositor reads the image
    /// through `zwp_linux_dmabuf_v1`. A draw waits for the queue, so the
    /// image is complete when `draw` returns.
    /// A target in the memory of a dma-buf of a display: a linear XB24
    /// buffer (bytes R, G, B, X) of `width` x `height` pixels with `stride`
    /// bytes in a row, such as a dumb buffer of a KMS device. The GPU draws
    /// into the memory that the display scans out. `draw` turns the scene by
    /// `quarter_turns`. It takes FD on success.
    pub fn importDmabuf(v: *Vulkan, fd: i32, width: u32, height: u32, stride: u32, quarter_turns: u32) !*Target {
        if (!v.export_on or !v.modifier_on or v.dfn.vkGetMemoryFdPropertiesKHR == null) {
            setReason("{s}: no import of a dma-buf (VK_EXT_external_memory_dma_buf, VK_EXT_image_drm_format_modifier)", .{v.deviceName()});
            return error.NoExport;
        }
        const t = try v.gpa.create(Target);
        errdefer v.gpa.destroy(t);
        t.* = .{ .width = width, .height = height, .stride = stride, .imported = true, .turns = quarter_turns & 3 };
        const plane = c.VkSubresourceLayout{ .offset = 0, .size = 0, .rowPitch = stride, .arrayPitch = 0, .depthPitch = 0 };
        var explicit = zero(c.VkImageDrmFormatModifierExplicitCreateInfoEXT, c.VK_STRUCTURE_TYPE_IMAGE_DRM_FORMAT_MODIFIER_EXPLICIT_CREATE_INFO_EXT);
        explicit.drmFormatModifier = drm_mod_linear;
        explicit.drmFormatModifierPlaneCount = 1;
        explicit.pPlaneLayouts = &plane;
        var ext_info = zero(c.VkExternalMemoryImageCreateInfo, c.VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO);
        ext_info.handleTypes = c.VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
        ext_info.pNext = &explicit;
        var ii = zero(c.VkImageCreateInfo, c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO);
        ii.pNext = &ext_info;
        ii.imageType = c.VK_IMAGE_TYPE_2D;
        ii.format = c.VK_FORMAT_R8G8B8A8_UNORM;
        ii.extent = .{ .width = width, .height = height, .depth = 1 };
        ii.mipLevels = 1;
        ii.arrayLayers = 1;
        ii.samples = c.VK_SAMPLE_COUNT_1_BIT;
        ii.tiling = c.VK_IMAGE_TILING_DRM_FORMAT_MODIFIER_EXT;
        ii.usage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
        ii.sharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
        ii.initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED;
        const cr = v.dfn.vkCreateImage.?(v.device, &ii, null, &t.image);
        if (cr != c.VK_SUCCESS) {
            setReason("{s}: no linear image of {d} bytes a row (vkCreateImage gave {d})", .{ v.deviceName(), stride, cr });
            return error.NoExport;
        }
        errdefer v.dfn.vkDestroyImage.?(v.device, t.image, null);
        var req: c.VkMemoryRequirements = undefined;
        v.dfn.vkGetImageMemoryRequirements.?(v.device, t.image, &req);
        var fdp = zero(c.VkMemoryFdPropertiesKHR, c.VK_STRUCTURE_TYPE_MEMORY_FD_PROPERTIES_KHR);
        try check(v.dfn.vkGetMemoryFdPropertiesKHR.?(v.device, c.VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT, fd, &fdp));
        var dedicated = zero(c.VkMemoryDedicatedAllocateInfo, c.VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO);
        dedicated.image = t.image;
        var import_info = zero(c.VkImportMemoryFdInfoKHR, c.VK_STRUCTURE_TYPE_IMPORT_MEMORY_FD_INFO_KHR);
        import_info.handleType = c.VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
        import_info.fd = fd;
        if (v.dedicated_on) import_info.pNext = &dedicated;
        var ai = zero(c.VkMemoryAllocateInfo, c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO);
        ai.pNext = &import_info;
        ai.allocationSize = req.size;
        ai.memoryTypeIndex = try v.memoryType(req.memoryTypeBits & fdp.memoryTypeBits, 0);
        const ar = v.dfn.vkAllocateMemory.?(v.device, &ai, null, &t.memory);
        if (ar != c.VK_SUCCESS) {
            const end = std.os.linux.lseek(fd, 0, std.os.linux.SEEK.END);
            setReason("{s}: no import of the dma-buf (vkAllocateMemory gave {d}; the image needs {d} bytes, the dma-buf has {d})", .{ v.deviceName(), ar, req.size, end });
            return error.NoExport;
        }
        errdefer v.dfn.vkFreeMemory.?(v.device, t.memory, null);
        try check(v.dfn.vkBindImageMemory.?(v.device, t.image, t.memory, 0));
        t.view = try v.createView(t.image, c.VK_FORMAT_R8G8B8A8_UNORM);
        errdefer v.dfn.vkDestroyImageView.?(v.device, t.view, null);
        var fi = zero(c.VkFramebufferCreateInfo, c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO);
        fi.renderPass = v.render_pass;
        fi.attachmentCount = 1;
        fi.pAttachments = &t.view;
        fi.width = width;
        fi.height = height;
        fi.layers = 1;
        try check(v.dfn.vkCreateFramebuffer.?(v.device, &fi, null, &t.framebuffer));
        return t;
    }

    pub fn createExported(v: *Vulkan, width: u32, height: u32, mods: []const u64) !*Target {
        if (!v.export_on) return error.NoExport;
        const linear = mods.len == 0 or std.mem.indexOfScalar(u64, mods, drm_mod_linear) != null;
        if (!linear and !v.modifier_on) return error.NoExport;
        const t = try v.gpa.create(Target);
        errdefer v.gpa.destroy(t);
        t.* = .{ .width = width, .height = height };
        var mod_list = zero(c.VkImageDrmFormatModifierListCreateInfoEXT, c.VK_STRUCTURE_TYPE_IMAGE_DRM_FORMAT_MODIFIER_LIST_CREATE_INFO_EXT);
        mod_list.drmFormatModifierCount = @intCast(mods.len);
        mod_list.pDrmFormatModifiers = mods.ptr;
        var ext_info = zero(c.VkExternalMemoryImageCreateInfo, c.VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_IMAGE_CREATE_INFO);
        ext_info.handleTypes = c.VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
        if (!linear) ext_info.pNext = &mod_list;
        var ii = zero(c.VkImageCreateInfo, c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO);
        ii.pNext = &ext_info;
        ii.imageType = c.VK_IMAGE_TYPE_2D;
        ii.format = c.VK_FORMAT_R8G8B8A8_UNORM;
        ii.extent = .{ .width = width, .height = height, .depth = 1 };
        ii.mipLevels = 1;
        ii.arrayLayers = 1;
        ii.samples = c.VK_SAMPLE_COUNT_1_BIT;
        ii.tiling = if (linear) c.VK_IMAGE_TILING_LINEAR else c.VK_IMAGE_TILING_DRM_FORMAT_MODIFIER_EXT;
        ii.usage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
        ii.sharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
        ii.initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED;
        const cr = v.dfn.vkCreateImage.?(v.device, &ii, null, &t.image);
        if (cr != c.VK_SUCCESS) {
            setReason("{s}: no image with the modifiers of the compositor (vkCreateImage gave {d})", .{ v.deviceName(), cr });
            return error.NoExport;
        }
        errdefer v.dfn.vkDestroyImage.?(v.device, t.image, null);
        var req: c.VkMemoryRequirements = undefined;
        v.dfn.vkGetImageMemoryRequirements.?(v.device, t.image, &req);
        var dedicated = zero(c.VkMemoryDedicatedAllocateInfo, c.VK_STRUCTURE_TYPE_MEMORY_DEDICATED_ALLOCATE_INFO);
        dedicated.image = t.image;
        var export_info = zero(c.VkExportMemoryAllocateInfo, c.VK_STRUCTURE_TYPE_EXPORT_MEMORY_ALLOCATE_INFO);
        export_info.handleTypes = c.VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
        if (v.dedicated_on) export_info.pNext = &dedicated;
        if (!linear and !v.dedicated_on) return error.NoExport;
        var ai = zero(c.VkMemoryAllocateInfo, c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO);
        ai.pNext = &export_info;
        ai.allocationSize = req.size;
        ai.memoryTypeIndex = v.memoryType(req.memoryTypeBits, c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT) catch try v.memoryType(req.memoryTypeBits, 0);
        const ar = v.dfn.vkAllocateMemory.?(v.device, &ai, null, &t.memory);
        if (ar != c.VK_SUCCESS) {
            setReason("{s}: no exportable memory (vkAllocateMemory gave {d})", .{ v.deviceName(), ar });
            return error.NoExport;
        }
        errdefer v.dfn.vkFreeMemory.?(v.device, t.memory, null);
        try check(v.dfn.vkBindImageMemory.?(v.device, t.image, t.memory, 0));
        var gi = zero(c.VkMemoryGetFdInfoKHR, c.VK_STRUCTURE_TYPE_MEMORY_GET_FD_INFO_KHR);
        gi.memory = t.memory;
        gi.handleType = c.VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT;
        var fd: c_int = -1;
        const fr = v.dfn.vkGetMemoryFdKHR.?(v.device, &gi, &fd);
        if (fr != c.VK_SUCCESS) {
            setReason("{s}: no dma-buf of the memory (vkGetMemoryFdKHR gave {d})", .{ v.deviceName(), fr });
            return error.NoExport;
        }
        t.fd = fd;
        errdefer _ = std.os.linux.close(t.fd);
        if (!linear) {
            var mp = zero(c.VkImageDrmFormatModifierPropertiesEXT, c.VK_STRUCTURE_TYPE_IMAGE_DRM_FORMAT_MODIFIER_PROPERTIES_EXT);
            try check(v.dfn.vkGetImageDrmFormatModifierPropertiesEXT.?(v.device, t.image, &mp));
            t.modifier = mp.drmFormatModifier;
        }
        // The layout of a modifier image is the layout of its memory plane.
        const aspect: c.VkImageAspectFlags = if (linear) c.VK_IMAGE_ASPECT_COLOR_BIT else c.VK_IMAGE_ASPECT_MEMORY_PLANE_0_BIT_EXT;
        const sub = c.VkImageSubresource{ .aspectMask = aspect, .mipLevel = 0, .arrayLayer = 0 };
        var layout: c.VkSubresourceLayout = undefined;
        v.dfn.vkGetImageSubresourceLayout.?(v.device, t.image, &sub, &layout);
        t.stride = @intCast(layout.rowPitch);
        t.offset = @intCast(layout.offset);
        t.view = try v.createView(t.image, c.VK_FORMAT_R8G8B8A8_UNORM);
        errdefer v.dfn.vkDestroyImageView.?(v.device, t.view, null);
        var fi = zero(c.VkFramebufferCreateInfo, c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO);
        fi.renderPass = v.render_pass;
        fi.attachmentCount = 1;
        fi.pAttachments = &t.view;
        fi.width = width;
        fi.height = height;
        fi.layers = 1;
        try check(v.dfn.vkCreateFramebuffer.?(v.device, &fi, null, &t.framebuffer));
        return t;
    }

    pub fn destroyTarget(v: *Vulkan, t: *Target) void {
        _ = v.dfn.vkDeviceWaitIdle.?(v.device);
        if (t.fd >= 0) _ = std.os.linux.close(t.fd);
        v.dfn.vkDestroyFramebuffer.?(v.device, t.framebuffer, null);
        v.dfn.vkDestroyImageView.?(v.device, t.view, null);
        v.dfn.vkDestroyImage.?(v.device, t.image, null);
        v.dfn.vkFreeMemory.?(v.device, t.memory, null);
        if (v.target == t) v.target = null;
        v.gpa.destroy(t);
    }

    pub fn setTarget(v: *Vulkan, t: *Target) void {
        v.target = t;
    }

    // ---- Drawing ----

    fn barrier(v: *Vulkan, image: c.VkImage, old: c.VkImageLayout, new: c.VkImageLayout, src_access: c.VkAccessFlags, dst_access: c.VkAccessFlags, src_stage: c.VkPipelineStageFlags, dst_stage: c.VkPipelineStageFlags) void {
        var b = zero(c.VkImageMemoryBarrier, c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER);
        b.srcAccessMask = src_access;
        b.dstAccessMask = dst_access;
        b.oldLayout = old;
        b.newLayout = new;
        b.srcQueueFamilyIndex = std.math.maxInt(u32);
        b.dstQueueFamilyIndex = std.math.maxInt(u32);
        b.image = image;
        b.subresourceRange = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 };
        v.dfn.vkCmdPipelineBarrier.?(v.cmd, src_stage, dst_stage, 0, 0, null, 0, null, 1, &b);
    }

    fn submitAndWait(v: *Vulkan) !void {
        try check(v.dfn.vkEndCommandBuffer.?(v.cmd));
        var si = zero(c.VkSubmitInfo, c.VK_STRUCTURE_TYPE_SUBMIT_INFO);
        si.commandBufferCount = 1;
        si.pCommandBuffers = &v.cmd;
        try check(v.dfn.vkQueueSubmit.?(v.queue, 1, &si, null));
        try check(v.dfn.vkQueueWaitIdle.?(v.queue));
    }

    fn begin(v: *Vulkan) !void {
        try check(v.dfn.vkResetCommandBuffer.?(v.cmd, 0));
        var bi = zero(c.VkCommandBufferBeginInfo, c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO);
        bi.flags = c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        try check(v.dfn.vkBeginCommandBuffer.?(v.cmd, &bi));
    }

    /// Uploads the pages of the atlas when their generation changed since
    /// the last upload: the coverage page and the RGBA image page.
    fn syncAtlas(v: *Vulkan, atlas: *const Atlas) void {
        v.syncPage(v.atlas_image, &v.atlas_staging, &v.atlas_generation, atlas.generation, atlas.page());
        v.syncPage(v.image_image, &v.image_staging, &v.image_generation, atlas.images.generation, atlas.imagePage());
    }

    fn syncPage(v: *Vulkan, image: c.VkImage, staging: *Buffer, seen: *?u32, generation: u32, page: []const u8) void {
        if (seen.*) |g| if (g == generation) return;
        if (page.len == 0) {
            // No page yet: give the image a defined layout so that the shader can read it.
            if (seen.* == null) v.barrier(image, c.VK_IMAGE_LAYOUT_UNDEFINED, c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, 0, c.VK_ACCESS_SHADER_READ_BIT, c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
            seen.* = generation;
            return;
        }
        @memcpy(staging.mapped.?[0..page.len], page);
        const first = seen.* == null;
        v.barrier(image, if (first) c.VK_IMAGE_LAYOUT_UNDEFINED else c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 0, c.VK_ACCESS_TRANSFER_WRITE_BIT, c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT | c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT);
        var region = std.mem.zeroes(c.VkBufferImageCopy);
        region.imageSubresource = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 };
        region.imageExtent = .{ .width = atlas_size, .height = atlas_size, .depth = 1 };
        v.dfn.vkCmdCopyBufferToImage.?(v.cmd, staging.buf, image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);
        v.barrier(image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, c.VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, c.VK_ACCESS_TRANSFER_WRITE_BIT, c.VK_ACCESS_SHADER_READ_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT, c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        seen.* = generation;
    }

    /// Draws a scene to the current target.
    pub fn draw(v: *Vulkan, scene: *const Scene, atlas: *const Atlas) !void {
        const t = v.target orelse return error.NoTarget;
        try v.record(scene, atlas, v.render_pass, t.framebuffer, .{ .width = t.width, .height = t.height }, t.turns, null);
        try v.finishDraw(t);
    }

    /// Draws only the rects of the scene in `rects` (scene pixels) and keeps
    /// the rest of the image of the target: the GPU work grows with the
    /// damage, not with the panel. A target with no whole image yet (or one
    /// that is not external) draws whole.
    pub fn drawDamage(v: *Vulkan, scene: *const Scene, atlas: *const Atlas, rects: []const Rect) !void {
        const t = v.target orelse return error.NoTarget;
        if (!t.drawn or !t.external() or rects.len > max_damage_rects) return v.draw(scene, atlas);
        var turned: [max_damage_rects]c.VkRect2D = undefined;
        var n: usize = 0;
        for (rects) |r| {
            const q = turnRect(r, t.turns, t.width, t.height);
            if (q[2] <= q[0] or q[3] <= q[1]) continue;
            turned[n] = .{ .offset = .{ .x = q[0], .y = q[1] }, .extent = .{ .width = @intCast(q[2] - q[0]), .height = @intCast(q[3] - q[1]) } };
            n += 1;
        }
        if (n == 0) return;
        try v.record(scene, atlas, v.load_pass, t.framebuffer, .{ .width = t.width, .height = t.height }, t.turns, turned[0..n]);
        try v.finishDraw(t);
    }

    pub const max_damage_rects = 8;

    /// A rect of the scene ([x0, y0, x1, y1), scene pixels) in the pixels
    /// of a target that is turned by `quarter_turns` and is `w` x `h`:
    /// the mapping of `Fbdev.place`, clipped to the target.
    pub fn turnRect(r: Rect, quarter_turns: u32, w: u32, h: u32) Rect {
        const W: i32 = @intCast(w);
        const H: i32 = @intCast(h);
        const q: Rect = switch (quarter_turns & 3) {
            0 => r,
            1 => .{ W - r[3], r[0], W - r[1], r[2] },
            2 => .{ W - r[2], H - r[3], W - r[0], H - r[1] },
            else => .{ r[1], H - r[2], r[3], H - r[0] },
        };
        return .{ std.math.clamp(q[0], 0, W), std.math.clamp(q[1], 0, H), std.math.clamp(q[2], 0, W), std.math.clamp(q[3], 0, H) };
    }

    fn finishDraw(v: *Vulkan, t: *Target) !void {
        // An exported or imported image goes to the compositor or the
        // display in the general layout.
        if (t.external()) v.barrier(t.image, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, c.VK_IMAGE_LAYOUT_GENERAL, c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, c.VK_ACCESS_MEMORY_READ_BIT, c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, c.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
        try v.submitAndWait();
        t.drawn = true;
    }

    /// Begins the command buffer and records the draw of a scene into a
    /// framebuffer of `extent` pixels, turned by `rot` quarter turns.
    /// Records the draw of a scene. With `rects` (target pixels) the pass
    /// keeps the image, and only the rects clear and draw.
    fn record(v: *Vulkan, scene: *const Scene, atlas: *const Atlas, pass: c.VkRenderPass, fb: c.VkFramebuffer, extent: c.VkExtent2D, rot: u32, rects: ?[]const c.VkRect2D) !void {
        const n = scene.quads.items.len;
        const need: u64 = @as(u64, n) * @sizeOf(Quad);
        if (need > v.instances.size) {
            var size = v.instances.size;
            while (size < need) size *= 2;
            _ = v.dfn.vkDeviceWaitIdle.?(v.device);
            v.destroyBuffer(&v.instances);
            try v.createBuffer(&v.instances, size, c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        }
        if (n > 0) @memcpy(v.instances.mapped.?[0..need], std.mem.sliceAsBytes(scene.quads.items));
        try v.begin();
        v.syncAtlas(atlas);
        var clear = c.VkClearValue{ .color = .{ .float32 = scene.clear } };
        var rb = zero(c.VkRenderPassBeginInfo, c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO);
        rb.renderPass = pass;
        rb.framebuffer = fb;
        rb.renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = extent };
        rb.clearValueCount = 1;
        rb.pClearValues = &clear;
        v.dfn.vkCmdBeginRenderPass.?(v.cmd, &rb, c.VK_SUBPASS_CONTENTS_INLINE);
        if (rects) |rs| {
            var cr: [max_damage_rects]c.VkClearRect = undefined;
            for (rs, cr[0..rs.len]) |r, *o| o.* = .{ .rect = r, .baseArrayLayer = 0, .layerCount = 1 };
            const ca = c.VkClearAttachment{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .colorAttachment = 0, .clearValue = clear };
            v.dfn.vkCmdClearAttachments.?(v.cmd, 1, &ca, @intCast(rs.len), &cr);
        }
        if (n > 0) {
            v.dfn.vkCmdBindPipeline.?(v.cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, v.pipeline);
            const viewport = c.VkViewport{ .x = 0, .y = 0, .width = @floatFromInt(extent.width), .height = @floatFromInt(extent.height), .minDepth = 0, .maxDepth = 1 };
            v.dfn.vkCmdSetViewport.?(v.cmd, 0, 1, &viewport);
            const sc = c.VkRect2D{ .offset = .{ .x = 0, .y = 0 }, .extent = extent };
            const scissors: []const c.VkRect2D = rects orelse &.{sc};
            v.dfn.vkCmdBindDescriptorSets.?(v.cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, v.pipe_layout, 0, 1, &v.desc_set, 0, null);
            const offset: u64 = 0;
            v.dfn.vkCmdBindVertexBuffers.?(v.cmd, 0, 1, &v.instances.buf, &offset);
            // The size of the scene: the extent with the turn taken back.
            const odd = rot & 1 == 1;
            const push = Push{
                .width = @floatFromInt(if (odd) extent.height else extent.width),
                .height = @floatFromInt(if (odd) extent.width else extent.height),
                .rot = rot,
            };
            v.dfn.vkCmdPushConstants.?(v.cmd, v.pipe_layout, push_stages, 0, @sizeOf(Push), &push);
            for (scissors) |r| {
                v.dfn.vkCmdSetScissor.?(v.cmd, 0, 1, &r);
                v.dfn.vkCmdDraw.?(v.cmd, 4, @intCast(n), 0, 0);
            }
        }
        v.dfn.vkCmdEndRenderPass.?(v.cmd);
    }

    // ---- A swapchain of an Android window ----

    /// Makes the surface of an ANativeWindow. The swapchain comes with the
    /// next `present`. The window must stay alive until `detach`.
    pub fn attachAndroid(v: *Vulkan, window: *anyopaque) !void {
        if (!is_android) return error.NoSwapchain;
        v.detach();
        const create = v.ifn.vkCreateAndroidSurfaceKHR orelse {
            setReason("the loader has no vkCreateAndroidSurfaceKHR", .{});
            return error.NoSwapchain;
        };
        var ci = zero(c.VkAndroidSurfaceCreateInfoKHR, c.VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR);
        ci.window = @ptrCast(window);
        try check(create(v.instance_h, &ci, null, &v.swap.surface));
        errdefer v.detach();
        var ok: c.VkBool32 = 0;
        try check(v.ifn.vkGetPhysicalDeviceSurfaceSupportKHR.?(v.phys, v.queue_family, v.swap.surface, &ok));
        if (ok == 0) {
            setReason("the queue of {s} cannot present to the window", .{v.deviceName()});
            return error.NoSwapchain;
        }
        // The pipeline draws R8G8B8A8_UNORM.
        var n: u32 = 0;
        try check(v.ifn.vkGetPhysicalDeviceSurfaceFormatsKHR.?(v.phys, v.swap.surface, &n, null));
        var formats: [32]c.VkSurfaceFormatKHR = undefined;
        n = @min(n, formats.len);
        const r = v.ifn.vkGetPhysicalDeviceSurfaceFormatsKHR.?(v.phys, v.swap.surface, &n, &formats);
        if (r != c.VK_SUCCESS and r != c.VK_INCOMPLETE) return error.VulkanFailed;
        for (formats[0..n]) |f| {
            if (f.format == c.VK_FORMAT_R8G8B8A8_UNORM) break;
        } else {
            setReason("the window has no R8G8B8A8_UNORM swapchain", .{});
            return error.NoSwapchain;
        }
        var si = zero(c.VkSemaphoreCreateInfo, c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO);
        try check(v.dfn.vkCreateSemaphore.?(v.device, &si, null, &v.swap.acquired));
        v.swap.stale = true;
    }

    // ---- A swapchain of a display plane (VK_KHR_display) ----

    /// The display that `attachDisplay` took, for the log.
    pub const DisplayChoice = struct { name: [64]u8 = @splat(0), name_len: usize = 0, width: u32 = 0, height: u32 = 0, refresh_mhz: u32 = 0, plane: u32 = 0, mailbox: bool = false };

    /// Makes the surface of a display plane: the first display of the device
    /// (`index`), its largest mode with the highest refresh, and the lowest
    /// plane that can show it. The renderer turns the scene by
    /// `quarter_turns`. The swapchain comes with the next `present`. It needs
    /// the instance extensions `VK_KHR_surface` and `VK_KHR_display`, and no
    /// other DRM master on the display (no compositor).
    pub fn attachDisplay(v: *Vulkan, gpa: std.mem.Allocator, index: u32, quarter_turns: u32, out: *DisplayChoice) !void {
        v.detach();
        const get_props = v.ifn.vkGetPhysicalDeviceDisplayPropertiesKHR orelse return error.NoDisplayExtension;
        const get_modes = v.ifn.vkGetDisplayModePropertiesKHR orelse return error.NoDisplayExtension;
        const get_planes = v.ifn.vkGetPhysicalDeviceDisplayPlanePropertiesKHR orelse return error.NoDisplayExtension;
        const plane_displays = v.ifn.vkGetDisplayPlaneSupportedDisplaysKHR orelse return error.NoDisplayExtension;
        const create = v.ifn.vkCreateDisplayPlaneSurfaceKHR orelse return error.NoDisplayExtension;
        var n: u32 = 0;
        try check(get_props(v.phys, &n, null));
        if (index >= n) {
            setReason("{s} has {d} display(s), and no display {d}", .{ v.deviceName(), n, index });
            return error.NoDisplay;
        }
        const props = try gpa.alloc(c.VkDisplayPropertiesKHR, n);
        defer gpa.free(props);
        try check(get_props(v.phys, &n, props.ptr));
        const disp = props[index].display;
        if (props[index].displayName) |nm| {
            const s = std.mem.span(nm);
            out.name_len = @min(s.len, out.name.len);
            @memcpy(out.name[0..out.name_len], s[0..out.name_len]);
        }
        var mn: u32 = 0;
        try check(get_modes(v.phys, disp, &mn, null));
        if (mn == 0) return error.NoDisplay;
        const modes = try gpa.alloc(c.VkDisplayModePropertiesKHR, mn);
        defer gpa.free(modes);
        try check(get_modes(v.phys, disp, &mn, modes.ptr));
        var best = modes[0];
        for (modes[1..mn]) |m| {
            const a = @as(u64, m.parameters.visibleRegion.width) * m.parameters.visibleRegion.height;
            const b = @as(u64, best.parameters.visibleRegion.width) * best.parameters.visibleRegion.height;
            if (a > b or (a == b and m.parameters.refreshRate > best.parameters.refreshRate)) best = m;
        }
        var pn: u32 = 0;
        try check(get_planes(v.phys, &pn, null));
        const planes = try gpa.alloc(c.VkDisplayPlanePropertiesKHR, pn);
        defer gpa.free(planes);
        try check(get_planes(v.phys, &pn, planes.ptr));
        var plane: ?u32 = null;
        var stack: u32 = 0;
        for (planes[0..pn], 0..) |pp, i| {
            if (pp.currentDisplay != null and pp.currentDisplay != disp) continue;
            var dn: u32 = 0;
            if (plane_displays(v.phys, @intCast(i), &dn, null) != c.VK_SUCCESS or dn == 0) continue;
            const ds = try gpa.alloc(c.VkDisplayKHR, dn);
            defer gpa.free(ds);
            if (plane_displays(v.phys, @intCast(i), &dn, ds.ptr) != c.VK_SUCCESS) continue;
            for (ds[0..dn]) |d| if (d == disp) {
                if (plane == null or pp.currentStackIndex < stack) {
                    plane = @intCast(i);
                    stack = pp.currentStackIndex;
                }
            };
        }
        const pi = plane orelse {
            setReason("no plane of {s} shows the display", .{v.deviceName()});
            return error.NoDisplay;
        };
        var ci = zero(c.VkDisplaySurfaceCreateInfoKHR, c.VK_STRUCTURE_TYPE_DISPLAY_SURFACE_CREATE_INFO_KHR);
        ci.displayMode = best.displayMode;
        ci.planeIndex = pi;
        ci.planeStackIndex = stack;
        ci.transform = c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
        ci.globalAlpha = 1;
        ci.alphaMode = c.VK_DISPLAY_PLANE_ALPHA_OPAQUE_BIT_KHR;
        ci.imageExtent = best.parameters.visibleRegion;
        try check(create(v.instance_h, &ci, null, &v.swap.surface));
        errdefer v.detach();
        var ok: c.VkBool32 = 0;
        try check(v.ifn.vkGetPhysicalDeviceSurfaceSupportKHR.?(v.phys, v.queue_family, v.swap.surface, &ok));
        if (ok == 0) {
            setReason("the queue of {s} cannot present to the display", .{v.deviceName()});
            return error.NoSwapchain;
        }
        // MAILBOX shows the newest frame at the blank and does not block the
        // render thread; FIFO is the fallback that each driver has.
        v.swap.mode = c.VK_PRESENT_MODE_FIFO_KHR;
        if (v.ifn.vkGetPhysicalDeviceSurfacePresentModesKHR) |get_pm| {
            var pmn: u32 = 0;
            var pms: [8]c.VkPresentModeKHR = undefined;
            if (get_pm(v.phys, v.swap.surface, &pmn, null) == c.VK_SUCCESS) {
                pmn = @min(pmn, pms.len);
                const r = get_pm(v.phys, v.swap.surface, &pmn, &pms);
                if (r == c.VK_SUCCESS or r == c.VK_INCOMPLETE) for (pms[0..pmn]) |m| {
                    if (m == c.VK_PRESENT_MODE_MAILBOX_KHR) v.swap.mode = m;
                };
            }
        }
        var si = zero(c.VkSemaphoreCreateInfo, c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO);
        try check(v.dfn.vkCreateSemaphore.?(v.device, &si, null, &v.swap.acquired));
        v.swap.forced_rot = quarter_turns & 3;
        v.swap.stale = true;
        out.width = best.parameters.visibleRegion.width;
        out.height = best.parameters.visibleRegion.height;
        out.refresh_mhz = best.parameters.refreshRate;
        out.plane = pi;
        out.mailbox = v.swap.mode == c.VK_PRESENT_MODE_MAILBOX_KHR;
    }

    /// Frees the swapchain and the surface: before the window goes away.
    pub fn detach(v: *Vulkan) void {
        if (v.device == null) return;
        if (v.swap.surface == null and v.swap.chain == null) return;
        _ = v.dfn.vkDeviceWaitIdle.?(v.device);
        v.freeImages();
        if (v.swap.chain != null) v.dfn.vkDestroySwapchainKHR.?(v.device, v.swap.chain, null);
        if (v.swap.acquired != null) v.dfn.vkDestroySemaphore.?(v.device, v.swap.acquired, null);
        if (v.swap.surface != null) v.ifn.vkDestroySurfaceKHR.?(v.instance_h, v.swap.surface, null);
        v.swap = .{};
    }

    /// The surface of a window is there (`attachAndroid`).
    pub fn attached(v: *const Vulkan) bool {
        return v.swap.surface != null;
    }

    /// The quarter turns of the swapchain: 0 for none.
    pub fn turns(v: *const Vulkan) u32 {
        return v.swap.rot;
    }

    fn freeImages(v: *Vulkan) void {
        for (0..v.swap.count) |i| {
            if (v.swap.fbs[i] != null) v.dfn.vkDestroyFramebuffer.?(v.device, v.swap.fbs[i], null);
            if (v.swap.views[i] != null) v.dfn.vkDestroyImageView.?(v.device, v.swap.views[i], null);
            if (v.swap.done[i] != null) v.dfn.vkDestroySemaphore.?(v.device, v.swap.done[i], null);
            v.swap.fbs[i] = null;
            v.swap.views[i] = null;
            v.swap.done[i] = null;
        }
        v.swap.count = 0;
    }

    fn turnsOf(t: c.VkSurfaceTransformFlagBitsKHR) ?u32 {
        return switch (t) {
            c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR => 0,
            c.VK_SURFACE_TRANSFORM_ROTATE_90_BIT_KHR => 1,
            c.VK_SURFACE_TRANSFORM_ROTATE_180_BIT_KHR => 2,
            c.VK_SURFACE_TRANSFORM_ROTATE_270_BIT_KHR => 3,
            else => null,
        };
    }

    /// Makes the swapchain for a scene of `w` x `h` pixels, in place of the old one.
    fn build(v: *Vulkan, w: u32, h: u32) !void {
        _ = v.dfn.vkDeviceWaitIdle.?(v.device);
        var caps: c.VkSurfaceCapabilitiesKHR = undefined;
        try check(v.ifn.vkGetPhysicalDeviceSurfaceCapabilitiesKHR.?(v.phys, v.swap.surface, &caps));
        // The transform of the display, or none when it mirrors.
        var transform: c.VkSurfaceTransformFlagBitsKHR = caps.currentTransform;
        var rot = turnsOf(transform) orelse 0;
        if (turnsOf(transform) == null or caps.supportedTransforms & transform == 0) {
            transform = c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
            rot = 0;
        }
        if (v.swap.forced_rot) |fr| {
            // A display plane shows the image as it is: the renderer turns the scene.
            transform = c.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR;
            rot = fr;
        }
        const odd = rot & 1 == 1;
        var extent = c.VkExtent2D{ .width = if (odd) h else w, .height = if (odd) w else h };
        extent.width = std.math.clamp(extent.width, caps.minImageExtent.width, @max(caps.minImageExtent.width, caps.maxImageExtent.width));
        extent.height = std.math.clamp(extent.height, caps.minImageExtent.height, @max(caps.minImageExtent.height, caps.maxImageExtent.height));
        // FIFO waits for the blank, so one image more than the least adds a
        // frame of latency on a display plane; MAILBOX needs it.
        var count = if (v.swap.forced_rot != null and v.swap.mode == c.VK_PRESENT_MODE_FIFO_KHR) @max(caps.minImageCount, 2) else caps.minImageCount + 1;
        if (caps.maxImageCount > 0) count = @min(count, caps.maxImageCount);
        count = @min(count, max_swap_images);
        // Android often has only INHERIT.
        var alpha: c.VkCompositeAlphaFlagBitsKHR = c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
        for ([_]c.VkCompositeAlphaFlagBitsKHR{ c.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR, c.VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR, c.VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR, c.VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR }) |a| {
            if (caps.supportedCompositeAlpha & a != 0) {
                alpha = a;
                break;
            }
        }
        var ci = zero(c.VkSwapchainCreateInfoKHR, c.VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR);
        ci.surface = v.swap.surface;
        ci.minImageCount = count;
        ci.imageFormat = c.VK_FORMAT_R8G8B8A8_UNORM;
        ci.imageColorSpace = c.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR;
        ci.imageExtent = extent;
        ci.imageArrayLayers = 1;
        ci.imageUsage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        ci.imageSharingMode = c.VK_SHARING_MODE_EXCLUSIVE;
        ci.preTransform = transform;
        ci.compositeAlpha = alpha;
        ci.presentMode = v.swap.mode;
        ci.clipped = 1;
        ci.oldSwapchain = v.swap.chain;
        var chain: c.VkSwapchainKHR = null;
        try check(v.dfn.vkCreateSwapchainKHR.?(v.device, &ci, null, &chain));
        v.freeImages();
        if (v.swap.chain != null) v.dfn.vkDestroySwapchainKHR.?(v.device, v.swap.chain, null);
        v.swap.chain = chain;
        var n: u32 = 0;
        try check(v.dfn.vkGetSwapchainImagesKHR.?(v.device, chain, &n, null));
        n = @min(n, max_swap_images);
        const r = v.dfn.vkGetSwapchainImagesKHR.?(v.device, chain, &n, &v.swap.images);
        if (r != c.VK_SUCCESS and r != c.VK_INCOMPLETE) return error.VulkanFailed;
        v.swap.count = n;
        for (0..n) |i| {
            v.swap.views[i] = try v.createView(v.swap.images[i], c.VK_FORMAT_R8G8B8A8_UNORM);
            var fi = zero(c.VkFramebufferCreateInfo, c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO);
            fi.renderPass = v.present_pass;
            fi.attachmentCount = 1;
            fi.pAttachments = &v.swap.views[i];
            fi.width = extent.width;
            fi.height = extent.height;
            fi.layers = 1;
            try check(v.dfn.vkCreateFramebuffer.?(v.device, &fi, null, &v.swap.fbs[i]));
            var si = zero(c.VkSemaphoreCreateInfo, c.VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO);
            try check(v.dfn.vkCreateSemaphore.?(v.device, &si, null, &v.swap.done[i]));
        }
        v.swap.extent = extent;
        v.swap.transform = transform;
        v.swap.rot = rot;
        v.swap.scene_w = w;
        v.swap.scene_h = h;
        v.swap.stale = false;
    }

    /// Draws a scene into the next image of the swapchain and presents it.
    /// It makes the swapchain first when it is stale or the scene has a new
    /// size. It waits for the queue, as `draw` does.
    pub fn present(v: *Vulkan, scene: *const Scene, atlas: *const Atlas) !void {
        if (v.swap.surface == null) return error.NoSwapchain;
        var tries: u32 = 0;
        while (true) : (tries += 1) {
            if (v.swap.stale or v.swap.scene_w != scene.width or v.swap.scene_h != scene.height) try v.build(scene.width, scene.height);
            var index: u32 = 0;
            const ar = v.dfn.vkAcquireNextImageKHR.?(v.device, v.swap.chain, std.math.maxInt(u64), v.swap.acquired, null, &index);
            if (ar == c.VK_ERROR_OUT_OF_DATE_KHR and tries < 2) {
                v.swap.stale = true;
                continue;
            }
            if (ar != c.VK_SUCCESS and ar != c.VK_SUBOPTIMAL_KHR) return error.VulkanFailed;
            try v.record(scene, atlas, v.present_pass, v.swap.fbs[index], v.swap.extent, v.swap.rot, null);
            try check(v.dfn.vkEndCommandBuffer.?(v.cmd));
            const wait_stage: c.VkPipelineStageFlags = c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
            var si = zero(c.VkSubmitInfo, c.VK_STRUCTURE_TYPE_SUBMIT_INFO);
            si.waitSemaphoreCount = 1;
            si.pWaitSemaphores = &v.swap.acquired;
            si.pWaitDstStageMask = &wait_stage;
            si.commandBufferCount = 1;
            si.pCommandBuffers = &v.cmd;
            si.signalSemaphoreCount = 1;
            si.pSignalSemaphores = &v.swap.done[index];
            try check(v.dfn.vkQueueSubmit.?(v.queue, 1, &si, null));
            var pi = zero(c.VkPresentInfoKHR, c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR);
            pi.waitSemaphoreCount = 1;
            pi.pWaitSemaphores = &v.swap.done[index];
            pi.swapchainCount = 1;
            pi.pSwapchains = &v.swap.chain;
            pi.pImageIndices = &index;
            const pr = v.dfn.vkQueuePresentKHR.?(v.queue, &pi);
            try check(v.dfn.vkQueueWaitIdle.?(v.queue));
            if (pr == c.VK_ERROR_OUT_OF_DATE_KHR) {
                v.swap.stale = true;
            } else if (pr == c.VK_SUBOPTIMAL_KHR or ar == c.VK_SUBOPTIMAL_KHR) {
                // A turn of the display by 180 degrees keeps the size: a
                // new transform needs a new swapchain.
                var caps: c.VkSurfaceCapabilitiesKHR = undefined;
                if (v.ifn.vkGetPhysicalDeviceSurfaceCapabilitiesKHR.?(v.phys, v.swap.surface, &caps) == c.VK_SUCCESS and caps.currentTransform != v.swap.transform) v.swap.stale = true;
            } else if (pr != c.VK_SUCCESS) return error.VulkanFailed;
            return;
        }
    }

    /// Copies the pixels of an offscreen target to an image of the same size.
    pub fn readPixels(v: *Vulkan, t: *Target, out: *Image) !void {
        const bytes: u64 = @as(u64, t.width) * t.height * 4;
        if (v.readback.size < bytes) {
            v.destroyBuffer(&v.readback);
            try v.createBuffer(&v.readback, bytes, c.VK_BUFFER_USAGE_TRANSFER_DST_BIT);
        }
        try v.begin();
        var region = std.mem.zeroes(c.VkBufferImageCopy);
        region.imageSubresource = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 };
        region.imageExtent = .{ .width = t.width, .height = t.height, .depth = 1 };
        const layout: c.VkImageLayout = if (t.external()) c.VK_IMAGE_LAYOUT_GENERAL else c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        v.dfn.vkCmdCopyImageToBuffer.?(v.cmd, t.image, layout, v.readback.buf, 1, &region);
        try v.submitAndWait();
        @memcpy(out.pixels[0..bytes], v.readback.mapped.?[0..bytes]);
        out.width = t.width;
        out.height = t.height;
    }

    // ---- The Renderer interface ----

    fn rDeinit(ptr: *anyopaque) void {
        const v: *Vulkan = @ptrCast(@alignCast(ptr));
        v.deinit();
    }

    fn rDraw(ptr: *anyopaque, scene: *const Scene, atlas: *const Atlas) anyerror!void {
        const v: *Vulkan = @ptrCast(@alignCast(ptr));
        return v.draw(scene, atlas);
    }

    const vtable: renderer_mod.Renderer.VTable = .{ .deinit = rDeinit, .draw = rDraw };

    pub fn renderer(v: *Vulkan) renderer_mod.Renderer {
        return .{ .ptr = v, .vtable = &vtable };
    }
};
