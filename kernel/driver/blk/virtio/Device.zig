const std = @import("std");
const kernel = @import("kernel");
const io = kernel.io;
const virtio = kernel.io.virtio;
const mem = kernel.mem;
const irq = kernel.trap.irq;
const Atomic = kernel.sync.Atomic;
const gpa = kernel.gpa;
const BlockDevice = kernel.BlockDevice;
const Device = @This();
const log = std.log.scoped(.virtio_blk);

const block_size = 512;

const RequestHeader = extern struct {
    type: enum(u32) {
        read = 0,
        write = 1,
        flush = 4,
        discard = 11,
        write_zeroes = 12
    },
    _pad: u32 = 0,
    block: u64,
    status: enum(u8) {
        ok,
        io_error,
        unsupported,
        _,
    } = @enumFromInt(0xff),

    request: *BlockDevice.Request,
};

const Config = extern struct {
    block_capacity: u64, 
    size_max: u32, 
    segment_max: u32,

    geometry: extern struct {
        cylinders: u16,
        heads: u8,
        sectors: u8,
    },

    block_size: u32,

    topology: extern struct {
        physical_block_log2: u8,
        alignment_offset: u8,
        min_io_size: u16,
        optimal_io_size: u32,
    },

    writeback: bool,
    max_discard_blocks: u32,
    max_discard_segments: u32,
    discard_block_align: u32,
    max_write_zeroes_blocks: u32,
    max_write_zeroes_segments: u32,
    write_zeros_unmaps: bool,
};


const feature_read_only = 1 << 5;
const feature_flush = 1 << 9;
const feature_discard = 1 << 13;
const feature_write_zeroes = 1 << 14;
const supported_features = 
    feature_read_only |
    feature_flush |
    feature_discard | 
    feature_write_zeroes;

const num_headers = mem.page_size / @sizeOf(RequestHeader);

blk: BlockDevice,
virtio_device: virtio.Device,
config: *volatile Config,
queue: virtio.Queue,

free_headers: std.bit_set.ArrayBitSet(usize, num_headers),
headers_phys_addr: usize,
headers: *volatile [num_headers]RequestHeader,

/// index of last used buffer in used.ring
last_used_idx: u16,

var num_devices = Atomic(u32).init(0);

pub fn init(virtio_device: virtio.Device) !void {
    const config = virtio_device.config(Config);

    try virtio_device.setFeatures(0, supported_features);

    const queue = try virtio.Queue.init(gpa, virtio_device, 0);
    const headers_paddr = try mem.allocPage();

    virtio_device.startDriver();

    const device = try gpa.create(Device);
    device.* = .{
        .blk = .{
            .name = try std.fmt.allocPrint(gpa, "virtio{}", .{num_devices.fetchAdd(1, .monotonic)}),
            .block_size_log2 = std.math.log2_int(usize, config.block_size),
            .block_capacity = config.block_capacity,

            .vtable = &.{
                .submit_request = submitRequest,
            },
        },
        .virtio_device = virtio_device,
        .queue = queue,
        .config = config,
        .free_headers = .full,
        .headers_phys_addr = headers_paddr,
        .headers = io.getPtr([num_headers]RequestHeader, headers_paddr),
        .last_used_idx = 0,
    };

    try irq.addHandler(.{
        .id = device.virtio_device.irq_id,
        .data = @ptrCast(device),
        .late = &irqHandler
    });

    try BlockDevice.add(&device.blk);
}

fn submitRequest(blk: *BlockDevice, request: *BlockDevice.Request) !void {
    const device = blk.upcast(Device);

    switch (request.op) {
        .write, .read => {
            if (request.buffers.len > minBatchSize(request)) @panic("todo: split request");
            try device.submitTransfer(request);
        }
    }
}

/// Submit large request in big batches
fn minBatchSize(request: *BlockDevice.Request) u16 {
    return @min(request.buffers.len, virtio.Queue.size/2-16);
}

fn submitTransfer(device: *Device, request: *BlockDevice.Request) !void {
    const free_descriptors = device.queue.free_descriptors.count();
    if (free_descriptors < 2+request.buffers.len) return error.WouldBlock;

    const header_phys_addr = try device.allocHeader(.{
        .type = if (request.op == .write) .write else .read,
        .block = request.block,
        .request = request,
    });

    var buffers_buf: [virtio.Queue.size]virtio.Queue.Buffer = undefined;
    var buffers = std.ArrayList(virtio.Queue.Buffer).initBuffer(&buffers_buf);

    buffers.appendAssumeCapacity(.{
        .phys_addr = header_phys_addr,
        .len = @offsetOf(RequestHeader, "status"),
        .writeable = false,
    });

    var request_iter = request.iterBuffers();
    for (0..free_descriptors-2) |_| {
        const buffer = request_iter.next() orelse break;

        buffers.appendAssumeCapacity(.{
            .phys_addr = buffer.buf_addr,
            .len = @intCast(buffer.num_blocks * block_size),
            .writeable = request.op == .read,
        });
    }

    buffers.appendAssumeCapacity(.{
        .phys_addr = header_phys_addr + @offsetOf(RequestHeader, "status"),
        .len = @sizeOf(u8),
        .writeable = true,
    });

    try device.queue.submit(device.virtio_device, buffers.items);
}

/// Returns physical address of new header and set its corresponding request
fn allocHeader(device: *Device, header: RequestHeader) !mem.PhysAddr {
    const idx = device.free_headers.toggleFirstSet() orelse return error.WouldBlock;
    device.headers[idx] = header;
    return device.headers_phys_addr + idx*@sizeOf(RequestHeader);
}



fn irqHandler(data: *anyopaque) void {
    const device: *Device = @ptrCast(@alignCast(data));

    while (device.queue.receive()) |buffers| {
        device.completeRequest(device.freeHeader(buffers[0].phys_addr));
    }
}

/// Add header used by device back to free set and return it
fn freeHeader(device: *Device, phys_addr: mem.PhysAddr) RequestHeader {
    const idx = (phys_addr - device.headers_phys_addr) / @sizeOf(RequestHeader);
    device.free_headers.set(idx);
    return device.headers[idx];
}

fn completeRequest(_: *Device, header: RequestHeader) void {
    const request = header.request;

    const res = switch (header.status) {
        .ok => {},
        .io_error => error.Io,
        .unsupported, _ => blk: {
            log.warn("unexpected status {}", .{header.status});
            break :blk error.Io;
        },
    };

    request.complete(res);
}

