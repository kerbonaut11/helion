const std = @import("std");
pub const Request  = @import("BlockDevice/Request.zig");
pub const Virtio = @import("driver/blk/virtio/Device.zig");

const BlockDevice = @This();

pub const SubmitError = error {WouldBlock};

const VTable = struct {
    submit_request: *const fn (*BlockDevice, *Request) SubmitError!void,
};

name: []const u8,
block_size_log2: std.math.Log2Int(usize),
vtable: *const VTable,
 
pub fn submit(block_device: *BlockDevice, request: *Request) void {
    while (true) {
        block_device.submitNonBlocking(request) catch continue;
        return;
    }
}

pub fn submitNonBlocking(block_device: *BlockDevice, request: *Request) SubmitError!void {
    try block_device.vtable.submit_request(block_device, request);
}

pub fn upcast(base: *BlockDevice, comptime T: type) *T {
    return @fieldParentPtr("blk", base);
}

pub inline fn addrToLBA(block_device: *BlockDevice, addr: usize) usize {
    return @shrExact(addr, block_device.block_size_log2);
}

pub inline fn blockSize(block_device: *BlockDevice) usize {
    return @as(usize, 1) << block_device.block_size_log2;
}

pub fn add(block_device: *BlockDevice) !void {
    _ = block_device;
}
