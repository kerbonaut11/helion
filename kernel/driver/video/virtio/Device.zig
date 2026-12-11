const std = @import("std");
const log = std.log.scoped(.virtio_gpu);
const kernel = @import("kernel");
const Atomic = kernel.sync.Atomic;
const trap = kernel.trap;
const irq = kernel.trap.irq;
const mem = kernel.mem;
const gpa = kernel.gpa;
const PhysAddr = kernel.mem.PhysAddr;
const virtio = kernel.io.virtio;
const debug = kernel.debug;
const Header = kernel.io.virtio.gpu.Header;
const FrameBuffer = kernel.io.virtio.gpu.FrameBuffer;
const Resource = kernel.io.virtio.gpu.Resource;
const Device = @This();

virtio_device: virtio.Device,
queue: virtio.Queue,
scratch_page: PhysAddr,
next_resource_id: u32 = 1,
frame_buffer: *FrameBuffer,

pub fn init(virtio_device: virtio.Device) !void {
    try virtio_device.setFeatures(0, 0);

    const queue = try virtio.Queue.init(gpa, virtio_device, 0);

    const device = try gpa.create(Device);
    device.* = .{
        .virtio_device = virtio_device,
        .queue = queue,
        .scratch_page = try mem.allocPage(),
        .frame_buffer = undefined,
    };

    device.virtio_device.startDriver();

    try irq.addHandler(.{
        .id = device.virtio_device.irq_id,
        .data = @ptrCast(device),
        .late = &irqHandler
    });

    device.frame_buffer = try device.initFrameBuffer();
}

fn irqHandler(data: *anyopaque) void {
    const device: *Device = @ptrCast(@alignCast(data));

    _ = device.queue.receive();
}

pub fn waitForRequest(device: *Device) void {
    while (device.queue.free_descriptors.count() != device.queue.free_descriptors.capacity()) {
        trap.waitForInterrupt();
    }
}

fn PrepareRequestRet(comptime Response: type) type {
    return struct {
        response: *volatile Response,
        response_header: *volatile Header,
        request_buffer: virtio.Queue.Buffer,
        response_buffer: virtio.Queue.Buffer
    };
}

/// Prepare Request in scratch_page, returns unfinished response, request buffer and response buffer
pub fn prepareRequest(device: *Device, comptime Response: type, comptime Request: type, request: Request) PrepareRequestRet(Response)  {
    debug.assert(@sizeOf(Response) + @sizeOf(Request) < mem.page_size);

    const Buffer = extern struct {
        request: Request,
        response_header: Header,
        response: Response,
    };

    const buffer = mem.physToPtr(*volatile Buffer, device.scratch_page);
    buffer.request = request;
    buffer.response_header.type = .error_unspecified;

    return .{
        .response = &buffer.response,
        .response_header = &buffer.response_header,
        .request_buffer = .{
            .phys_addr = device.scratch_page,
            .len = @sizeOf(Request),
            .writeable = false
        },
        .response_buffer = .{
            .phys_addr = device.scratch_page + @offsetOf(Buffer, "response_header"),
            .len = @sizeOf(Header) + @sizeOf(Response),
            .writeable = true
        },
    };
}

pub fn submit(device: *Device, comptime Response: type, comptime Request: type, request: Request) !*volatile Response {
    const req = device.prepareRequest(Response, Request, request);

    try device.queue.submit(device.virtio_device, &.{
        req.request_buffer,
        req.response_buffer,
    });

    device.waitForRequest();

    try req.response_header.type.check();

    return req.response;
}

pub fn setScanout(device: *Device, scanout: u32, resource: Resource) !void {
    const Request = extern struct {
        header: Header,
        rect: virtio.gpu.Rect,
        scanout: u32,
        resource: u32,
    };
    _ = try device.submit(void, Request, .{
        .header = .{.type = .set_scanout},
        .rect = .{.width = resource.width, .height = resource.height},
        .scanout = scanout,
        .resource = resource.id,
    });
}

fn initFrameBuffer(device: *Device) !*FrameBuffer {
    const modes = try device.submit([16]virtio.gpu.Mode, Header, .{.type = .get_display_info});

    return try FrameBuffer.init(device, modes[0].rect.width, modes[0].rect.height);
}

