//! Part of BlockDevice

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const fs = kernel.fs;
const FileSystem = kernel.fs.FileSystem;
const BlockDevice = kernel.BlockDevice;
const Request = kernel.BlockDevice.Request;
const Thread = kernel.Thread;
const Partition = @This();

block_device: *BlockDevice,
file_system: ?*FileSystem = null,
name: []const u8,
start_block: u64,

pub inline fn addrToBlock(partition: *Partition, addr: usize) usize {
    return partition.block_device.addrToBlock(addr);
}

pub inline fn blockSize(partition: *Partition) usize {
    return partition.block_device.blockSize();
}

pub fn defaultName(block_device: *BlockDevice, num: usize) ![]const u8 {
    return std.fmt.allocPrint(gpa, "{s}p{}", .{block_device.name, num});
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

pub fn initBuffer(partition: *Partition, block: u64, size: usize) !*BlockDevice.Buffer {
    return try .init(partition.block_device, block+partition.start_block, size);
}


pub fn probeFs(partition: *Partition) void {
    tryProbeFs(partition) catch |err| {
        std.log.err("can't initialize fs for partition {s}: {}", .{partition.name, err});
    };
}

/// Check magic in first page for each FS and initialize FileSystem for matching
/// Each fs is passed first mem.page_size bytes of partition in a locked buffer
pub fn tryProbeFs(partition: *Partition) !void {
    const first_page = try partition.initBuffer(0, mem.page_size);
    first_page.lock.aquire();
    defer first_page.lock.release();

    probe: {
        if (try partition.probeFsInner(first_page, fs.ext2.FileSystem)) break :probe;

        std.log.warn("found no fs for partition {s}{s}", .{partition.block_device.name, partition.name});
    } 
}

fn probeFsInner(partition: *Partition, first_page: *BlockDevice.Buffer, comptime Fs: type) !bool {
    partition.file_system = Fs.init(partition, first_page) catch |err| {
        return if (err == error.BadMagic) false else err;
    };

    return true;
}
