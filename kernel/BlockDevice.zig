const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const Thread = kernel.Thread;

pub const Partition  = @import("BlockDevice/Partition.zig");
pub const Request  = @import("BlockDevice/Request.zig");
pub const Buffer = @import("BlockDevice/Buffer.zig");
pub const Virtio = @import("driver/blk/virtio/Device.zig");

const BlockDevice = @This();

pub const SubmitError = error {WouldBlock};

const VTable = struct {
    submit_request: *const fn (*BlockDevice, *Request) SubmitError!void,
};

pub var list: std.ArrayList(*BlockDevice) = .empty;

name: []const u8,
block_size_log2: std.math.Log2Int(usize),
vtable: *const VTable,
partitions: []Partition = &.{},
 
pub fn submit(block_device: *BlockDevice, request: *Request) void {
    while (true) {
        block_device.submitNonBlocking(request) catch continue;
        return;
    }
}

fn logRequest(block_device: *BlockDevice, request: *Request) void {
    if (true) return;

    std.log.debug("request {} at block {} to {s}", .{request.op, request.block, block_device.name});
}

pub fn submitNonBlocking(block_device: *BlockDevice, request: *Request) SubmitError!void {
    block_device.logRequest(request);
    request.block_device = block_device;
    try block_device.vtable.submit_request(block_device, request);
}

/// Submit request and block until completion
pub inline fn submitAndWait(block_device: *BlockDevice, request: Request) Request.Result {
    var waiting = Request.Waiting.init(request);
    block_device.submit(&waiting.request);

    // avoid edge cases of completion in submitNonBlocking
    while (!waiting.done) {
        Thread.current().wait_state = .suspended;
        Thread.schedule.yield();
    }

    return waiting.result;
}

pub fn upcast(base: *BlockDevice, comptime T: type) *T {
    return @fieldParentPtr("blk", base);
}

pub inline fn bytesToBlock(block_device: *BlockDevice, addr: usize) usize {
    return @shrExact(addr, block_device.block_size_log2);
}

pub inline fn blockSize(block_device: *BlockDevice) usize {
    return @as(usize, 1) << block_device.block_size_log2;
}

pub fn add(block_device: *BlockDevice) !void {
    try list.append(gpa, block_device);
    try block_device.probePartitions();
    block_device.printInitInfo();
}

pub fn probePartitions(block_device: *BlockDevice) !void {
    var partitions = std.ArrayList(Partition).empty;

    // TODO gpt

    try initSinglePartition(block_device, &partitions);

    block_device.partitions = partitions.items;

    for (block_device.partitions) |*p| p.probeFs(); 
}

/// Fallback for no partitioning scheme 
fn initSinglePartition(block_device: *BlockDevice, partitions: *std.ArrayList(Partition)) !void {
    try partitions.append(gpa, .{
        .name = try Partition.defaultName(block_device, 0),
        .block_device = block_device,
        .start_phys_block = 0,
        .block_size_log2 = block_device.block_size_log2,
    });
}

fn printInitInfo(block_device: *BlockDevice) void {
    std.log.info("added block device {s}", .{block_device.name});

    for (block_device.partitions) |p| {
        const fs_name = if (p.file_system) |x| x.name else "raw";
        std.log.info("partition {s} {s}", .{p.name, fs_name});
    }
}
