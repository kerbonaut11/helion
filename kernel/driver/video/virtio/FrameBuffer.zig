const std = @import("std");
const log = std.log.scoped(.virtio_gpu);
const kernel = @import("kernel");
const io = kernel.io;
const trap = kernel.trap;
const irq = kernel.trap.irq;
const mem = kernel.mem;
const gpa = kernel.gpa;
const PhysAddr = kernel.mem.PhysAddr;
const virtio = kernel.io.virtio;
const debug = kernel.debug;
const Device = kernel.io.virtio.gpu.Device;
const Resource = kernel.io.virtio.gpu.Resource;
const FrameBuffer = @This();

resource: Resource,
pages: []PhysAddr,

const bpp = 4;
const format = Resource.Format.rgba8_unorm;

pub fn init(device: *Device, width: u32, height: u32) !FrameBuffer {
    const resource = try Resource.init(device, format, width, height);

    const byte_size = width*height*bpp;
    const pages = try gpa.alloc(PhysAddr, mem.divCeil(byte_size, mem.page_size));
    for (pages) |*page| page.* = try mem.allocPage();

    try resource.attachBacking(device, byte_size, pages);
    try device.setScanout(0, resource);

    const frame_buffer = FrameBuffer {
        .resource = resource,
        .pages = pages,
    };

    frame_buffer.clear();

    return frame_buffer;
}

pub fn clear(frame_buffer: FrameBuffer) void {
    for (frame_buffer.pages) |page| {
        @memset(io.getSlice(u8, page, mem.page_size), 0);
    }
}

pub fn present(frame_buffer: FrameBuffer, device: *Device) !void {
    try frame_buffer.resource.transfer(device);
    try frame_buffer.resource.flush(device);
}

