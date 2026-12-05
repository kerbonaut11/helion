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
const video = kernel.video;
const Node = kernel.Node;
const AddrSpace = kernel.mem.AddrSpace;
const VirtAddr = kernel.mem.VirtAddr;
const Device = kernel.io.virtio.gpu.Device;
const Resource = kernel.io.virtio.gpu.Resource;
const FrameBuffer = @This();

interface: video.FrameBuffer,
resource: Resource,
pages: []PhysAddr,
device: *Device,

const bpp = 4;
const format = Resource.Format.rgba8_unorm;

pub fn init(device: *Device, width: u32, height: u32) !*FrameBuffer {
    const resource = try Resource.init(device, format, width, height);

    const byte_size = width*height*bpp;
    const pages = try gpa.alloc(PhysAddr, mem.divCeil(byte_size, mem.page_size));
    for (pages) |*page| page.* = try mem.allocPage();

    try resource.attachBacking(device, byte_size, pages);
    try device.setScanout(0, resource);

    const frame_buffer = try gpa.create(FrameBuffer);
    frame_buffer.* = FrameBuffer {
        .device = device,
        .resource = resource,
        .pages = pages,
        .interface = .{
            .vtable = &.{
                .present = present,
                .map = map,
            },
            .format = .rgba8,
            .width = resource.width,
            .height = resource.height,
            .stride = resource.width * bpp,
            .node = undefined,
        },
    };
    frame_buffer.interface.node = try Node.addAbsolute("device/frame_buffer", .{.frame_buffer = &frame_buffer.interface});

    frame_buffer.clear();

    return frame_buffer;
}

pub fn clear(frame_buffer: FrameBuffer) void {
    for (frame_buffer.pages) |page| {
        @memset(io.getSlice(u8, page, mem.page_size), 0);
    }
}

pub fn present(interface: *video.FrameBuffer) !void {
    const frame_buffer = interface.upcast(FrameBuffer);
    frame_buffer.resource.transfer(frame_buffer.device) catch return error.Io;
    frame_buffer.resource.flush(frame_buffer.device) catch return error.Io;
}



pub fn map(interface: *video.FrameBuffer, addr_space: *AddrSpace) !VirtAddr {
    const frame_buffer = interface.upcast(FrameBuffer);

    return try addr_space.ioMapPages(frame_buffer.pages, true);
}
