//! The Vulkan renderer. It draws a scene with one instanced draw call:
//! each `Quad` is one instance, and the vertex shader makes the four
//! corners of a triangle strip. The program does not link the Vulkan
//! loader. `init` opens `libvulkan.so.1` with `DynLib`, or in a static
//! program with the ELF loader of `src/sys/elf/loader.zig`, reads
//! `vkGetInstanceProcAddr`, and reads each other function from it and
//! from `vkGetDeviceProcAddr` into two tables. Without the loader, `init`
//! gives `error.NoVulkan`, and `reason` gives the cause. The code uses Vulkan 1.0 core only. A draw
//! submits one command buffer and waits for its fence, so the CPU and the
//! GPU never share a buffer. An offscreen target is an image with optimal
//! tiling in device-local memory, which the GPU stores tile by tile. The instance buffer grows by a factor of two.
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
const Node = scene_mod.Node;
const Image = renderer_mod.Image;

pub const c = @import("vulkan_c");

pub const available = true;

const host = @import("../sys/host.zig");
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
const mesh_vert_spv = @embedFile("mesh_vert_spv");
const mesh_frag_spv = @embedFile("mesh_frag_spv");
const meshgpu = @import("meshgpu.zig");
const solid_vert_spv = @embedFile("solid_vert_spv");
const solid_frag_spv = @embedFile("solid_frag_spv");
const grad_vert_spv = @embedFile("grad_vert_spv");
const grad_frag_spv = @embedFile("grad_frag_spv");
const ramp_vert_spv = @embedFile("ramp_vert_spv");
const ramp_frag_spv = @embedFile("ramp_frag_spv");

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
    vkCreateFence: c.PFN_vkCreateFence = null,
    vkDestroyFence: c.PFN_vkDestroyFence = null,
    vkWaitForFences: c.PFN_vkWaitForFences = null,
    vkResetFences: c.PFN_vkResetFences = null,
    vkDeviceWaitIdle: c.PFN_vkDeviceWaitIdle = null,
    vkCreateQueryPool: c.PFN_vkCreateQueryPool = null,
    vkDestroyQueryPool: c.PFN_vkDestroyQueryPool = null,
    vkCmdResetQueryPool: c.PFN_vkCmdResetQueryPool = null,
    vkCmdWriteTimestamp: c.PFN_vkCmdWriteTimestamp = null,
    vkGetQueryPoolResults: c.PFN_vkGetQueryPoolResults = null,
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
    vkCmdClearAttachments: c.PFN_vkCmdClearAttachments = null,
    vkCmdCopyImage: c.PFN_vkCmdCopyImage = null,
    vkCmdDraw: c.PFN_vkCmdDraw = null,
    vkCmdCopyImageToBuffer: c.PFN_vkCmdCopyImageToBuffer = null,
    vkCmdCopyBufferToImage: c.PFN_vkCmdCopyBufferToImage = null,
    vkCmdPipelineBarrier: c.PFN_vkCmdPipelineBarrier = null,
    vkGetImageSubresourceLayout: c.PFN_vkGetImageSubresourceLayout = null,
    vkGetMemoryFdKHR: c.PFN_vkGetMemoryFdKHR = null,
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
    /// What the image holds, for the damage of the next draw.
    history: renderer_mod.History = .{},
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

/// The times of the last frame in microseconds. `gpu_us` is from the
/// timestamps of the queue and is 0 when the device has none.
pub const Stats = struct {
    /// The copy of the quads and the nodes to the mapped buffers.
    upload_us: i64 = 0,
    /// The commands, with the upload of the atlas.
    record_us: i64 = 0,
    submit_us: i64 = 0,
    wait_us: i64 = 0,
    gpu_us: i64 = 0,
    /// The bytes of quads that the last frame copied.
    quad_bytes: u64 = 0,
    /// The quads that `cull` left out of the last frame.
    culled: usize = 0,
    /// The quads of the last frame that each pipeline drew: main, solid, gradient.
    drawn: [4]usize = .{ 0, 0, 0, 0 },
    /// The boxes of the last frame that `slice` cut into nine pieces.
    sliced: usize = 0,
    /// The last draw moved the pixels of a node (`History.scrollOf`).
    moved: bool = false,
};

