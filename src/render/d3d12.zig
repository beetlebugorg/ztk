//! The Direct3D 12 renderer. It draws a scene with one instanced draw
//! call: each `Quad` is one instance of a triangle strip of four
//! vertices. The quads and the atlas page are buffers in an upload heap,
//! and the shaders read them as root shader resource views, so the root
//! signature has no descriptor table and the renderer has no shader
//! descriptor heap. The root signature has two constants (the target
//! size), the quad buffer, and the atlas buffer. The shaders are the HLSL
//! source of `shaders/quad.hlsl`, compiled at `init` with `D3DCompile`.
//!
//! A draw records one command list, submits it, and waits on a fence, so
//! the CPU and the GPU never share a buffer, as in the Vulkan renderer.
//! The quad buffer grows by a factor of two. The atlas buffer has one
//! page and gets the page again when the generation of the atlas
//! changes. An offscreen target is a texture in `R8G8B8A8_UNORM` with its
//! own render target view. Between draws it is in the copy source state,
//! so `readPixels` copies it to a readback buffer with no barrier.
//!
//! The device is on the first adapter of `EnumAdapterByGpuPreference`.
//! When that adapter has no Direct3D 12 device, or with `warp` set, it is
//! on the WARP adapter, the software rasterizer of Windows. Image quads
//! (kind 3) read the RGBA image page of the atlas from a third buffer with
//! the bilinear filter of the CPU renderer, as the Vulkan renderer does.
//!
//! The mesh quads of the drawing API (kind mesh) are triangles of
//! `meshgpu.Vert` in a fourth buffer, drawn with a third pipeline from
//! `shaders/mesh.hlsl`, which reads them as the root view of the quads.
//! The quads draw in runs between the mesh quads, so the paint order
//! stays.
//!
//! An external image (`text/external.zig`), such as the frame of a web
//! view, has a buffer of its own in an upload heap, of any size. Its
//! quads (kind ext) draw one at a time with the main pipeline, the
//! buffer of the image in place of the image page, and its size in the
//! root constants. `syncExternals` copies to the buffer only the part
//! that changed.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const api = @import("d3d12_api.zig");
const scene_mod = @import("../scene.zig");
const renderer_mod = @import("renderer.zig");
const batch_mod = @import("batch.zig");
const host = @import("../sys/host.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const external = @import("../text/external.zig");
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const Kind = scene_mod.Kind;
const Image = renderer_mod.Image;
const slot = api.slot;
const call = api.call;
const check = api.check;
const dcomp = @import("dcomp.zig");
const meshgpu = @import("meshgpu.zig");

pub const available = true;

const shader_source = @embedFile("shaders/quad.hlsl");
const mesh_source = @embedFile("shaders/mesh.hlsl");
const mesh_still_source = @embedFile("shaders/mesh_still.hlsl");
const page_bytes: usize = Atlas.page_size * Atlas.page_size;

comptime {
    // quad.hlsl reads the atlas with a page size of 1024 and the quads with a stride of 160.
    std.debug.assert(Atlas.page_size == 1024);
    std.debug.assert(@sizeOf(Quad) == 160);
    // mesh.hlsl reads the vertices with a stride of 64.
    std.debug.assert(@sizeOf(meshgpu.Vert) == 72);
    // mesh_still.hlsl reads these.
    std.debug.assert(@sizeOf(meshgpu.Still.Vert) == 28);
}

pub const Options = struct {
    /// Use the WARP adapter even when a hardware adapter exists.
    warp: bool = false,
    /// Turn on the debug layer when the machine has it.
    debug: bool = false,
};

pub const Target = struct {
    /// The texture that the next draw writes: the offscreen texture, or
    /// the current back buffer of the swapchain.
    texture: *api.Resource,
    rtv_heap: *api.DescriptorHeap,
    rtv: api.CPU_DESCRIPTOR_HANDLE,
    width: u32,
    height: u32,
    /// The state of the texture between draws.
    rest: u32 = api.RESOURCE_STATE_COPY_SOURCE,
    swap: ?*api.SwapChain3 = null,
    /// The visual of DirectComposition that shows a swapchain for
    /// composition in its window.
    comp: ?dcomp.Comp = null,
    buffers: [2]*api.Resource = undefined,
    rtvs: [2]api.CPU_DESCRIPTOR_HANDLE = undefined,
    /// What an offscreen texture holds, for the damage of the next draw.
    /// A swapchain draws in full.
    history: renderer_mod.History = .{},
};

const Buffer = struct {
    res: ?*api.Resource = null,
    mapped: ?[*]u8 = null,
    size: usize = 0,
};

/// The buffer of an external image: `w * h` texels of RGBA.
const ExtBuffer = struct { id: u32, w: u32, h: u32, buf: Buffer };

pub const D3D12 = struct {
    gpa: std.mem.Allocator,
    lib: api.Lib,
    factory: *api.Factory6,
    device: *api.Device,
    queue: *api.CommandQueue,
    allocator: *api.CommandAllocator,
    list: *api.GraphicsCommandList,
    fence: *api.Fence,
    fence_value: u64 = 0,
    event: api.HANDLE,
    root: *api.RootSignature,
    pipeline: *api.PipelineState,
    pipeline_hole: *api.PipelineState,
    /// The triangles of the mesh quads.
    pipeline_mesh: *api.PipelineState,
    /// Those that stay in their buffer (`meshgpu.Still`).
    pipeline_still: *api.PipelineState,
    /// The cheap pipelines, solid, gradient, and ramp, of `Batch.pipelineOf`
    /// 1 to 3. Null when their shaders did not compile: every quad then
    /// draws with `pipeline`.
    fast: [3]?*api.PipelineState = .{ null, null, null },
    /// The quads that a draw keeps (`Batch.build`).
    batch: batch_mod.Batch,
    /// Whether a draw takes the shortcuts: it leaves out hidden quads,
    /// splits boxes for the cheap pipelines, and draws only the damage of
    /// an offscreen target. The tests draw both ways.
    shortcuts: bool = true,
    /// The boxes of the last draw to an offscreen target, or null when it
    /// drew all.
    damage: ?renderer_mod.Damage = null,
    instances: Buffer = .{},
    mesh: Buffer = .{},
    /// The meshes of the frame: with `still` in `still_buf`, else in `mesh`.
    meshes: meshgpu.Meshes = .{},
    still_buf: Buffer = .{},
    /// The lists of `Scene.flattenedForMeshes`, kept from frame to frame.
    flat: Scene.Flat = .{},
    atlas: Buffer = .{},
    /// The RGBA image page of the atlas, 4 bytes for each texel.
    images: Buffer = .{},
    images_generation: ?u32 = null,
    /// A buffer for each external image of the atlas (`text/external.zig`).
    exts: std.ArrayList(ExtBuffer) = .empty,
    readback: Buffer = .{},
    atlas_generation: ?u32 = null,
    target: ?*Target = null,
    name_buf: [128]u8 = undefined,
    name_len: usize = 0,
    warp: bool = false,
    /// True for an adapter that draws on the CPU.
    software: bool = false,
    /// The microseconds of the last draw in `ExecuteCommandLists`, and in
    /// the wait for its fence (ztk#1356).
    submit_us: i64 = 0,
    wait_us: i64 = 0,

    pub fn init(gpa: std.mem.Allocator, opts: Options) !*D3D12 {
        const lib = try api.load();
        if (opts.debug) {
            var dbg: ?*anyopaque = null;
            if (lib.D3D12GetDebugInterface(&api.IID_ID3D12Debug, &dbg) >= 0) {
                _ = call(void, dbg.?, slot.debug_enable, .{});
                api.release(dbg.?);
            }
        }
        var factory_raw: ?*anyopaque = null;
        check(lib.CreateDXGIFactory2(0, &api.IID_IDXGIFactory6, &factory_raw)) catch return error.NoD3D12;
        const factory: *api.Factory6 = @ptrCast(factory_raw.?);
        errdefer api.release(factory);

        const v = try gpa.create(D3D12);
        errdefer gpa.destroy(v);
        v.* = .{
            .gpa = gpa,
            .lib = lib,
            .factory = factory,
            .device = undefined,
            .queue = undefined,
            .allocator = undefined,
            .list = undefined,
            .fence = undefined,
            .event = undefined,
            .root = undefined,
            .pipeline = undefined,
            .pipeline_hole = undefined,
            .pipeline_mesh = undefined,
            .pipeline_still = undefined,
            .batch = .init(gpa),
        };
        v.device = v.openDevice(opts.warp) orelse return error.NoD3D12;
        errdefer api.release(v.device);
        try v.createQueue();
        errdefer v.releaseQueue();
        try v.createPipeline();
        errdefer {
            api.release(v.pipeline_mesh);
            api.release(v.pipeline_still);
            for (v.fast) |p| if (p) |x| api.release(x);
            api.release(v.pipeline_hole);
            api.release(v.pipeline);
            api.release(v.root);
        }
        try v.createBuffer(&v.instances, 64 * 1024, api.HEAP_TYPE_UPLOAD);
        errdefer v.destroyBuffer(&v.instances);
        try v.createBuffer(&v.mesh, 64 * 1024, api.HEAP_TYPE_UPLOAD);
        errdefer v.destroyBuffer(&v.mesh);
        try v.createBuffer(&v.atlas, page_bytes, api.HEAP_TYPE_UPLOAD);
        errdefer v.destroyBuffer(&v.atlas);
        try v.createBuffer(&v.images, page_bytes * 4, api.HEAP_TYPE_UPLOAD);
        return v;
    }

    pub fn deinit(v: *D3D12) void {
        v.waitIdle();
        v.destroyBuffer(&v.instances);
        v.destroyBuffer(&v.mesh);
        v.destroyBuffer(&v.still_buf);
        v.meshes.deinit(v.gpa);
        v.flat.deinit(v.gpa);
        v.destroyBuffer(&v.atlas);
        v.destroyBuffer(&v.images);
        for (v.exts.items) |*e| v.destroyBuffer(&e.buf);
        v.exts.deinit(v.gpa);
        v.destroyBuffer(&v.readback);
        api.release(v.pipeline_mesh);
        api.release(v.pipeline_still);
        v.batch.deinit();
        for (v.fast) |p| if (p) |x| api.release(x);
        api.release(v.pipeline_hole);
        api.release(v.pipeline);
        api.release(v.root);
        v.releaseQueue();
        api.release(v.device);
        api.release(v.factory);
        v.gpa.destroy(v);
    }

    /// The name of the adapter, in UTF-8.
    pub fn deviceName(v: *const D3D12) []const u8 {
        return v.name_buf[0..v.name_len];
    }

    /// Makes a device on the first adapter by preference, or on WARP.
    fn openDevice(v: *D3D12, warp: bool) ?*api.Device {
        if (!warp) {
            var adapter: ?*anyopaque = null;
            if (call(api.HRESULT, v.factory, slot.factory_enum_by_preference, .{ @as(u32, 0), api.DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, &api.IID_IDXGIAdapter1, &adapter }) >= 0) {
                defer api.release(adapter.?);
                if (v.deviceOn(adapter.?)) |d| return d;
            }
        }
        var adapter: ?*anyopaque = null;
        if (call(api.HRESULT, v.factory, slot.factory_enum_warp, .{ &api.IID_IDXGIAdapter1, &adapter }) < 0) return null;
        defer api.release(adapter.?);
        return v.deviceOn(adapter.?);
    }

    fn deviceOn(v: *D3D12, adapter: *anyopaque) ?*api.Device {
        var dev: ?*anyopaque = null;
        if (v.lib.D3D12CreateDevice(adapter, api.D3D_FEATURE_LEVEL_11_0, &api.IID_ID3D12Device, &dev) < 0) return null;
        var desc: api.ADAPTER_DESC1 = undefined;
        if (call(api.HRESULT, adapter, slot.adapter_desc1, .{&desc}) >= 0) {
            const end = std.mem.indexOfScalar(u16, &desc.Description, 0) orelse desc.Description.len;
            var it = std.unicode.Utf16LeIterator.init(desc.Description[0..end]);
            var n: usize = 0;
            while (it.nextCodepoint() catch null) |cp| {
                var b: [4]u8 = undefined;
                const len = std.unicode.utf8Encode(cp, &b) catch break;
                if (n + len > v.name_buf.len) break;
                @memcpy(v.name_buf[n..][0..len], b[0..len]);
                n += len;
            }
            v.name_len = n;
            v.warp = desc.Flags & api.DXGI_ADAPTER_FLAG_SOFTWARE != 0;
            // WARP and the Basic Render Driver of a machine with no GPU have the vendor ID of Microsoft.
            v.software = v.warp or desc.VendorId == 0x1414;
        }
        return @ptrCast(dev.?);
    }

    fn createQueue(v: *D3D12) !void {
        const qd: api.COMMAND_QUEUE_DESC = .{};
        var q: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_command_queue, .{ &qd, &api.IID_ID3D12CommandQueue, &q }));
        v.queue = @ptrCast(q.?);
        errdefer api.release(v.queue);
        var a: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_command_allocator, .{ api.COMMAND_LIST_TYPE_DIRECT, &api.IID_ID3D12CommandAllocator, &a }));
        v.allocator = @ptrCast(a.?);
        errdefer api.release(v.allocator);
        var l: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_command_list, .{ @as(u32, 0), api.COMMAND_LIST_TYPE_DIRECT, v.allocator, @as(?*anyopaque, null), &api.IID_ID3D12GraphicsCommandList, &l }));
        v.list = @ptrCast(l.?);
        errdefer api.release(v.list);
        try check(call(api.HRESULT, v.list, slot.list_close, .{}));
        var f: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_fence, .{ @as(u64, 0), @as(u32, 0), &api.IID_ID3D12Fence, &f }));
        v.fence = @ptrCast(f.?);
        errdefer api.release(v.fence);
        v.event = api.CreateEventW(null, 0, 0, null) orelse return error.NoEvent;
    }

    fn releaseQueue(v: *D3D12) void {
        _ = api.CloseHandle(v.event);
        api.release(v.fence);
        api.release(v.list);
        api.release(v.allocator);
        api.release(v.queue);
    }

    fn compile(v: *D3D12, source: []const u8, name: [*:0]const u8, entry: [*:0]const u8, profile: [*:0]const u8) !*api.Blob {
        var code: ?*api.Blob = null;
        var errors: ?*api.Blob = null;
        const hr = v.lib.D3DCompile(source.ptr, source.len, name, null, null, entry, profile, api.D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &code, &errors);
        if (errors) |e| {
            const p: [*]const u8 = @ptrCast(call(*anyopaque, e, slot.blob_pointer, .{}));
            const n = call(usize, e, slot.blob_size, .{});
            if (hr < 0) host.writeStderr(p[0..n]);
            api.release(e);
        }
        try check(hr);
        return code.?;
    }

    fn bytecode(b: *api.Blob) api.SHADER_BYTECODE {
        return .{ .pShaderBytecode = call(*anyopaque, b, slot.blob_pointer, .{}), .BytecodeLength = call(usize, b, slot.blob_size, .{}) };
    }

    fn createPipeline(v: *D3D12) !void {
        const params = [_]api.ROOT_PARAMETER{
            .{ .ParameterType = api.ROOT_PARAMETER_TYPE_32BIT_CONSTANTS, .u = .{ .Constants = .{ .ShaderRegister = 0, .Num32BitValues = 5 } } },
            .{ .ParameterType = api.ROOT_PARAMETER_TYPE_SRV, .u = .{ .Descriptor = .{ .ShaderRegister = 0 } } },
            .{ .ParameterType = api.ROOT_PARAMETER_TYPE_SRV, .u = .{ .Descriptor = .{ .ShaderRegister = 1 } } },
            .{ .ParameterType = api.ROOT_PARAMETER_TYPE_SRV, .u = .{ .Descriptor = .{ .ShaderRegister = 2 } } },
        };
        const rs_desc: api.ROOT_SIGNATURE_DESC = .{ .NumParameters = params.len, .pParameters = &params };
        var blob: ?*api.Blob = null;
        var err_blob: ?*api.Blob = null;
        const hr = v.lib.D3D12SerializeRootSignature(&rs_desc, api.D3D_ROOT_SIGNATURE_VERSION_1, &blob, &err_blob);
        if (err_blob) |e| api.release(e);
        try check(hr);
        defer api.release(blob.?);
        var root: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_root_signature, .{
            @as(u32, 0),
            call(*anyopaque, blob.?, slot.blob_pointer, .{}),
            call(usize, blob.?, slot.blob_size, .{}),
            &api.IID_ID3D12RootSignature,
            &root,
        }));
        v.root = @ptrCast(root.?);
        errdefer api.release(v.root);

        const vs = try v.compile(shader_source, "quad.hlsl", "vs_main", "vs_5_0");
        defer api.release(vs);
        const ps = try v.compile(shader_source, "quad.hlsl", "ps_main", "ps_5_0");
        defer api.release(ps);
        var desc: api.GRAPHICS_PIPELINE_STATE_DESC = .{ .pRootSignature = v.root, .VS = bytecode(vs), .PS = bytecode(ps) };
        desc.BlendState.RenderTarget[0] = .{
            .BlendEnable = 1,
            .SrcBlend = api.BLEND_ONE,
            .DestBlend = api.BLEND_INV_SRC_ALPHA,
            .SrcBlendAlpha = api.BLEND_ONE,
            .DestBlendAlpha = api.BLEND_INV_SRC_ALPHA,
        };
        var pso: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_graphics_pipeline_state, .{ &desc, &api.IID_ID3D12PipelineState, &pso }));
        v.pipeline = @ptrCast(pso.?);
        errdefer api.release(v.pipeline);
        // The holes (Kind.hole): "destination out", each pixel keeps 1 -
        // the coverage of the hole, in the color and the alpha.
        desc.BlendState.RenderTarget[0].SrcBlend = api.BLEND_ZERO;
        desc.BlendState.RenderTarget[0].SrcBlendAlpha = api.BLEND_ZERO;
        var hole: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_graphics_pipeline_state, .{ &desc, &api.IID_ID3D12PipelineState, &hole }));
        v.pipeline_hole = @ptrCast(hole.?);
        errdefer api.release(v.pipeline_hole);
        // The meshes: the blend of the quads, with the shaders of
        // mesh.hlsl. The type of the topology is triangle for a strip and
        // for a list.
        const mvs = try v.compile(mesh_source, "mesh.hlsl", "vs_main", "vs_5_0");
        defer api.release(mvs);
        const mps = try v.compile(mesh_source, "mesh.hlsl", "ps_main", "ps_5_0");
        defer api.release(mps);
        desc.VS = bytecode(mvs);
        desc.PS = bytecode(mps);
        desc.BlendState.RenderTarget[0].SrcBlend = api.BLEND_ONE;
        desc.BlendState.RenderTarget[0].SrcBlendAlpha = api.BLEND_ONE;
        var mesh: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_graphics_pipeline_state, .{ &desc, &api.IID_ID3D12PipelineState, &mesh }));
        v.pipeline_mesh = @ptrCast(mesh.?);
        errdefer api.release(v.pipeline_mesh);
        const svs = try v.compile(mesh_still_source, "mesh_still.hlsl", "vs_main", "vs_5_0");
        defer api.release(svs);
        desc.VS = bytecode(svs);
        var still: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_graphics_pipeline_state, .{ &desc, &api.IID_ID3D12PipelineState, &still }));
        v.pipeline_still = @ptrCast(still.?);
        desc.BlendState.RenderTarget[0].SrcBlend = api.BLEND_ONE;
        desc.BlendState.RenderTarget[0].SrcBlendAlpha = api.BLEND_ONE;
        v.createFast(&desc);
    }

    /// Makes the cheap pipelines with the blend of DESC. A shader that does
    /// not compile leaves them all null.
    fn createFast(v: *D3D12, desc: *api.GRAPHICS_PIPELINE_STATE_DESC) void {
        const vs = v.compile(shader_source, "quad.hlsl", "vs_fast", "vs_5_0") catch return;
        defer api.release(vs);
        const names = [3][*:0]const u8{ "ps_solid", "ps_grad", "ps_ramp" };
        var made: [3]?*api.PipelineState = .{ null, null, null };
        for (names, 0..) |name, i| {
            const ps = v.compile(shader_source, "quad.hlsl", name, "ps_5_0") catch break;
            defer api.release(ps);
            desc.VS = bytecode(vs);
            desc.PS = bytecode(ps);
            var pso: ?*anyopaque = null;
            if (call(api.HRESULT, v.device, slot.device_create_graphics_pipeline_state, .{ desc, &api.IID_ID3D12PipelineState, &pso }) < 0) break;
            made[i] = @ptrCast(pso.?);
        } else {
            v.fast = made;
            return;
        }
        for (made) |m| if (m) |p| api.release(p);
    }

    fn createResource(v: *D3D12, heap: i32, desc: *const api.RESOURCE_DESC, state: u32) !*api.Resource {
        const props: api.HEAP_PROPERTIES = .{ .Type = heap };
        var res: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_committed_resource, .{ &props, @as(u32, 0), desc, state, @as(?*anyopaque, null), &api.IID_ID3D12Resource, &res }));
        return @ptrCast(res.?);
    }

    /// Makes a buffer in an upload or a readback heap, mapped until it is destroyed.
    fn createBuffer(v: *D3D12, b: *Buffer, size: usize, heap: i32) !void {
        const desc: api.RESOURCE_DESC = .{ .Dimension = api.RESOURCE_DIMENSION_BUFFER, .Width = size, .Layout = api.TEXTURE_LAYOUT_ROW_MAJOR };
        const state = if (heap == api.HEAP_TYPE_READBACK) api.RESOURCE_STATE_COPY_DEST else api.RESOURCE_STATE_GENERIC_READ;
        const res = try v.createResource(heap, &desc, state);
        errdefer api.release(res);
        var p: ?*anyopaque = null;
        const none: api.RANGE = .{};
        try check(call(api.HRESULT, res, slot.resource_map, .{ @as(u32, 0), if (heap == api.HEAP_TYPE_READBACK) @as(?*const api.RANGE, null) else &none, &p }));
        b.* = .{ .res = res, .mapped = @ptrCast(p.?), .size = size };
    }

    fn destroyBuffer(_: *D3D12, b: *Buffer) void {
        if (b.res) |r| {
            _ = call(void, r, slot.resource_unmap, .{ @as(u32, 0), @as(?*const api.RANGE, null) });
            api.release(r);
        }
        b.* = .{};
    }

    fn gpuAddress(b: *const Buffer) u64 {
        return call(u64, b.res.?, slot.resource_gpu_address, .{});
    }

    /// Makes an offscreen target with its own render target view.
    pub fn createOffscreen(v: *D3D12, width: u32, height: u32) !*Target {
        const desc: api.RESOURCE_DESC = .{
            .Dimension = api.RESOURCE_DIMENSION_TEXTURE2D,
            .Width = width,
            .Height = height,
            .Format = api.DXGI_FORMAT_R8G8B8A8_UNORM,
            .Flags = api.RESOURCE_FLAG_ALLOW_RENDER_TARGET,
        };
        const tex = try v.createResource(api.HEAP_TYPE_DEFAULT, &desc, api.RESOURCE_STATE_COPY_SOURCE);
        errdefer api.release(tex);
        const hd: api.DESCRIPTOR_HEAP_DESC = .{ .Type = api.DESCRIPTOR_HEAP_TYPE_RTV, .NumDescriptors = 1 };
        var heap: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_descriptor_heap, .{ &hd, &api.IID_ID3D12DescriptorHeap, &heap }));
        errdefer api.release(heap.?);
        var rtv: api.CPU_DESCRIPTOR_HANDLE = undefined;
        _ = call(*api.CPU_DESCRIPTOR_HANDLE, heap.?, slot.heap_cpu_start, .{&rtv});
        call(void, v.device, slot.device_create_render_target_view, .{ tex, @as(?*const anyopaque, null), rtv });
        const t = try v.gpa.create(Target);
        t.* = .{ .texture = tex, .rtv_heap = @ptrCast(heap.?), .rtv = rtv, .width = width, .height = height };
        return t;
    }

    /// Makes a flip-model swapchain with two buffers for a window. `hwnd`
    /// is the handle of the window. With `composition`, the swapchain has
    /// premultiplied alpha and shows in the window through a visual of
    /// DirectComposition, so the backdrop of the system shows where a
    /// frame is clear; the window extends the frame of DWM into its client
    /// area, and paints its redirection bitmap with alpha 0.
    pub fn createSwapchain(v: *D3D12, hwnd: *anyopaque, width: u32, height: u32, composition: bool) !*Target {
        var sc1: ?*anyopaque = null;
        if (composition) {
            const desc: api.SWAP_CHAIN_DESC1 = .{ .Width = width, .Height = height, .Scaling = api.DXGI_SCALING_STRETCH, .AlphaMode = api.DXGI_ALPHA_MODE_PREMULTIPLIED };
            try check(call(api.HRESULT, v.factory, slot.factory_create_swapchain_for_composition, .{ @as(*anyopaque, @ptrCast(v.queue)), &desc, @as(?*anyopaque, null), &sc1 }));
        } else {
            const desc: api.SWAP_CHAIN_DESC1 = .{ .Width = width, .Height = height };
            try check(call(api.HRESULT, v.factory, slot.factory_create_swapchain_for_hwnd, .{ @as(*anyopaque, @ptrCast(v.queue)), hwnd, &desc, @as(?*const anyopaque, null), @as(?*anyopaque, null), &sc1 }));
        }
        defer api.release(sc1.?);
        var comp: ?dcomp.Comp = if (composition) try dcomp.Comp.attach(hwnd, sc1.?) else null;
        errdefer if (comp) |*c| c.deinit();
        var sc3: ?*anyopaque = null;
        try check(call(api.HRESULT, sc1.?, slot.unknown_query, .{ &api.IID_IDXGISwapChain3, &sc3 }));
        const swap: *api.SwapChain3 = @ptrCast(sc3.?);
        errdefer api.release(swap);
        // Alt+Enter is a key of the script, and ztk has no full screen mode.
        if (!composition) _ = call(api.HRESULT, v.factory, slot.factory_make_window_association, .{ hwnd, api.DXGI_MWA_NO_ALT_ENTER });
        const hd: api.DESCRIPTOR_HEAP_DESC = .{ .Type = api.DESCRIPTOR_HEAP_TYPE_RTV, .NumDescriptors = 2 };
        var heap: ?*anyopaque = null;
        try check(call(api.HRESULT, v.device, slot.device_create_descriptor_heap, .{ &hd, &api.IID_ID3D12DescriptorHeap, &heap }));
        errdefer api.release(heap.?);
        var start: api.CPU_DESCRIPTOR_HANDLE = undefined;
        _ = call(*api.CPU_DESCRIPTOR_HANDLE, heap.?, slot.heap_cpu_start, .{&start});
        const step = call(u32, v.device, slot.device_descriptor_size, .{api.DESCRIPTOR_HEAP_TYPE_RTV});
        const t = try v.gpa.create(Target);
        errdefer v.gpa.destroy(t);
        t.* = .{
            .texture = undefined,
            .rtv_heap = @ptrCast(heap.?),
            .rtv = start,
            .width = width,
            .height = height,
            .rest = api.RESOURCE_STATE_PRESENT,
            .swap = swap,
            .comp = comp,
            .rtvs = .{ start, .{ .ptr = start.ptr + step } },
        };
        try v.getBuffers(t);
        return t;
    }

    fn getBuffers(v: *D3D12, t: *Target) !void {
        for (0..2) |i| {
            var buf: ?*anyopaque = null;
            try check(call(api.HRESULT, t.swap.?, slot.swap_get_buffer, .{ @as(u32, @intCast(i)), &api.IID_ID3D12Resource, &buf }));
            t.buffers[i] = @ptrCast(buf.?);
            call(void, v.device, slot.device_create_render_target_view, .{ t.buffers[i], @as(?*const anyopaque, null), t.rtvs[i] });
        }
        t.texture = t.buffers[0];
    }

    /// Gives the swapchain of a window a new size in device pixels.
    pub fn resizeSwapchain(v: *D3D12, t: *Target, width: u32, height: u32) !void {
        v.waitIdle();
        for (t.buffers) |b| api.release(b);
        try check(call(api.HRESULT, t.swap.?, slot.swap_resize_buffers, .{ @as(u32, 0), width, height, api.DXGI_FORMAT_UNKNOWN, @as(u32, 0) }));
        t.width = width;
        t.height = height;
        try v.getBuffers(t);
    }

    /// Shows the last draw of a swapchain at the next refresh.
    pub fn present(_: *D3D12, t: *Target) !void {
        try check(call(api.HRESULT, t.swap.?, slot.swap_present, .{ @as(u32, 1), @as(u32, 0) }));
    }

    pub fn destroyTarget(v: *D3D12, t: *Target) void {
        v.waitIdle();
        if (v.target == t) v.target = null;
        if (t.swap) |sc| {
            for (t.buffers) |b| api.release(b);
            api.release(sc);
            if (t.comp) |*c| {
                var cc = c.*;
                cc.deinit();
            }
        } else api.release(t.texture);
        t.history.deinit(v.gpa);
        api.release(t.rtv_heap);
        v.gpa.destroy(t);
    }

    pub fn setTarget(v: *D3D12, t: *Target) void {
        v.target = t;
    }

    fn begin(v: *D3D12) !void {
        try check(call(api.HRESULT, v.allocator, slot.allocator_reset, .{}));
        try check(call(api.HRESULT, v.list, slot.list_reset, .{ v.allocator, v.pipeline }));
    }

    fn barrier(v: *D3D12, res: *api.Resource, before: u32, after: u32) void {
        const b: api.RESOURCE_BARRIER = .{ .Transition = .{ .pResource = res, .StateBefore = before, .StateAfter = after } };
        call(void, v.list, slot.list_barrier, .{ @as(u32, 1), &b });
    }

    fn submitAndWait(v: *D3D12) !void {
        try check(call(api.HRESULT, v.list, slot.list_close, .{}));
        const lists = [_]*api.GraphicsCommandList{v.list};
        const t0 = host.nowUs();
        call(void, v.queue, slot.queue_execute, .{ @as(u32, 1), &lists });
        const t1 = host.nowUs();
        v.waitIdle();
        v.submit_us = t1 - t0;
        v.wait_us = host.nowUs() - t1;
        try check(call(api.HRESULT, v.device, slot.device_removed_reason, .{}));
    }

    fn waitIdle(v: *D3D12) void {
        v.fence_value += 1;
        if (call(api.HRESULT, v.queue, slot.queue_signal, .{ v.fence, v.fence_value }) < 0) return;
        if (call(u64, v.fence, slot.fence_completed, .{}) >= v.fence_value) return;
        if (call(api.HRESULT, v.fence, slot.fence_set_event, .{ v.fence_value, v.event }) < 0) return;
        _ = api.WaitForSingleObject(v.event, 0xFFFFFFFF);
    }

    /// Copies the atlas page to its buffer when its generation changed.
    fn syncAtlas(v: *D3D12, atlas: *const Atlas) void {
        syncPage(&v.atlas, &v.atlas_generation, atlas.generation, atlas.page());
        syncPage(&v.images, &v.images_generation, atlas.images.generation, atlas.imagePage());
    }

    fn syncPage(buf: *Buffer, seen: *?u32, generation: u32, page: []const u8) void {
        if (seen.*) |g| if (g == generation) return;
        if (page.len > 0) @memcpy(buf.mapped.?[0..page.len], page);
        seen.* = generation;
    }

    fn extOf(v: *const D3D12, id: u32) ?*const ExtBuffer {
        for (v.exts.items) |*e| if (e.id == id) return e;
        return null;
    }

    /// Makes the buffers of the external images of `atlas` follow its
    /// images: a new image or a new size gets a new buffer with all of
    /// its pixels, a change copies only the part that changed, and the
    /// buffer of an image that the atlas no longer has goes away. Call it
    /// before each draw, after the patches of the frame. The last draw
    /// waited on its fence, so the GPU reads no buffer here.
    pub fn syncExternals(v: *D3D12, atlas: *Atlas) void {
        const ext = &atlas.ext;
        var k: usize = 0;
        while (k < v.exts.items.len) {
            const e = &v.exts.items[k];
            const keep = for (ext.images.items) |im| {
                if (im.id == e.id and im.w == e.w and im.h == e.h and im.tex == null) break true;
            } else false;
            if (keep) {
                k += 1;
            } else {
                v.destroyBuffer(&e.buf);
                _ = v.exts.swapRemove(k);
            }
        }
        for (ext.images.items, 0..) |im, i| {
            if (im.tex) |tex| {
                // No import of a texture of the program yet: it gives the pixels.
                tex.refused.store(true, .release);
                continue;
            }
            if (v.extOf(im.id)) |e| {
                if (ext.takeDirty(i)) |d| copyPart(e, im, d);
                continue;
            }
            var buf: Buffer = .{};
            v.createBuffer(&buf, @as(usize, im.w) * im.h * 4, api.HEAP_TYPE_UPLOAD) catch continue;
            v.exts.append(v.gpa, .{ .id = im.id, .w = im.w, .h = im.h, .buf = buf }) catch {
                v.destroyBuffer(&buf);
                continue;
            };
            _ = ext.takeDirty(i);
            copyPart(&v.exts.items[v.exts.items.len - 1], im, .{ 0, 0, im.w, im.h });
        }
    }

    /// Copies the part D (x0, y0, x1, y1) of an external image to its buffer.
    fn copyPart(e: *const ExtBuffer, im: external.Image, d: [4]u32) void {
        const row = @as(usize, im.w) * 4;
        const n = @as(usize, d[2] - d[0]) * 4;
        var y = d[1];
        while (y < d[3]) : (y += 1) {
            const at = @as(usize, y) * row + @as(usize, d[0]) * 4;
            @memcpy(e.buf.mapped.?[at..][0..n], im.pixels[at..][0..n]);
        }
    }

    /// Draws a scene to the current target. An offscreen target keeps what
    /// it holds (`Target.history`): a scene that differs from it in a few
    /// places keeps the texture and draws only the damage. Each box of it
    /// gets the clear color and every quad over it, with a scissor, so it
    /// has the bytes of a full draw. `damage` has the boxes of the last
    /// draw, or null when it drew all.
    pub fn draw(v: *D3D12, scene_in: *const Scene, atlas: *const Atlas) !void {
        const t = v.target orelse return error.NoTarget;
        // The shader reads no node table yet: apply the nodes on the CPU.
        // A mesh keeps its node (`meshgpu.Meshes.place`).
        const flat = try scene_in.flattenedForMeshes(v.gpa, &v.flat);
        const scene = &flat;
        // The history, which a window does not have, compares the quads
        // with their nodes applied.
        var past_quads: Scene.Flat = .{};
        defer past_quads.deinit(std.heap.page_allocator);
        const past = if (t.swap == null) try scene_in.flattened(std.heap.page_allocator, &past_quads) else flat;
        // A change of an external image changes the key too, so the next
        // draw draws all: the history of damage knows no buffer of its own.
        const key = renderer_mod.History.atlasKey(atlas.epoch(), atlas.images.generation ^ (atlas.ext.generation *% 0x9E3779B1));
        var dmg: renderer_mod.Damage = .{};
        const whole = t.swap != null or !v.shortcuts or t.history.damage(&past, key, &dmg) or
            renderer_mod.History.mostly(&dmg, t.width, t.height);
        t.history.forget();
        v.damage = if (whole) null else dmg;
        if (!whole and dmg.n == 0) {
            try t.history.remember(v.gpa, &past, key);
            return;
        }
        const fast = v.fast[0] != null;
        try v.batch.build(scene, .{ .shortcuts = v.shortcuts, .damage = if (whole) null else &dmg, .split = fast });
        const quads = v.batch.kept.items;
        const n = quads.len;
        const need = n * @sizeOf(Quad);
        if (need > v.instances.size) {
            var size = v.instances.size;
            while (size < need) size *= 2;
            v.destroyBuffer(&v.instances);
            try v.createBuffer(&v.instances, size, api.HEAP_TYPE_UPLOAD);
        }
        try v.syncMeshes(scene, quads);
        if (n > 0) @memcpy(v.instances.mapped.?[0..need], std.mem.sliceAsBytes(quads));
        v.syncAtlas(atlas);
        if (t.swap) |sc| {
            const i = call(u32, sc, slot.swap_current_index, .{});
            t.texture = t.buffers[i];
            t.rtv = t.rtvs[i];
        }
        // The boxes of the damage cut to the target, or the whole target.
        var boxes: [renderer_mod.Damage.capacity]api.RECT = undefined;
        var nb: usize = 0;
        if (whole) {
            boxes[0] = .{ .right = @intCast(t.width), .bottom = @intCast(t.height) };
            nb = 1;
        } else for (dmg.items()) |r| {
            const x0 = @max(r[0], 0);
            const y0 = @max(r[1], 0);
            const x1 = @min(r[2], @as(i32, @intCast(t.width)));
            const y1 = @min(r[3], @as(i32, @intCast(t.height)));
            if (x1 <= x0 or y1 <= y0) continue;
            boxes[nb] = .{ .left = x0, .top = y0, .right = x1, .bottom = y1 };
            nb += 1;
        }
        try v.begin();
        v.barrier(t.texture, t.rest, api.RESOURCE_STATE_RENDER_TARGET);
        call(void, v.list, slot.list_set_render_targets, .{ @as(u32, 1), &t.rtv, @as(api.BOOL, 0), @as(?*const anyopaque, null) });
        if (whole) {
            call(void, v.list, slot.list_clear_rtv, .{ t.rtv, &scene.clear, @as(u32, 0), @as(?*const anyopaque, null) });
        } else call(void, v.list, slot.list_clear_rtv, .{ t.rtv, &scene.clear, @as(u32, @intCast(nb)), @as(?*const anyopaque, &boxes) });
        if (n > 0) {
            call(void, v.list, slot.list_set_root_signature, .{v.root});
            const size = [2]f32{ @floatFromInt(t.width), @floatFromInt(t.height) };
            call(void, v.list, slot.list_set_root_constants, .{ @as(u32, 0), @as(u32, 2), &size, @as(u32, 0) });
            call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 1), gpuAddress(&v.instances) });
            call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 2), gpuAddress(&v.atlas) });
            call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 3), gpuAddress(&v.images) });
            const vp: api.VIEWPORT = .{ .Width = @floatFromInt(t.width), .Height = @floatFromInt(t.height) };
            call(void, v.list, slot.list_set_viewports, .{ @as(u32, 1), &vp });
            call(void, v.list, slot.list_set_topology, .{api.D3D_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP});
            for (boxes[0..nb]) |*box| {
                call(void, v.list, slot.list_set_scissors, .{ @as(u32, 1), box });
                v.drawRuns(quads, fast);
            }
        }
        v.barrier(t.texture, api.RESOURCE_STATE_RENDER_TARGET, t.rest);
        try v.submitAndWait();
        if (t.swap == null) try t.history.remember(v.gpa, &past, key);
    }

    /// One draw for each run of QUADS of one pipeline: a hole erases with
    /// its own blend, a mesh quad has its own triangles, and with FAST the
    /// cheap pipelines draw the quads of `Batch.pipelineOf`. The quad of
    /// an external image draws alone (`drawExt`).
    fn drawRuns(v: *D3D12, quads: []const Quad, fast: bool) void {
        var mesh_at: usize = 0;
        var start: usize = 0;
        while (start < quads.len) {
            if (quads[start].kind == @backingInt(Kind.ext)) {
                v.drawExt(start, &quads[start]);
                start += 1;
                continue;
            }
            const pso = v.psoOf(&quads[start], fast);
            var end = start + 1;
            while (end < quads.len and quads[end].kind != @backingInt(Kind.ext) and v.psoOf(&quads[end], fast) == pso) end += 1;
            if (pso == v.pipeline_mesh) {
                v.drawMeshes(v.meshes.runs.items[mesh_at..][0 .. end - start]);
                mesh_at += end - start;
                start = end;
                continue;
            }
            call(void, v.list, slot.list_set_pipeline_state, .{pso});
            const base: u32 = @intCast(start);
            call(void, v.list, slot.list_set_root_constants, .{ @as(u32, 0), @as(u32, 1), &base, @as(u32, 2) });
            call(void, v.list, slot.list_draw_instanced, .{ @as(u32, 4), @as(u32, @intCast(end - start)), @as(u32, 0), @as(u32, 0) });
            start = end;
        }
    }

    /// Draws the quad of an external image, at index AT of the quads,
    /// with the main pipeline, the buffer of the image at t2 in place of
    /// the image page, and the size of the image in the root constants.
    /// An image with no buffer gives no draw.
    fn drawExt(v: *D3D12, at: usize, q: *const Quad) void {
        const e = v.extOf(q.mesh[0]) orelse return;
        call(void, v.list, slot.list_set_pipeline_state, .{v.pipeline});
        const consts = [3]u32{ @intCast(at), e.w, e.h };
        call(void, v.list, slot.list_set_root_constants, .{ @as(u32, 0), @as(u32, 3), &consts, @as(u32, 2) });
        call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 3), gpuAddress(&e.buf) });
        call(void, v.list, slot.list_draw_instanced, .{ @as(u32, 4), @as(u32, 1), @as(u32, 0), @as(u32, 0) });
        call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 3), gpuAddress(&v.images) });
    }

    fn psoOf(v: *const D3D12, q: *const Quad, fast: bool) *api.PipelineState {
        if (q.kind == @backingInt(Kind.hole)) return v.pipeline_hole;
        if (q.kind == @backingInt(Kind.mesh)) return v.pipeline_mesh;
        if (!fast) return v.pipeline;
        const k = batch_mod.Batch.pipelineOf(q);
        return if (k == 0) v.pipeline else v.fast[k - 1].?;
    }

    /// Makes the vertices of the mesh quads of QUADS, the kept quads of
    /// `scene`, and copies the new ones to their buffer. The quads of the
    /// meshes that stay get their node applied.
    fn syncMeshes(v: *D3D12, scene: *const Scene, quads: []Quad) !void {
        while (true) {
            const cap = v.still_buf.size / @sizeOf(meshgpu.Still.Vert);
            const buf: []meshgpu.Still.Vert = if (v.still_buf.mapped) |p| @as([*]meshgpu.Still.Vert, @ptrCast(@alignCast(p)))[0..cap] else &.{};
            v.meshes.build(v.gpa, scene, quads, buf) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Full => {
                    if (v.meshes.grow(v.still_buf.size)) |size| {
                        v.destroyBuffer(&v.still_buf);
                        v.createBuffer(&v.still_buf, size, api.HEAP_TYPE_UPLOAD) catch {
                            v.meshes.off = true;
                        };
                    }
                    continue;
                },
            };
            break;
        }
        v.meshes.place(scene, quads);
        const need = v.meshes.verts.items.len * @sizeOf(meshgpu.Vert);
        if (need > v.mesh.size) {
            var size = v.mesh.size;
            while (size < need) size *= 2;
            v.destroyBuffer(&v.mesh);
            try v.createBuffer(&v.mesh, size, api.HEAP_TYPE_UPLOAD);
        }
        if (need > 0) @memcpy(v.mesh.mapped.?[0..need], std.mem.sliceAsBytes(v.meshes.verts.items));
    }

    /// Draws the triangles of the mesh quads of RUNS, then sets the state
    /// of the quads again.
    fn drawMeshes(v: *D3D12, runs: []const meshgpu.Meshes.Run) void {
        call(void, v.list, slot.list_set_topology, .{api.D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST});
        // The vertices at t0, and the quads at t1 in place of the atlas:
        // a mesh with a paint and one that stays read their quad.
        call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 2), gpuAddress(&v.instances) });
        var set: ?bool = null;
        for (runs) |run| {
            if (run.count == 0) continue;
            if (set != run.still) {
                set = run.still;
                call(void, v.list, slot.list_set_pipeline_state, .{if (run.still) v.pipeline_still else v.pipeline_mesh});
                call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 1), gpuAddress(if (run.still) &v.still_buf else &v.mesh) });
            }
            const consts = [2]u32{ run.first, run.quad };
            call(void, v.list, slot.list_set_root_constants, .{ @as(u32, 0), @as(u32, 2), &consts, @as(u32, 2) });
            call(void, v.list, slot.list_draw_instanced, .{ run.count, @as(u32, 1), @as(u32, 0), @as(u32, 0) });
        }
        call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 1), gpuAddress(&v.instances) });
        call(void, v.list, slot.list_set_root_srv, .{ @as(u32, 2), gpuAddress(&v.atlas) });
        call(void, v.list, slot.list_set_topology, .{api.D3D_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP});
        call(void, v.list, slot.list_set_pipeline_state, .{v.pipeline});
    }

    /// Copies the pixels of an offscreen target to an image of the same size.
    pub fn readPixels(v: *D3D12, t: *Target, out: *Image) !void {
        const row: u32 = t.width * 4;
        const pitch: u32 = std.mem.alignForward(u32, row, 256);
        const bytes: usize = @as(usize, pitch) * t.height;
        if (v.readback.size < bytes) {
            v.destroyBuffer(&v.readback);
            try v.createBuffer(&v.readback, bytes, api.HEAP_TYPE_READBACK);
        }
        try v.begin();
        const dst: api.TEXTURE_COPY_LOCATION = .{ .pResource = v.readback.res.?, .Type = api.TEXTURE_COPY_TYPE_PLACED_FOOTPRINT, .u = .{ .PlacedFootprint = .{ .Footprint = .{
            .Format = api.DXGI_FORMAT_R8G8B8A8_UNORM,
            .Width = t.width,
            .Height = t.height,
            .RowPitch = pitch,
        } } } };
        const src: api.TEXTURE_COPY_LOCATION = .{ .pResource = t.texture, .Type = api.TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, .u = .{ .SubresourceIndex = 0 } };
        call(void, v.list, slot.list_copy_texture_region, .{ &dst, @as(u32, 0), @as(u32, 0), @as(u32, 0), &src, @as(?*const anyopaque, null) });
        try v.submitAndWait();
        const base = v.readback.mapped.?;
        for (0..t.height) |y| @memcpy(out.pixels[y * row ..][0..row], base[y * pitch ..][0..row]);
        out.width = t.width;
        out.height = t.height;
    }

    // ---- The Renderer interface ----

    fn rDeinit(ptr: *anyopaque) void {
        const v: *D3D12 = @ptrCast(@alignCast(ptr));
        v.deinit();
    }

    fn rDraw(ptr: *anyopaque, scene: *const Scene, atlas: *const Atlas) anyerror!void {
        const v: *D3D12 = @ptrCast(@alignCast(ptr));
        return v.draw(scene, atlas);
    }

    const vtable: renderer_mod.Renderer.VTable = .{ .deinit = rDeinit, .draw = rDraw };

    pub fn renderer(v: *D3D12) renderer_mod.Renderer {
        return .{ .ptr = v, .vtable = &vtable };
    }
};
