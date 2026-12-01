const std = @import("std");
const log = std.log.scoped(.virtio_gpu);
const kernel = @import("kernel");
const mem = kernel.mem;
const PhysAddr = kernel.mem.PhysAddr;
const virtio = kernel.io.virtio;
const Header = kernel.io.virtio.gpu.Header;
const Device = kernel.io.virtio.gpu.Device;
const Resource = @This();

id: u32,
format: Format,
width: u32,
height: u32,

pub const Format = enum(u32) {
    rgba8_unorm = 67,
    _,
};

pub fn init(device: *Device, format: Format, width: u32, height: u32) !Resource {
    const Request = extern struct {
        header: Header,
        resource: u32,
        format: Resource.Format,
        width: u32,
        height: u32,
    };

    const id = device.next_resource_id;
    device.next_resource_id += 1;

    _ = try device.submit(void, Request, .{
        .header = .{.type = .resource_create_2d},
        .resource = id,
        .format = format,
        .width = width,
        .height = height,
    });

    return .{
        .id = id,
        .format = format,
        .width = width,
        .height = height,
    };
}

/// Set host memory of this resource, modifies underlying pages
pub fn attachBacking(resource: Resource, device: *Device, byte_size: u32, pages: []PhysAddr) !void {
    const Request = extern struct {
        header: Header,
        resource: u32,
        entry_count: u32,

        const Entry = extern struct {
            addr: PhysAddr,
            len: u32,
            _pad: u32 = 0,
        };
    };
    const entries_per_page = mem.page_size / @sizeOf(Request.Entry);

    const req = device.prepareRequest(void, Request, .{
        .header = .{.type = .resource_attach_backing},
        .resource = resource.id,
        .entry_count = @intCast(pages.len),
    });

    var buffers_buf: [virtio.Queue.size]virtio.Queue.Buffer = undefined;
    var buffers = std.ArrayList(virtio.Queue.Buffer).initBuffer(&buffers_buf);

    try buffers.appendBounded(req.request_buffer);

    // store page scatterlist in framebuffer
    for (pages, 0..) |page, i| {
        const storage_page = mem.physToPtr(*volatile [entries_per_page]Request.Entry, pages[i / entries_per_page]);

        storage_page.*[i % entries_per_page] = .{
            .addr = page,
            .len = @min(mem.page_size, byte_size - i*mem.page_size),
        };
    }

    for (0..mem.divCeil(pages.len, entries_per_page)) |i| {
        try buffers.appendBounded(.{
            .phys_addr = pages[i],
            .len = @as(u32, @min(entries_per_page, pages.len - i*entries_per_page)) * @sizeOf(Request.Entry),
            .writeable = false,
        });
    }

    try buffers.appendBounded(req.response_buffer);

    try device.queue.submit(device.virtio_device, buffers.items);
    device.waitForRequest();

    try req.response_header.type.check();
}

pub fn flush(resource: Resource, device: *Device) !void {
    const Request = extern struct {
        header: Header,
        rect: virtio.gpu.Rect,
        resource: u32,
        _pad: u32 = 0,
    };
    _ = try device.submit(void, Request, .{
        .header = .{.type = .resource_flush},
        .rect = .{.width = resource.width, .height = resource.height},
        .resource = resource.id,
    });
}

pub fn transfer(resource: Resource, device: *Device) !void {
    const Request = extern struct {
        header: Header,
        rect: virtio.gpu.Rect,
        offset: u64 = 0,
        resource: u32,
        _pad: u32 = 0,
    };
    _ = try device.submit(void, Request, .{
        .header = .{.type = .transfer_to_host_2d},
        .rect = .{.width = resource.width, .height = resource.height},
        .resource = resource.id,
    });
}

