//! View of part of block device that is bufferd in memory
//! Used in file system driver for metadata but not file data

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const Page = kernel.mem.Page;
const Mutex = kernel.sync.Mutex;
const BlockDevice = kernel.BlockDevice;
const Buffer = @This();

/// Needed for all reads/writes
lock: Mutex = .{},
parts: []Part,
block: u64,
block_device: *BlockDevice,

const Part = struct {
    page: Page.Optional = .nil,
    dirty: bool = false,
};

pub fn init(block_device: *BlockDevice, block: u64, size: usize) !*Buffer {
    const parts = try gpa.alloc(Part, mem.alignToNextPage(size)/mem.page_size);
    @memset(parts, .{});

    const buffer = try gpa.create(Buffer);
    buffer.* = .{
        .parts = parts,
        .block = block,
        .block_device = block_device,
    };

    return buffer;
}

/// Offset in bytes, wraps getBytes
pub fn getSlice(buffer: *Buffer, comptime T: type, offset: usize, n: usize) !T {
    const type_info = @typeInfo(T).pointer; 
    const bytes = try buffer.getBytes(!type_info.is_const, offset, n*@sizeOf(type_info.child));
    return @ptrCast(@alignCast(bytes));
}

/// Offset in bytes, wraps getBytes
pub fn getPtr(buffer: *Buffer, comptime T: type, offset: usize) !T {
    const type_info = @typeInfo(T).pointer; 
    const bytes = try buffer.getBytes(!type_info.is_const, offset, @sizeOf(type_info.child));
    return @ptrCast(@alignCast(bytes.ptr));
}

/// Returns bytes of single page, that is loaded if not present
pub fn getBytes(buffer: *Buffer, write: bool, offset: usize, len: usize) ![]u8 {
    const page = try buffer.getPage(write, mem.alignToPage(offset));
    const page_bytes = mem.physToPtr([*]u8, page.physAddr())[0..mem.page_size];
    return page_bytes[(offset % mem.page_size)..][0..len];
}

/// Loads page into buffer if not present, sets dirty if write
pub fn getPage(buffer: *Buffer, write: bool, idx: usize) !Page {
    const part: *Part = &buffer.parts[idx];
    part.dirty |= write;

    if (part.page.unwrap()) |page| return page;

    const page = try Page.alloc();

    try buffer.block_device.submitAndWait(.{
        .op = .read,
        .buffers = &.{.{
            .addr = page.physAddr(),
            .size = mem.page_size,
        }},
        .block = buffer.block + buffer.block_device.bytesToBlock(idx * mem.page_size),
    });

    part.page = .init(page);

    return page;
}

