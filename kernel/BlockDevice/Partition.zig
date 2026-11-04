//! Part of BlockDevice

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const BlockDevice = kernel.BlockDevice;
const Request = kernel.BlockDevice.Request;
const Thread = kernel.Thread;
const Partition = @This();

block_device: *BlockDevice,
name: []const u8,
start_block: u64,

pub fn defaultName(num: usize) ![]const u8 {
    return std.fmt.allocPrint(gpa, "p{}", .{num});
}

pub fn submitNonBlocking(partition: *Partition, request: *Request) !void {
    request.block += partition.start_block;
    try partition.block_device.submitNonBlocking(request);
}

pub fn submit(partition: *Partition, request: *Request) void {
    request.block += partition.start_block;
    try partition.block_device.submit(request);
}


pub inline fn submitAndWait(partition: *Partition, request: Request) Request.Result {
    var r = request;
    r.block += partition.start_block;
    try partition.block_device.submitAndWait(r);
}