/// The push constants of both shaders: the size of the scene, and the
/// quarter turns of the framebuffer (`quad.vert`, `quad.frag`).
/// A mesh quad of a scene and its vertices in `mesh_buf`.
const MeshRun = struct { quad: u32, first: u32, count: u32 };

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
    /// Signals the end of the command buffer of a frame. The CPU waits for it, not for the whole queue.
    fence: c.VkFence = null,
    render_pass: c.VkRenderPass = null,
    /// The render pass that keeps the image and draws the damage (`draw`).
    load_pass: c.VkRenderPass = null,
    /// The flat quads of the last draw, for the damage.
    flat: Scene.Flat = .{},
    /// The damage of the last draw to a target: null when it drew all.
    damage: ?renderer_mod.Damage = null,
    /// The image and the damage of the draw being recorded with `load_pass`.
    load: ?Load = null,
    /// The image that a move of the pixels of a target goes through
    /// (`History.scrollOf`), as large as the largest target so far.
    scratch: c.VkImage = null,
    scratch_memory: c.VkDeviceMemory = null,
    scratch_size: [2]u32 = .{ 0, 0 },
    set_layout: c.VkDescriptorSetLayout = null,
    desc_pool: c.VkDescriptorPool = null,
    desc_set: c.VkDescriptorSet = null,
    pipe_layout: c.VkPipelineLayout = null,
    pipeline: c.VkPipeline = null,
    /// The pipeline of the solid boxes (`isSolid`): one color is its only varying.
    solid_pipeline: c.VkPipeline = null,
    solid_vert_module: c.VkShaderModule = null,
    solid_frag_module: c.VkShaderModule = null,
    /// The pipeline of the gradient boxes (`isGradient`): no coverage, no border, the gradient math only.
    grad_pipeline: c.VkPipeline = null,
    grad_vert_module: c.VkShaderModule = null,
    grad_frag_module: c.VkShaderModule = null,
    ramp_pipeline: c.VkPipeline = null,
    ramp_vert_module: c.VkShaderModule = null,
    ramp_frag_module: c.VkShaderModule = null,
    vert_module: c.VkShaderModule = null,
    frag_module: c.VkShaderModule = null,
    /// The pipeline of the meshes of the drawing API: triangles of
    /// `meshgpu.Vert`, with the layout of the quad pipeline.
    mesh_pipeline: c.VkPipeline = null,
    mesh_vert_module: c.VkShaderModule = null,
    mesh_frag_module: c.VkShaderModule = null,
    mesh_buf: Buffer = .{},
    mesh_verts: std.ArrayList(meshgpu.Vert) = .empty,
    mesh_runs: std.ArrayList(MeshRun) = .empty,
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
    /// The quads of the last frame that `cull` kept, in paint order.
    kept: std.ArrayListUnmanaged(Quad) = .empty,
    /// Whether a frame takes the shortcuts: `cull` leaves out hidden quads
    /// and splits opaque boxes, and the solid and gradient pipelines draw
    /// the quads they can. Off, every quad of the scene goes to the main
    /// pipeline. The tests draw both ways and compare the bytes.
    shortcuts: bool = true,
    /// The large opaque boxes of the last frame, for `cull`.
    occluders: std.ArrayListUnmanaged(Occluder) = .empty,
    /// The node table of the scene (`Scene.nodes`), a storage buffer at binding 2.
    nodes: Buffer = .{},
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
    swap: Swap = .{},
    /// The times of the last `draw`.
    stats: Stats = .{},
    /// Two timestamp queries: the start and the end of a frame.
    query_pool: c.VkQueryPool = null,
    /// The nanoseconds of one tick of a timestamp.
    timestamp_period: f32 = 0,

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
        v.createQueries();
        return v;
    }

    /// Makes the timestamp queries when the queue has them. A frame times itself without them.
    fn createQueries(v: *Vulkan) void {
        if (v.dfn.vkCreateQueryPool == null or v.dfn.vkCmdWriteTimestamp == null) return;
        var props: c.VkPhysicalDeviceProperties = undefined;
        v.ifn.vkGetPhysicalDeviceProperties.?(v.phys, &props);
        var qf: [16]c.VkQueueFamilyProperties = undefined;
        var n: u32 = qf.len;
        v.ifn.vkGetPhysicalDeviceQueueFamilyProperties.?(v.phys, &n, &qf);
        if (v.queue_family >= n or qf[v.queue_family].timestampValidBits == 0) return;
        var qi = zero(c.VkQueryPoolCreateInfo, c.VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO);
        qi.queryType = c.VK_QUERY_TYPE_TIMESTAMP;
        qi.queryCount = 2;
        if (v.dfn.vkCreateQueryPool.?(v.device, &qi, null, &v.query_pool) != c.VK_SUCCESS) return;
        v.timestamp_period = props.limits.timestampPeriod;
    }

    pub fn deinit(v: *Vulkan) void {
        const gpa = v.gpa;
        v.mesh_verts.deinit(gpa);
        v.mesh_runs.deinit(gpa);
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
            if (v.query_pool != null) v.dfn.vkDestroyQueryPool.?(v.device, v.query_pool, null);
            v.destroyBuffer(&v.instances);
            v.destroyBuffer(&v.mesh_buf);
            if (v.mesh_pipeline != null) v.dfn.vkDestroyPipeline.?(v.device, v.mesh_pipeline, null);
            if (v.mesh_vert_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.mesh_vert_module, null);
            if (v.mesh_frag_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.mesh_frag_module, null);
            v.kept.deinit(v.gpa);
            v.occluders.deinit(v.gpa);
            v.destroyBuffer(&v.nodes);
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
            if (v.solid_pipeline != null) v.dfn.vkDestroyPipeline.?(v.device, v.solid_pipeline, null);
            if (v.solid_vert_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.solid_vert_module, null);
            if (v.solid_frag_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.solid_frag_module, null);
            if (v.grad_pipeline != null) v.dfn.vkDestroyPipeline.?(v.device, v.grad_pipeline, null);
            if (v.grad_vert_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.grad_vert_module, null);
            if (v.grad_frag_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.grad_frag_module, null);
            if (v.ramp_pipeline != null) v.dfn.vkDestroyPipeline.?(v.device, v.ramp_pipeline, null);
            if (v.ramp_vert_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.ramp_vert_module, null);
            if (v.ramp_frag_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.ramp_frag_module, null);
            if (v.pipe_layout != null) v.dfn.vkDestroyPipelineLayout.?(v.device, v.pipe_layout, null);
            if (v.vert_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.vert_module, null);
            if (v.frag_module != null) v.dfn.vkDestroyShaderModule.?(v.device, v.frag_module, null);
            if (v.desc_pool != null) v.dfn.vkDestroyDescriptorPool.?(v.device, v.desc_pool, null);
            if (v.set_layout != null) v.dfn.vkDestroyDescriptorSetLayout.?(v.device, v.set_layout, null);
            if (v.render_pass != null) v.dfn.vkDestroyRenderPass.?(v.device, v.render_pass, null);
            if (v.load_pass != null) v.dfn.vkDestroyRenderPass.?(v.device, v.load_pass, null);
            if (v.scratch != null) v.dfn.vkDestroyImage.?(v.device, v.scratch, null);
            if (v.scratch_memory != null) v.dfn.vkFreeMemory.?(v.device, v.scratch_memory, null);
            v.flat.deinit(v.gpa);
            if (v.fence != null) v.dfn.vkDestroyFence.?(v.device, v.fence, null);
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
        const fi = zero(c.VkFenceCreateInfo, c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO);
        try check(v.dfn.vkCreateFence.?(v.device, &fi, null, &v.fence));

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
        // The same pass with the image kept: a draw of the damage alone. The
        // image comes in the attachment layout, after a barrier.
        att.loadOp = c.VK_ATTACHMENT_LOAD_OP_LOAD;
        att.initialLayout = c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        try check(v.dfn.vkCreateRenderPass.?(v.device, &rp, null, &v.load_pass));
        att.loadOp = c.VK_ATTACHMENT_LOAD_OP_CLEAR;
        att.initialLayout = c.VK_IMAGE_LAYOUT_UNDEFINED;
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
        // The node table is binding 2, read by the vertex shader.
        var bindings: [3]c.VkDescriptorSetLayoutBinding = @splat(std.mem.zeroes(c.VkDescriptorSetLayoutBinding));
        for (&bindings, 0..) |*binding, k| {
            binding.binding = @intCast(k);
            binding.descriptorType = if (k < 2) c.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE else c.VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
            binding.descriptorCount = 1;
            binding.stageFlags = if (k < 2) c.VK_SHADER_STAGE_FRAGMENT_BIT else c.VK_SHADER_STAGE_VERTEX_BIT;
        }
        var li = zero(c.VkDescriptorSetLayoutCreateInfo, c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO);
        li.bindingCount = 3;
        li.pBindings = &bindings;
        try check(v.dfn.vkCreateDescriptorSetLayout.?(v.device, &li, null, &v.set_layout));
        const psizes = [2]c.VkDescriptorPoolSize{
            .{ .type = c.VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, .descriptorCount = 2 },
            .{ .type = c.VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, .descriptorCount = 1 },
        };
        var dpi = zero(c.VkDescriptorPoolCreateInfo, c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO);
        dpi.maxSets = 1;
        dpi.poolSizeCount = 2;
        dpi.pPoolSizes = &psizes;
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
        var attrs: [11]c.VkVertexInputAttributeDescription = undefined;
        inline for (0..9) |i| attrs[i] = .{ .location = i, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = i * 16 };
        attrs[9] = .{ .location = 9, .binding = 0, .format = c.VK_FORMAT_R32_UINT, .offset = @offsetOf(Quad, "kind") };
        attrs[10] = .{ .location = 10, .binding = 0, .format = c.VK_FORMAT_R32_UINT, .offset = @offsetOf(Quad, "shape") };
        var vi = zero(c.VkPipelineVertexInputStateCreateInfo, c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO);
        vi.vertexBindingDescriptionCount = 1;
        vi.pVertexBindingDescriptions = &vb;
        vi.vertexAttributeDescriptionCount = 11;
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
        // The solid pipeline reads the rectangle, the clip, the fill, the opacity, and the node.
        v.solid_vert_module = try v.shaderModule(solid_vert_spv);
        v.solid_frag_module = try v.shaderModule(solid_frag_spv);
        stages[0].module = v.solid_vert_module;
        stages[1].module = v.solid_frag_module;
        const sattrs = [5]c.VkVertexInputAttributeDescription{
            .{ .location = 0, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "rect") },
            .{ .location = 1, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "clip") },
            .{ .location = 2, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "fill") },
            .{ .location = 3, .binding = 0, .format = c.VK_FORMAT_R32_SFLOAT, .offset = @offsetOf(Quad, "params") + 12 },
            .{ .location = 4, .binding = 0, .format = c.VK_FORMAT_R32_UINT, .offset = @offsetOf(Quad, "node") },
        };
        vi.vertexAttributeDescriptionCount = 5;
        vi.pVertexAttributeDescriptions = &sattrs;
        try check(v.dfn.vkCreateGraphicsPipelines.?(v.device, null, 1, &gp, null, &v.solid_pipeline));
        // The gradient pipeline reads what the gradient math needs: no radii, border, or kind.
        v.grad_vert_module = try v.shaderModule(grad_vert_spv);
        v.grad_frag_module = try v.shaderModule(grad_frag_spv);
        stages[0].module = v.grad_vert_module;
        stages[1].module = v.grad_frag_module;
        const gattrs = [7]c.VkVertexInputAttributeDescription{
            .{ .location = 0, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "rect") },
            .{ .location = 1, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "clip") },
            .{ .location = 2, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "fill") },
            .{ .location = 3, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "fill2") },
            .{ .location = 4, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "uv") },
            .{ .location = 5, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "params") },
            .{ .location = 6, .binding = 0, .format = c.VK_FORMAT_R32_UINT, .offset = @offsetOf(Quad, "node") },
        };
        vi.vertexAttributeDescriptionCount = 7;
        vi.pVertexAttributeDescriptions = &gattrs;
        try check(v.dfn.vkCreateGraphicsPipelines.?(v.device, null, 1, &gp, null, &v.grad_pipeline));
        // The ramp pipeline reads the matrix, the geometry, and the row of a ramp.
        v.ramp_vert_module = try v.shaderModule(ramp_vert_spv);
        v.ramp_frag_module = try v.shaderModule(ramp_frag_spv);
        stages[0].module = v.ramp_vert_module;
        stages[1].module = v.ramp_frag_module;
        const rattrs = [8]c.VkVertexInputAttributeDescription{
            .{ .location = 0, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "rect") },
            .{ .location = 1, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "clip") },
            .{ .location = 2, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "fill") },
            .{ .location = 3, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "fill2") },
            .{ .location = 4, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "border_color") },
            .{ .location = 5, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "uv") },
            .{ .location = 6, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(Quad, "params") },
            .{ .location = 7, .binding = 0, .format = c.VK_FORMAT_R32_UINT, .offset = @offsetOf(Quad, "node") },
        };
        vi.vertexAttributeDescriptionCount = 8;
        vi.pVertexAttributeDescriptions = &rattrs;
        try check(v.dfn.vkCreateGraphicsPipelines.?(v.device, null, 1, &gp, null, &v.ramp_pipeline));
        // The instance buffer starts with room for 1024 quads.
        try v.createBuffer(&v.instances, 1024 * @sizeOf(Quad), c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);

        // The mesh pipeline: the same states, with a list of triangles of
        // one vertex each.
        v.mesh_vert_module = try v.shaderModule(mesh_vert_spv);
        v.mesh_frag_module = try v.shaderModule(mesh_frag_spv);
        stages[0].module = v.mesh_vert_module;
        stages[1].module = v.mesh_frag_module;
        const mvb = c.VkVertexInputBindingDescription{ .binding = 0, .stride = @sizeOf(meshgpu.Vert), .inputRate = c.VK_VERTEX_INPUT_RATE_VERTEX };
        const V = meshgpu.Vert;
        const mattrs = [7]c.VkVertexInputAttributeDescription{
            .{ .location = 0, .binding = 0, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(V, "pos") },
            .{ .location = 1, .binding = 0, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(V, "off") },
            .{ .location = 2, .binding = 0, .format = c.VK_FORMAT_R32_SFLOAT, .offset = @offsetOf(V, "hw") },
            .{ .location = 3, .binding = 0, .format = c.VK_FORMAT_R32_SFLOAT, .offset = @offsetOf(V, "cov") },
            .{ .location = 4, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(V, "color") },
            .{ .location = 5, .binding = 0, .format = c.VK_FORMAT_R32G32B32A32_SFLOAT, .offset = @offsetOf(V, "clip") },
            .{ .location = 6, .binding = 0, .format = c.VK_FORMAT_R32G32_SFLOAT, .offset = @offsetOf(V, "ext") },
        };
        vi.pVertexBindingDescriptions = &mvb;
        vi.vertexAttributeDescriptionCount = mattrs.len;
        vi.pVertexAttributeDescriptions = &mattrs;
        ia.topology = c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        try check(v.dfn.vkCreateGraphicsPipelines.?(v.device, null, 1, &gp, null, &v.mesh_pipeline));
        try v.createBuffer(&v.mesh_buf, 4096 * @sizeOf(meshgpu.Vert), c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        try v.createNodes(64 * @sizeOf(Node));
    }

    /// Makes the node table buffer with room for SIZE bytes and points
    /// binding 2 at it. The caller waits for the device when a draw can use the old buffer.
    fn createNodes(v: *Vulkan, size: u64) !void {
        v.destroyBuffer(&v.nodes);
        try v.createBuffer(&v.nodes, size, c.VK_BUFFER_USAGE_STORAGE_BUFFER_BIT);
        const info = c.VkDescriptorBufferInfo{ .buffer = v.nodes.buf, .offset = 0, .range = size };
        var wr = zero(c.VkWriteDescriptorSet, c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET);
        wr.dstSet = v.desc_set;
        wr.dstBinding = 2;
        wr.descriptorCount = 1;
        wr.descriptorType = c.VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
        wr.pBufferInfo = &info;
        v.dfn.vkUpdateDescriptorSets.?(v.device, 1, &wr, 0, null);
    }

    // ---- Targets ----

    /// An offscreen target of a size. The format is RGBA 8-bit UNORM.
    pub fn createOffscreen(v: *Vulkan, width: u32, height: u32) !*Target {
        const t = try v.gpa.create(Target);
        errdefer v.gpa.destroy(t);
        t.* = .{ .width = width, .height = height };
        try v.createImage(width, height, c.VK_FORMAT_R8G8B8A8_UNORM, c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT | c.VK_IMAGE_USAGE_TRANSFER_DST_BIT, &t.image, &t.memory);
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
    /// through `zwp_linux_dmabuf_v1`. A draw waits for its fence, so the
    /// image is complete when `draw` returns.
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
        ii.usage = c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT | c.VK_IMAGE_USAGE_TRANSFER_DST_BIT;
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
        t.history.deinit(v.gpa);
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
        const t0 = host.nowUs();
        try check(v.dfn.vkQueueSubmit.?(v.queue, 1, &si, v.fence));
        const t1 = host.nowUs();
        try v.waitFence();
        v.stats.submit_us = t1 - t0;
        v.stats.wait_us = host.nowUs() - t1;
        v.stats.gpu_us = 0;
        if (v.query_pool != null) {
            var ts: [2]u64 = undefined;
            if (v.dfn.vkGetQueryPoolResults.?(v.device, v.query_pool, 0, 2, @sizeOf(@TypeOf(ts)), &ts, 8, c.VK_QUERY_RESULT_64_BIT) == c.VK_SUCCESS) {
                v.stats.gpu_us = @intFromFloat(@as(f64, @floatFromInt(ts[1] -% ts[0])) * v.timestamp_period / 1000.0);
            }
        }
    }

    /// Waits for the fence of the last submit and resets it.
    fn waitFence(v: *Vulkan) !void {
        try check(v.dfn.vkWaitForFences.?(v.device, 1, &v.fence, c.VK_TRUE, std.math.maxInt(u64)));
        try check(v.dfn.vkResetFences.?(v.device, 1, &v.fence));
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

    /// Draws a scene to the current target. The target remembers what it
    /// holds (`Target.history`), so a draw of a scene that differs from it in
    /// a few places keeps the image and draws only the damage: the render
    /// area, the clear, and the scissor are the damaged boxes, and `cull`
    /// keeps only the quads that reach them. Each pixel of a box gets the
    /// clear color and then every quad over it in paint order, so it has the
    /// bytes of a full draw. A scene with no change submits nothing.
    /// `damage` has the boxes of the last draw, or null when it drew all.
    pub fn draw(v: *Vulkan, scene: *const Scene, atlas: *const Atlas) !void {
        const t = v.target orelse return error.NoTarget;
        const flat = try scene.flattened(v.gpa, &v.flat);
        const key = renderer_mod.History.atlasKey(atlas.epoch(), atlas.images.generation);
        var dmg: renderer_mod.Damage = .{};
        // A scroll of one node moves the pixels of its clip and draws the
        // part that comes into view.
        var move: ?renderer_mod.History.Scroll = null;
        if (v.shortcuts) if (t.history.scrollOf(scene, key)) |sc| {
            if (!renderer_mod.History.mostly(&sc.damage, t.width, t.height)) move = sc;
        };
        // A damage of half the target or more draws in full: a draw of
        // each box redraws the quads that cross several boxes.
        const whole = if (move) |sc| blk: {
            dmg = sc.damage;
            break :blk false;
        } else !v.shortcuts or t.history.damage(&flat, key, &dmg) or
            renderer_mod.History.mostly(&dmg, t.width, t.height);
        t.history.forget();
        if (move != null) try v.ensureScratch(t.width, t.height);
        v.stats.moved = false;
        const extent: c.VkExtent2D = .{ .width = t.width, .height = t.height };
        const held: c.VkImageLayout = if (t.fd >= 0) c.VK_IMAGE_LAYOUT_GENERAL else c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        if (whole) {
            v.damage = null;
            try v.record(scene, atlas, v.render_pass, t.framebuffer, extent, 0);
        } else {
            // A reader of the pixels reads the moved area too.
            v.damage = dmg;
            if (move) |sc| v.damage.?.add(sc.area);
            if (dmg.n == 0 and move == null) {
                v.stats = .{};
                try v.keep(t, scene, &flat, key);
                return;
            }
            v.load = .{ .image = t.image, .layout = held, .damage = dmg, .move = move };
            v.stats.moved = move != null;
            defer v.load = null;
            try v.record(scene, atlas, v.load_pass, t.framebuffer, extent, 0);
        }
        // An exported image goes to the compositor in the general layout.
        if (t.fd >= 0) v.barrier(t.image, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, c.VK_IMAGE_LAYOUT_GENERAL, c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, c.VK_ACCESS_MEMORY_READ_BIT, c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, c.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
        try v.submitAndWait();
        try v.keep(t, scene, &flat, key);
    }

    /// Records that T holds FLAT. A list that `flattened` made moves to the
    /// history with no copy; the quads of a scene with no nodes are copied.
    fn keep(v: *Vulkan, t: *Target, scene: *const Scene, flat: *const Scene, key: u64) !void {
        try t.history.keepRaw(v.gpa, scene);
        if (flat.quads.items.ptr == v.flat.quads.items.ptr) {
            t.history.take(&v.flat.quads, flat, key);
        } else try t.history.remember(v.gpa, flat, key);
    }

    /// The image and the damage of a draw with `load_pass`, for `record`.
    const Load = struct { image: c.VkImage, layout: c.VkImageLayout, damage: renderer_mod.Damage, move: ?renderer_mod.History.Scroll = null };

    /// Makes `scratch` at least W by H.
    fn ensureScratch(v: *Vulkan, w: u32, h: u32) !void {
        if (v.scratch != null and v.scratch_size[0] >= w and v.scratch_size[1] >= h) return;
        if (v.scratch != null) {
            _ = v.dfn.vkDeviceWaitIdle.?(v.device);
            v.dfn.vkDestroyImage.?(v.device, v.scratch, null);
            v.dfn.vkFreeMemory.?(v.device, v.scratch_memory, null);
            v.scratch = null;
            v.scratch_memory = null;
        }
        const sw = @max(w, v.scratch_size[0]);
        const sh = @max(h, v.scratch_size[1]);
        try v.createImage(sw, sh, c.VK_FORMAT_R8G8B8A8_UNORM, c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT | c.VK_IMAGE_USAGE_TRANSFER_DST_BIT, &v.scratch, &v.scratch_memory);
        v.scratch_size = .{ sw, sh };
    }

    /// Records the move of the pixels of the area of SC by (dx, dy) in
    /// IMAGE, which is in the layout LAYOUT: the pixels that still show go
    /// to `scratch` and back to their new place. A copy within one image
    /// must not overlap, so it takes two. The image ends in the layout of
    /// a transfer destination.
    fn recordMove(v: *Vulkan, image: c.VkImage, layout: c.VkImageLayout, sc: renderer_mod.History.Scroll) void {
        const a = sc.area;
        // The new place of the pixels that still show, and where they were.
        const x0 = @max(a[0], a[0] + sc.dx);
        const y0 = @max(a[1], a[1] + sc.dy);
        const x1 = @min(a[2], a[2] + sc.dx);
        const y1 = @min(a[3], a[3] + sc.dy);
        const sub: c.VkImageSubresourceLayers = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 };
        var r = std.mem.zeroes(c.VkImageCopy);
        r.srcSubresource = sub;
        r.dstSubresource = sub;
        r.srcOffset = .{ .x = x0 - sc.dx, .y = y0 - sc.dy, .z = 0 };
        r.dstOffset = r.srcOffset;
        r.extent = .{ .width = @intCast(x1 - x0), .height = @intCast(y1 - y0), .depth = 1 };
        v.barrier(v.scratch, c.VK_IMAGE_LAYOUT_UNDEFINED, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 0, c.VK_ACCESS_TRANSFER_WRITE_BIT, c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT);
        v.barrier(image, layout, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, c.VK_ACCESS_MEMORY_READ_BIT | c.VK_ACCESS_TRANSFER_READ_BIT, c.VK_ACCESS_TRANSFER_READ_BIT, c.VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT);
        v.dfn.vkCmdCopyImage.?(v.cmd, image, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, v.scratch, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &r);
        v.barrier(v.scratch, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, c.VK_ACCESS_TRANSFER_WRITE_BIT, c.VK_ACCESS_TRANSFER_READ_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT);
        v.barrier(image, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, c.VK_ACCESS_TRANSFER_READ_BIT, c.VK_ACCESS_TRANSFER_WRITE_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT, c.VK_PIPELINE_STAGE_TRANSFER_BIT);
        r.dstOffset = .{ .x = x0, .y = y0, .z = 0 };
        v.dfn.vkCmdCopyImage.?(v.cmd, v.scratch, c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, image, c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &r);
    }

    /// True when the quad is a box with a whole-pixel rectangle, square corners, no border, and
    /// one color. Its pixels inside the rectangle have full coverage and the pixels around it
    /// have none, so the solid pipeline draws it with the same pixels as the main one. A node
    /// moves the quad by whole pixels, so the rectangle stays whole.
    fn isSolid(q: *const Quad) bool {
        if (q.kind != 0 or q.uv[3] > 0) return false;
        const z: @Vector(4, f32) = @splat(0);
        const r: @Vector(4, f32) = q.rect;
        if (@reduce(.Or, r != @round(r))) return false;
        if (@reduce(.Or, @as(@Vector(4, f32), q.radii) != z) or @reduce(.Or, @as(@Vector(4, f32), q.border) != z)) return false;
        return @reduce(.And, @as(@Vector(4, f32), q.fill) == @as(@Vector(4, f32), q.fill2));
    }

    /// True when the quad is an opaque box with square corners, no border,
    /// and a gradient, whose drawn area (its rectangle cut to its clip)
    /// has whole-pixel edges. Each pixel of that area is at least a half
    /// inside the rectangle, so the main shader gives it full coverage of
    /// the fill and none of a border, which is what `grad.frag` draws. A
    /// node moves the area by whole pixels, and its clip cuts at whole
    /// pixels or cuts nothing.
    fn isGradient(q: *const Quad) bool {
        if (q.kind != 0) return false;
        const z: @Vector(4, f32) = @splat(0);
        if (@reduce(.Or, @as(@Vector(4, f32), q.radii) != z) or @reduce(.Or, @as(@Vector(4, f32), q.border) != z)) return false;
        if (q.fill[3] < 1 or q.fill2[3] < 1 or q.params[3] < 1) return false;
        const x0 = @max(q.rect[0], q.clip[0]);
        const y0 = @max(q.rect[1], q.clip[1]);
        const x1 = @min(q.rect[0] + q.rect[2], q.clip[0] + q.clip[2]);
        const y1 = @min(q.rect[1] + q.rect[3], q.clip[1] + q.clip[3]);
        const e: @Vector(4, f32) = .{ x0, y0, x1, y1 };
        return @reduce(.And, e == @round(e));
    }

    /// True when the quad is a ramp with square corners whose drawn area
    /// has whole-pixel edges: each pixel has full coverage, which is what
    /// `ramp.frag` draws.
    fn isRampFast(q: *const Quad) bool {
        if (q.kind != @backingInt(scene_mod.Kind.ramp)) return false;
        const z: @Vector(4, f32) = @splat(0);
        if (@reduce(.Or, @as(@Vector(4, f32), q.radii) != z)) return false;
        const x0 = @max(q.rect[0], q.clip[0]);
        const y0 = @max(q.rect[1], q.clip[1]);
        const x1 = @min(q.rect[0] + q.rect[2], q.clip[0] + q.clip[2]);
        const y1 = @min(q.rect[1] + q.rect[3], q.clip[1] + q.clip[3]);
        const e: @Vector(4, f32) = .{ x0, y0, x1, y1 };
        return @reduce(.And, e == @round(e));
    }

    /// The pipeline of a quad: 1 solid, 2 gradient, 3 ramp, 0 the main one.
    fn pipelineOf(q: *const Quad) u2 {
        if (isSolid(q)) return 1;
        if (isGradient(q)) return 2;
        if (isRampFast(q)) return 3;
        return 0;
    }

    /// The pixels a quad touches on the target, as x0, y0, x1, y1: the
    /// rectangle with the padding of `quad.vert`, cut to the quad's clip,
    /// moved by its node, and cut to the node's clip. Empty when x1 <= x0
    /// or y1 <= y0.
    fn reach(q: *const Quad, nodes: []const Node) [4]f32 {
        const pad: f32 = switch (q.kind) {
            // A box and a ramp, and a mesh, whose edges blend half a pixel out (meshgpu.zig).
            @backingInt(scene_mod.Kind.box), @backingInt(scene_mod.Kind.mesh), @backingInt(scene_mod.Kind.ramp) => 1,
            @backingInt(scene_mod.Kind.shadow) => @max(q.params[2], 1) + 1,
            else => 0,
        };
        return place(q, nodes, pad);
    }

    fn place(q: *const Quad, nodes: []const Node, pad: f32) [4]f32 {
        var x0 = @max(q.rect[0] - pad, q.clip[0]);
        var y0 = @max(q.rect[1] - pad, q.clip[1]);
        var x1 = @min(q.rect[0] + q.rect[2] + pad, q.clip[0] + q.clip[2]);
        var y1 = @min(q.rect[1] + q.rect[3] + pad, q.clip[1] + q.clip[3]);
        if (q.node != 0 and q.node < nodes.len) {
            const nd = nodes[q.node];
            x0 = @max(x0 + nd.tx, nd.clip[0]);
            y0 = @max(y0 + nd.ty, nd.clip[1]);
            x1 = @min(x1 + nd.tx, nd.clip[0] + nd.clip[2]);
            y1 = @min(y1 + nd.ty, nd.clip[1] + nd.clip[3]);
        }
        return .{ x0, y0, x1, y1 };
    }

    /// A solid box with full alpha and opacity: every pixel of its
    /// rectangle (cut to its clips) gets its color, whatever was below.
    const Occluder = struct { index: usize, r: [4]f32 };

    /// Area in pixels from which an opaque box counts as an occluder.
    /// Small boxes hide little and would make the test longer.
    const occluder_area: f32 = 128 * 128;

    /// True when the box R (x0, y0, x1, y1) of a quad meets a box of the damage D.
    fn reachesDamage(r: [4]f32, d: renderer_mod.Damage) bool {
        for (d.items()) |b| {
            if (r[0] < @as(f32, @floatFromInt(b[2])) and r[2] > @as(f32, @floatFromInt(b[0])) and
                r[1] < @as(f32, @floatFromInt(b[3])) and r[3] > @as(f32, @floatFromInt(b[1]))) return true;
        }
        return false;
    }

    /// The box R of the damage cut to the target, or null when nothing is left.
    fn clipBox(r: renderer_mod.Rect, extent: c.VkExtent2D) ?c.VkRect2D {
        const w: i32 = @intCast(extent.width);
        const h: i32 = @intCast(extent.height);
        const x0 = @max(r[0], 0);
        const y0 = @max(r[1], 0);
        const x1 = @min(r[2], w);
        const y1 = @min(r[3], h);
        if (x1 <= x0 or y1 <= y0) return null;
        return .{ .offset = .{ .x = x0, .y = y0 }, .extent = .{ .width = @intCast(x1 - x0), .height = @intCast(y1 - y0) } };
    }

    /// The smallest box that holds the boxes B: the render area of a draw of the damage.
    fn boundsOf(b: []const c.VkRect2D) c.VkRect2D {
        if (b.len == 0) return .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = 0, .height = 0 } };
        var x0 = b[0].offset.x;
        var y0 = b[0].offset.y;
        var x1 = x0 + @as(i32, @intCast(b[0].extent.width));
        var y1 = y0 + @as(i32, @intCast(b[0].extent.height));
        for (b[1..]) |e| {
            x0 = @min(x0, e.offset.x);
            y0 = @min(y0, e.offset.y);
            x1 = @max(x1, e.offset.x + @as(i32, @intCast(e.extent.width)));
            y1 = @max(y1, e.offset.y + @as(i32, @intCast(e.extent.height)));
        }
        return .{ .offset = .{ .x = x0, .y = y0 }, .extent = .{ .width = @intCast(x1 - x0), .height = @intCast(y1 - y0) } };
    }

    /// Fills `kept` with the quads of the scene that can change a pixel:
    /// a quad that touches no pixel, or whose pixels all lie inside a
    /// later opaque solid box, is left out. Blending a color of alpha 1
    /// replaces the pixel, so the frame has the same bytes.
    fn cull(v: *Vulkan, scene: *const Scene) !void {
        const quads = scene.quads.items;
        const nodes = scene.nodes.items;
        v.kept.clearRetainingCapacity();
        v.occluders.clearRetainingCapacity();
        v.stats.sliced = 0;
        try v.kept.ensureTotalCapacity(v.gpa, quads.len);
        if (!v.shortcuts) {
            v.kept.appendSliceAssumeCapacity(quads);
            v.stats.culled = 0;
            return;
        }
        for (quads, 0..) |*q, i| {
            if (!isSolid(q) or q.fill[3] * q.params[3] < 1) continue;
            const r = place(q, nodes, 0);
            if ((r[2] - r[0]) * (r[3] - r[1]) >= occluder_area and r[2] > r[0] and r[3] > r[1])
                try v.occluders.append(v.gpa, .{ .index = i, .r = r });
        }
        const occ = v.occluders.items;
        // The occluders after quad i are occ[first..].
        var first: usize = 0;
        for (quads, 0..) |*q, i| {
            while (first < occ.len and occ[first].index <= i) first += 1;
            const r = reach(q, nodes);
            if (r[2] <= r[0] or r[3] <= r[1]) continue;
            // A draw of the damage keeps only the quads that reach its boxes.
            if (v.load) |ld| if (!reachesDamage(r, ld.damage)) continue;
            const hidden = for (occ[first..]) |o| {
                if (o.r[0] <= r[0] and o.r[1] <= r[1] and o.r[2] >= r[2] and o.r[3] >= r[3]) break true;
            } else false;
            if (hidden) continue;
            if (!try v.split(q)) try v.kept.append(v.gpa, q.*);
        }
        v.stats.culled = quads.len -| v.kept.items.len;
    }

    /// Cuts an opaque box with a whole-pixel rectangle and whole-pixel
    /// borders into nine slices, as a skin of nine pieces would, but with no
    /// texture: the four corner squares of the largest radius go to the main
    /// shader, and the rest is plain color. Along a straight side each pixel
    /// is either all border or all fill, since the sides and the borders fall
    /// on pixel edges: the main shader gives a border pixel the border color
    /// with alpha 1 (border coverage 1, fill coverage 0) and a fill pixel the
    /// fill with alpha 1, which the solid and gradient pipelines give too.
    /// The pixels of the padding outside the rectangle have no coverage and
    /// draw nothing, so no piece covers them. False when the box does not
    /// qualify; `split` then cuts it into strips.
    fn slice(v: *Vulkan, q: *const Quad, gradient: bool) !bool {
        const r: @Vector(4, f32) = q.rect;
        const bv: @Vector(4, f32) = q.border;
        if (@reduce(.Or, r != @round(r)) or @reduce(.Or, bv != @round(bv))) return false;
        const has_border = @reduce(.Or, bv != @as(@Vector(4, f32), @splat(0)));
        if (has_border and q.border_color[3] * q.params[3] < 1) return false;
        const rad = @ceil(@reduce(.Max, @as(@Vector(4, f32), q.radii)));
        const bt = q.border[0];
        const br = q.border[1];
        const bb = q.border[2];
        const bl = q.border[3];
        const x0 = q.rect[0];
        const y0 = q.rect[1];
        const x1 = q.rect[0] + q.rect[2];
        const y1 = q.rect[1] + q.rect[3];
        // A corner square holds the round of the outer and the inner edge
        // (the inner radius is at most the outer one less the border) and
        // the meeting of two borders, so it is as wide as the largest
        // radius and the widest border. Then the border sides, the fill
        // column, and the two fill bands beside it tile the rest.
        const cs = @max(@max(rad, 0), @reduce(.Max, bv));
        if (2 * cs >= x1 - x0 or 2 * cs >= y1 - y0) return false;
        if (bl + br >= x1 - x0 or bt + bb >= y1 - y0) return false;
        try v.kept.ensureUnusedCapacity(v.gpa, 16);
        v.stats.sliced += 1;
        // The corners, drawn by the main shader with the clip cut to them.
        if (cs > 0) {
            const corners = [4][4]f32{
                .{ x0, y0, x0 + cs, y0 + cs },
                .{ x1 - cs, y0, x1, y0 + cs },
                .{ x1 - cs, y1 - cs, x1, y1 },
                .{ x0, y1 - cs, x0 + cs, y1 },
            };
            for (corners) |cr| v.pieceMain(q, cr);
        }
        // The border along each side, between the corners.
        if (has_border) {
            const sides = [4][4]f32{
                .{ x0 + cs, y0, x1 - cs, y0 + bt },
                .{ x0 + cs, y1 - bb, x1 - cs, y1 },
                .{ x0, y0 + cs, x0 + bl, y1 - cs },
                .{ x1 - br, y0 + cs, x1, y1 - cs },
            };
            for (sides) |s| v.pieceSolid(q, s, q.border_color);
        }
        // The fill: inside the borders, less the corner squares.
        const fx0 = x0 + bl;
        const fy0 = y0 + bt;
        const fx1 = x1 - br;
        const fy1 = y1 - bb;
        const fills = [3][4]f32{
            .{ @max(fx0, x0 + cs), fy0, @min(fx1, x1 - cs), fy1 }, // the middle column, full height
            .{ fx0, @max(fy0, y0 + cs), @max(fx0, x0 + cs), @min(fy1, y1 - cs) }, // left of it
            .{ @min(fx1, x1 - cs), @max(fy0, y0 + cs), fx1, @min(fy1, y1 - cs) }, // right of it
        };
        for (fills) |f| {
            if (gradient) v.pieceGradient(q, f) else v.pieceSolid(q, f, q.fill);
        }
        return true;
    }

    /// The quad Q cut to the piece P (x0, y0, x1, y1) by its clip.
    fn cutClip(q: *const Quad, p: [4]f32) ?[4]f32 {
        const cx0 = @max(q.clip[0], p[0]);
        const cy0 = @max(q.clip[1], p[1]);
        const cx1 = @min(q.clip[0] + q.clip[2], p[2]);
        const cy1 = @min(q.clip[1] + q.clip[3], p[3]);
        if (cx1 <= cx0 or cy1 <= cy0) return null;
        return .{ cx0, cy0, cx1 - cx0, cy1 - cy0 };
    }

    fn pieceMain(v: *Vulkan, q: *const Quad, p: [4]f32) void {
        var e = q.*;
        e.clip = cutClip(q, p) orelse return;
        v.kept.appendAssumeCapacity(e);
    }

    fn pieceSolid(v: *Vulkan, q: *const Quad, p: [4]f32, color: [4]f32) void {
        if (p[2] <= p[0] or p[3] <= p[1]) return;
        var e = q.*;
        e.rect = .{ p[0], p[1], p[2] - p[0], p[3] - p[1] };
        e.radii = .{ 0, 0, 0, 0 };
        e.border = .{ 0, 0, 0, 0 };
        e.fill = color;
        e.fill2 = color;
        e.uv = .{ 0, 0, 0, 0 };
        v.kept.appendAssumeCapacity(e);
    }

    fn pieceGradient(v: *Vulkan, q: *const Quad, p: [4]f32) void {
        if (p[2] <= p[0] or p[3] <= p[1]) return;
        var e = q.*;
        e.clip = cutClip(q, p) orelse return;
        e.radii = .{ 0, 0, 0, 0 };
        e.border = .{ 0, 0, 0, 0 };
        v.kept.appendAssumeCapacity(e);
    }
    /// The smallest inside, in pixels, for which `split` pays.
    const split_area: f32 = 32 * 32;

    /// Draws a box with round corners or a border as its inside and
    /// four strips around it. The inside of a box of one color is a solid
    /// box, and that of a gradient is the box with square corners, no
    /// border, and its clip cut to the inside, which keeps the gradient line
    /// of the box. The solid and gradient pipelines fill them at a fraction
    /// of the cost of the main shader. The strips are the box with its clip cut to them, so the
    /// main shader draws only the edge. A pixel of the inside is at least
    /// the largest radius plus the widest border plus a half from each
    /// side, so the main shader would give it full coverage of the fill and
    /// none of the border: the color with alpha 1, as the solid pipeline
    /// gives. The strips and the inside meet at whole pixels and do not
    /// overlap. False when the box does not qualify.
    fn split(v: *Vulkan, q: *const Quad) !bool {
        if (q.kind == @backingInt(scene_mod.Kind.ramp)) return v.splitRamp(q);
        if (q.kind != 0) return false;
        const gradient = q.uv[3] > 0 or !@reduce(.And, @as(@Vector(4, f32), q.fill) == @as(@Vector(4, f32), q.fill2));
        // The gradient pipeline takes opaque boxes only; the solid one takes any alpha.
        if (gradient and (q.fill[3] < 1 or q.fill2[3] < 1 or q.params[3] < 1)) return false;
        if (isSolid(q) or isGradient(q)) return false;
        if (try v.slice(q, gradient)) return true;
        const rad = @reduce(.Max, @as(@Vector(4, f32), q.radii));
        const bw = @reduce(.Max, @as(@Vector(4, f32), q.border));
        const inset = @ceil(@max(rad, 0) + @max(bw, 0));
        const x0 = @ceil(q.rect[0]) + inset;
        const y0 = @ceil(q.rect[1]) + inset;
        const x1 = @floor(q.rect[0] + q.rect[2]) - inset;
        const y1 = @floor(q.rect[1] + q.rect[3]) - inset;
        if (x1 - x0 < 1 or y1 - y0 < 1 or (x1 - x0) * (y1 - y0) < split_area) return false;
        const far: f32 = 1e9;
        const strips = [4][4]f32{
            .{ -far, -far, far, y0 }, // top, full width
            .{ -far, y1, far, far }, // bottom, full width
            .{ -far, y0, x0, y1 }, // left
            .{ x1, y0, far, y1 }, // right
        };
        try v.kept.ensureUnusedCapacity(v.gpa, 5);
        for (strips) |s| {
            var e = q.*;
            const cx0 = @max(q.clip[0], s[0]);
            const cy0 = @max(q.clip[1], s[1]);
            const cx1 = @min(q.clip[0] + q.clip[2], s[2]);
            const cy1 = @min(q.clip[1] + q.clip[3], s[3]);
            if (cx1 <= cx0 or cy1 <= cy0) continue;
            e.clip = .{ cx0, cy0, cx1 - cx0, cy1 - cy0 };
            v.kept.appendAssumeCapacity(e);
        }
        var in = q.*;
        if (gradient) {
            const cx0 = @max(q.clip[0], x0);
            const cy0 = @max(q.clip[1], y0);
            const cx1 = @min(q.clip[0] + q.clip[2], x1);
            const cy1 = @min(q.clip[1] + q.clip[3], y1);
            if (cx1 <= cx0 or cy1 <= cy0) return true;
            in.clip = .{ cx0, cy0, cx1 - cx0, cy1 - cy0 };
        } else in.rect = .{ x0, y0, x1 - x0, y1 - y0 };
        in.radii = .{ 0, 0, 0, 0 };
        in.border = .{ 0, 0, 0, 0 };
        v.kept.appendAssumeCapacity(in);
        return true;
    }

    /// Draws a ramp with round corners or edges between pixels as its
    /// inside and four strips around it, as `split` does a box: the inside
    /// is the ramp with square corners and its clip cut to the pixels that
    /// the shape covers in full, for the ramp pipeline, and the strips are
    /// the ramp with its clip cut to them, for the main shader. A cut of the
    /// clip leaves the matrix and the row of the ramp, so a pixel has the
    /// same color in either piece, translucent or not. False when the ramp
    /// does not qualify.
    fn splitRamp(v: *Vulkan, q: *const Quad) !bool {
        if (isRampFast(q)) return false;
        const rad = @reduce(.Max, @as(@Vector(4, f32), q.radii));
        const inset = @ceil(@max(rad, 0));
        const x0 = @ceil(q.rect[0]) + inset;
        const y0 = @ceil(q.rect[1]) + inset;
        const x1 = @floor(q.rect[0] + q.rect[2]) - inset;
        const y1 = @floor(q.rect[1] + q.rect[3]) - inset;
        if (x1 - x0 < 1 or y1 - y0 < 1 or (x1 - x0) * (y1 - y0) < split_area) return false;
        const far: f32 = 1e9;
        const pieces = [4][4]f32{
            .{ -far, -far, far, y0 }, // top, full width
            .{ -far, y1, far, far }, // bottom, full width
            .{ -far, y0, x0, y1 }, // left
            .{ x1, y0, far, y1 }, // right
        };
        try v.kept.ensureUnusedCapacity(v.gpa, 5);
        for (pieces) |p| v.pieceMain(q, p);
        var in = q.*;
        in.clip = cutClip(q, .{ x0, y0, x1, y1 }) orelse return true;
        in.radii = .{ 0, 0, 0, 0 };
        v.kept.appendAssumeCapacity(in);
        return true;
    }

    /// Begins the command buffer and records the draw of a scene into a
    /// framebuffer of `extent` pixels, turned by `rot` quarter turns.
    fn record(v: *Vulkan, scene: *const Scene, atlas: *const Atlas, pass: c.VkRenderPass, fb: c.VkFramebuffer, extent: c.VkExtent2D, rot: u32) !void {
        const r0 = host.nowUs();
        try v.cull(scene);
        const n = v.kept.items.len;
        // The vertices of the mesh quads that the cull kept, and where each one is.
        v.mesh_verts.clearRetainingCapacity();
        v.mesh_runs.clearRetainingCapacity();
        for (v.kept.items, 0..) |*q, i| {
            if (q.kind != @backingInt(scene_mod.Kind.mesh)) continue;
            const first = v.mesh_verts.items.len;
            try meshgpu.append(v.gpa, scene, q, &v.mesh_verts);
            try v.mesh_runs.append(v.gpa, .{ .quad = @intCast(i), .first = @intCast(first), .count = @intCast(v.mesh_verts.items.len - first) });
        }
        const mesh_need: u64 = @as(u64, v.mesh_verts.items.len) * @sizeOf(meshgpu.Vert);
        if (mesh_need > v.mesh_buf.size) {
            var size = v.mesh_buf.size;
            while (size < mesh_need) size *= 2;
            _ = v.dfn.vkDeviceWaitIdle.?(v.device);
            v.destroyBuffer(&v.mesh_buf);
            try v.createBuffer(&v.mesh_buf, size, c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        }
        if (mesh_need > 0) @memcpy(v.mesh_buf.mapped.?[0..mesh_need], std.mem.sliceAsBytes(v.mesh_verts.items));
        const need: u64 = @as(u64, n) * @sizeOf(Quad);
        if (need > v.instances.size) {
            var size = v.instances.size;
            while (size < need) size *= 2;
            _ = v.dfn.vkDeviceWaitIdle.?(v.device);
            v.destroyBuffer(&v.instances);
            try v.createBuffer(&v.instances, size, c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        }
        if (n > 0) @memcpy(v.instances.mapped.?[0..need], std.mem.sliceAsBytes(v.kept.items));
        // The node table: the quads of node 0 read no entry, so a scene with no nodes uploads none.
        const nn = scene.nodes.items.len;
        if (nn * @sizeOf(Node) > v.nodes.size) {
            var size = v.nodes.size;
            while (size < nn * @sizeOf(Node)) size *= 2;
            _ = v.dfn.vkDeviceWaitIdle.?(v.device);
            try v.createNodes(size);
        }
        if (nn > 0) @memcpy(v.nodes.mapped.?[0 .. nn * @sizeOf(Node)], std.mem.sliceAsBytes(scene.nodes.items));
        const r1 = host.nowUs();
        v.stats.upload_us = r1 - r0;
        v.stats.quad_bytes = need;
        try v.begin();
        if (v.query_pool != null) {
            v.dfn.vkCmdResetQueryPool.?(v.cmd, v.query_pool, 0, 2);
            v.dfn.vkCmdWriteTimestamp.?(v.cmd, c.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, v.query_pool, 0);
        }
        v.syncAtlas(atlas);
        // A draw of the damage keeps the image: it comes from the layout it
        // was left in to the attachment layout of `load_pass`.
        if (v.load) |ld| {
            var layout = ld.layout;
            if (ld.move) |sc| {
                v.recordMove(ld.image, layout, sc);
                layout = c.VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
            }
            v.barrier(ld.image, layout, c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, c.VK_ACCESS_TRANSFER_READ_BIT | c.VK_ACCESS_TRANSFER_WRITE_BIT | c.VK_ACCESS_MEMORY_READ_BIT, c.VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, c.VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT);
        }
        var clear = c.VkClearValue{ .color = .{ .float32 = scene.clear } };
        var rb = zero(c.VkRenderPassBeginInfo, c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO);
        rb.renderPass = pass;
        rb.framebuffer = fb;
        const full = c.VkRect2D{ .offset = .{ .x = 0, .y = 0 }, .extent = extent };
        // The boxes to draw: the whole target, or each box of the damage.
        var boxes: [4]c.VkRect2D = @splat(full);
        var nb: usize = 1;
        if (v.load) |ld| {
            nb = 0;
            for (ld.damage.items()) |r| if (clipBox(r, extent)) |b| {
                boxes[nb] = b;
                nb += 1;
            };
        }
        rb.renderArea = if (v.load != null) boundsOf(boxes[0..nb]) else full;
        rb.clearValueCount = 1;
        rb.pClearValues = &clear;
        v.dfn.vkCmdBeginRenderPass.?(v.cmd, &rb, c.VK_SUBPASS_CONTENTS_INLINE);
        v.stats.drawn = .{ 0, 0, 0, 0 };
        if (n > 0 or v.load != null) {
            const viewport = c.VkViewport{ .x = 0, .y = 0, .width = @floatFromInt(extent.width), .height = @floatFromInt(extent.height), .minDepth = 0, .maxDepth = 1 };
            v.dfn.vkCmdSetViewport.?(v.cmd, 0, 1, &viewport);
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
            // Each box gets the clear color and then every quad over it, in
            // paint order. A pixel in two boxes is cleared again before the
            // second, so it is drawn once in the end. A mesh quad draws its
            // triangles with the mesh pipeline, and each run of quads of one
            // pipeline (solid, gradient, or main) is one draw.
            const quads = v.kept.items;
            const mesh_kind: u32 = @backingInt(scene_mod.Kind.mesh);
            for (boxes[0..nb]) |*box| {
                if (v.load != null) {
                    const ca = c.VkClearAttachment{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .colorAttachment = 0, .clearValue = clear };
                    const cr = c.VkClearRect{ .rect = box.*, .baseArrayLayer = 0, .layerCount = 1 };
                    v.dfn.vkCmdClearAttachments.?(v.cmd, 1, &ca, 1, &cr);
                }
                v.dfn.vkCmdSetScissor.?(v.cmd, 0, 1, box);
                var mr: usize = 0;
                var i: usize = 0;
                while (i < n) {
                    if (quads[i].kind == mesh_kind) {
                        const run = v.mesh_runs.items[mr];
                        mr += 1;
                        if (run.count > 0) {
                            v.dfn.vkCmdBindPipeline.?(v.cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, v.mesh_pipeline);
                            v.dfn.vkCmdBindVertexBuffers.?(v.cmd, 0, 1, &v.mesh_buf.buf, &offset);
                            v.dfn.vkCmdDraw.?(v.cmd, run.count, 1, run.first, 0);
                        }
                        i += 1;
                        continue;
                    }
                    const kind = if (v.shortcuts) pipelineOf(&quads[i]) else 0;
                    var j = i + 1;
                    while (j < n and quads[j].kind != mesh_kind and (if (v.shortcuts) pipelineOf(&quads[j]) else 0) == kind) j += 1;
                    const pipe = switch (kind) {
                        1 => v.solid_pipeline,
                        2 => v.grad_pipeline,
                        3 => v.ramp_pipeline,
                        else => v.pipeline,
                    };
                    v.dfn.vkCmdBindPipeline.?(v.cmd, c.VK_PIPELINE_BIND_POINT_GRAPHICS, pipe);
                    v.dfn.vkCmdBindVertexBuffers.?(v.cmd, 0, 1, &v.instances.buf, &offset);
                    v.stats.drawn[kind] += j - i;
                    v.dfn.vkCmdDraw.?(v.cmd, 4, @intCast(j - i), 0, @intCast(i));
                    i = j;
                }
            }
        }
        v.dfn.vkCmdEndRenderPass.?(v.cmd);
        if (v.query_pool != null) v.dfn.vkCmdWriteTimestamp.?(v.cmd, c.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, v.query_pool, 1);
        v.stats.record_us = host.nowUs() - r1;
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
        const odd = rot & 1 == 1;
        var extent = c.VkExtent2D{ .width = if (odd) h else w, .height = if (odd) w else h };
        extent.width = std.math.clamp(extent.width, caps.minImageExtent.width, @max(caps.minImageExtent.width, caps.maxImageExtent.width));
        extent.height = std.math.clamp(extent.height, caps.minImageExtent.height, @max(caps.minImageExtent.height, caps.maxImageExtent.height));
        var count = caps.minImageCount + 1;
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
        ci.presentMode = c.VK_PRESENT_MODE_FIFO_KHR;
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
    /// size. It waits for the fence of the draw, as `draw` does.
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
            try v.record(scene, atlas, v.present_pass, v.swap.fbs[index], v.swap.extent, v.swap.rot);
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
            try check(v.dfn.vkQueueSubmit.?(v.queue, 1, &si, v.fence));
            var pi = zero(c.VkPresentInfoKHR, c.VK_STRUCTURE_TYPE_PRESENT_INFO_KHR);
            pi.waitSemaphoreCount = 1;
            pi.pWaitSemaphores = &v.swap.done[index];
            pi.swapchainCount = 1;
            pi.pSwapchains = &v.swap.chain;
            pi.pImageIndices = &index;
            const pr = v.dfn.vkQueuePresentKHR.?(v.queue, &pi);
            // The fence waits for the draw. The present has no fence, and the next acquire waits for its image.
            try v.waitFence();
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
        const layout: c.VkImageLayout = if (t.fd >= 0) c.VK_IMAGE_LAYOUT_GENERAL else c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        v.dfn.vkCmdCopyImageToBuffer.?(v.cmd, t.image, layout, v.readback.buf, 1, &region);
        try v.submitAndWait();
        @memcpy(out.pixels[0..bytes], v.readback.mapped.?[0..bytes]);
        out.width = t.width;
        out.height = t.height;
    }

    /// Copies the pixels that the last `draw` to the target T changed into
    /// OUT, an image that holds what an earlier `readPixels` or
    /// `readDamage` of T gave: the boxes of the damage, or all after a full draw.
    pub fn readDamage(v: *Vulkan, t: *Target, out: *Image) !void {
        const d = v.damage orelse return v.readPixels(t, out);
        return v.readBoxes(t, out, d.items());
    }

    /// Copies the boxes B of the target T into OUT, an image of its size.
    pub fn readBoxes(v: *Vulkan, t: *Target, out: *Image, b: []const renderer_mod.Rect) !void {
        if (b.len == 0) return;
        const bytes: u64 = @as(u64, t.width) * t.height * 4;
        if (v.readback.size < bytes) {
            v.destroyBuffer(&v.readback);
            try v.createBuffer(&v.readback, bytes, c.VK_BUFFER_USAGE_TRANSFER_DST_BIT);
        }
        const extent: c.VkExtent2D = .{ .width = t.width, .height = t.height };
        var regions: [4]c.VkBufferImageCopy = undefined;
        var boxes: [4]c.VkRect2D = undefined;
        var n: u32 = 0;
        for (b[0..@min(b.len, 4)]) |r| {
            const box = clipBox(r, extent) orelse continue;
            boxes[n] = box;
            // Each box goes to its place in a buffer laid out as the image.
            var region = std.mem.zeroes(c.VkBufferImageCopy);
            region.bufferOffset = (@as(u64, @intCast(box.offset.y)) * t.width + @as(u64, @intCast(box.offset.x))) * 4;
            region.bufferRowLength = t.width;
            region.imageSubresource = .{ .aspectMask = c.VK_IMAGE_ASPECT_COLOR_BIT, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 };
            region.imageOffset = .{ .x = box.offset.x, .y = box.offset.y, .z = 0 };
            region.imageExtent = .{ .width = box.extent.width, .height = box.extent.height, .depth = 1 };
            regions[n] = region;
            n += 1;
        }
        if (n == 0) return;
        try v.begin();
        const layout: c.VkImageLayout = if (t.fd >= 0) c.VK_IMAGE_LAYOUT_GENERAL else c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        v.dfn.vkCmdCopyImageToBuffer.?(v.cmd, t.image, layout, v.readback.buf, n, &regions);
        try v.submitAndWait();
        const stride: usize = @as(usize, t.width) * 4;
        for (boxes[0..n]) |box| {
            const x0: usize = @intCast(box.offset.x);
            const y0: usize = @intCast(box.offset.y);
            for (y0..y0 + box.extent.height) |y| {
                const at = y * stride + x0 * 4;
                const len = @as(usize, box.extent.width) * 4;
                @memcpy(out.pixels[at..][0..len], v.readback.mapped.?[at..][0..len]);
            }
        }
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
