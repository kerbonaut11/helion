//! Part of BlockDevice
//! Can has bigger 'logical' block size than 'physical' size of BlockDevice blocks

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const fs = kernel.fs;
const FileSystem = kernel.fs.FileSystem;
const BlockDevice = kernel.BlockDevice;
const Request = kernel.BlockDevice.Request;
const File = kernel.fs.File;
const Thread = kernel.Thread;
const Node = kernel.Node;
const Partition = @This();

name: []const u8,
block_device: *BlockDevice,
start_phys_block: u64,
block_capacity: u64,
logical_per_physical_log2: std.math.Log2Int(usize) = 0,
block_size_log2: std.math.Log2Int(usize), 

file: File,

pub fn init(block_device: *BlockDevice, name: []const u8, start_block: u64, block_capacity: u64) !*Partition {
    const partition = try gpa.create(Partition);

    partition.* = .{
        .block_device = block_device,
        .name = try gpa.dupe(u8, name),
        .start_phys_block = start_block,
        .block_capacity = block_capacity,
        .block_size_log2 = block_device.block_size_log2,
        .file = .{
            .size = block_capacity * block_device.blockSize(),
            .node = undefined,
            .cache = .init(&.{
                .read_frame = fileReadFrame,
            })
        },
    };

    partition.file.node = try Node.byPath("drive").?.addChild(partition.name, .{.file = &partition.file});

    return partition;
}

fn fileReadFrame(cache: *mem.Cache, frame: *mem.Frame) !void {
    const partiton: *Partition = @fieldParentPtr("file", File.fromCache(cache));

    try partiton.submitAndWait(.{
        .op = .read,
        .block = partiton.bytesToBlock(frame.offset * mem.page_size),
        .buffers =  &.{.{
            .addr = frame.physAddr(),
            .size = frame.byteSize(),
        }},
    });

    frame.io_lock.release();
}

pub inline fn bytesToBlock(partition: *Partition, addr: usize) u64 {
    return @shrExact(addr, partition.block_size_log2);
}

pub inline fn bytesToBlockRoundDown(partition: *Partition, addr: usize) u64 {
    return addr >> partition.block_size_log2;
}

pub inline fn bytesToBlockRoundUp(partition: *Partition, addr: usize) u64 {
    return (addr >> partition.block_size_log2) + @intFromBool(@ctz(addr) >= partition.block_size_log2);
}

pub inline fn logicalToPhysicalBlock(partition: *Partition, logical: u64) u64 {
    return logical << partition.logical_per_physical_log2;
}

pub inline fn physicalToLogicalBlock(partition: *Partition, physical: u64) u64 {
    return @shrExact(physical, partition.logical_per_physical_log2);
}

pub inline fn blockSize(partition: *Partition) usize {
    return @as(usize, 1) << partition.block_size_log2;
}

pub fn setBlockSize(partition: *Partition, size: usize) !void {
    if (!std.math.isPowerOfTwo(size) or size < partition.block_device.blockSize()) return error.BadFs;

    partition.block_size_log2 = std.math.log2_int(usize, size);
    partition.logical_per_physical_log2 = partition.block_size_log2 - partition.block_device.block_size_log2;
    partition.block_capacity >>= partition.logical_per_physical_log2;
}

pub fn defaultName(block_device: *BlockDevice, num: usize) ![]const u8 {
    return std.fmt.allocPrint(gpa, "{s}p{}", .{block_device.name, num});
}

fn adjustRequest(partition: *Partition, request: *Request) void {
    request.block = partition.logicalToPhysicalBlock(request.block);
    request.block += partition.start_phys_block;
}

pub fn submitNonBlocking(partition: *Partition, request: *Request) !void {
    partition.adjustRequest(request);
    try partition.block_device.submitNonBlocking(request);
}

pub fn submit(partition: *Partition, request: *Request) void {
    partition.adjustRequest(request);
    try partition.block_device.submit(request);
}

pub inline fn submitAndWait(partition: *Partition, request: Request) Request.Result {
    var r = request;
    partition.adjustRequest(&r);
    try partition.block_device.submitAndWait(r);
}

pub fn probeFs(partition: *Partition) void {
    tryProbeFs(partition) catch |err| {
        std.log.err("can't initialize fs for partition {s}: {}", .{partition.name, err});
    };
}

/// Check magic in first page for each FS and initialize FileSystem for matching
/// Each fs is passed first mem.page_size bytes of partition in a locked buffer
pub fn tryProbeFs(partition: *Partition) !void {
    const first_page = try mem.allocPage();

    try partition.submitAndWait(.{
        .op = .read,
        .block = 0,
        .buffers = &.{.{
            .addr = first_page,
            .size = mem.page_size,
        }},
    });

    probe: {
        if (try partition.probeFsInner(first_page, fs.tar)) break :probe;

        std.log.warn("found no fs for partition {s}{s}", .{partition.block_device.name, partition.name});
    } 
}

fn probeFsInner(partition: *Partition, first_page: mem.PhysAddr, comptime fs_impl: type) !bool {
    fs_impl.init(partition, first_page) catch |err| {
        return if (err == error.BadMagic) false else err;
    };

    return true;
}
