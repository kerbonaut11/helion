//! View of block of block device that is bufferd in memory
//! Used in file system driver for metadata but not file data

const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const Page = kernel.mem.Page;
const Mutex = kernel.sync.Mutex;
const Partition = kernel.BlockDevice.Partition;
const PhysAddr = kernel.mem.PhysAddr;
const Buffer = @This();

/// Needed for all reads/writes
lock: Mutex = .{},
blocks: []Block,
block: u64,
partition: *Partition,

const Block = struct {
    addr: PhysAddr = 0,
    present: bool = false,
    dirty: bool = false,

    pub fn init() !Block {
        return .{
            .addr = try mem.allocPage(),
            .present = true,
            .dirty = false,
        };
    }
};

pub fn beginAccess(buffer: *Buffer) void {
    buffer.lock.aquire();
}

pub fn endAcces(buffer: *Buffer) void {
    buffer.lock.release();
}

pub fn init(partition: *Partition, block: u64, num_blocks: u64) !*Buffer {
    const blocks = try gpa.alloc(Block, num_blocks);
    @memset(blocks, .{});

    const buffer = try gpa.create(Buffer);
    buffer.* = .{
        .blocks = blocks,
        .block = block,
        .partition = partition,
    };

    return buffer;
}

/// Offset in bytes, wraps getBytes
pub fn getSlice(buffer: *Buffer, comptime T: type, offset: usize, n: usize) !T {
    const type_info = @typeInfo(T).pointer; 
    const bytes = try buffer.getBytes(!type_info.attrs.@"const", offset, n*@sizeOf(type_info.child));
    return @ptrCast(@alignCast(bytes));
}

/// Offset in bytes, wraps getBytes
pub fn getPtr(buffer: *Buffer, comptime T: type, offset: usize) !T {
    const type_info = @typeInfo(T).pointer; 
    const bytes = try buffer.getBytes(!type_info.attrs.@"const", offset, @sizeOf(type_info.child));
    return @ptrCast(@alignCast(bytes.ptr));
}

/// Returns bytes of single block, that is loaded if not present
pub fn getBytes(buffer: *Buffer, write: bool, offset: usize, len: usize) ![]u8 {
    const block = try buffer.getBlock(write, buffer.partition.bytesToBlock(offset));
    const block_bytes = mem.physToPtr([*]u8, block)[0..mem.page_size];
    return block_bytes[(offset % buffer.partition.blockSize())..][0..len];
}

/// Loads block into buffer if not present, sets dirty if write
pub fn getBlock(buffer: *Buffer, write: bool, idx: usize) !PhysAddr {
    const block: *Block = &buffer.blocks[idx];
    block.dirty |= write;

    if (!block.present) {
        block.* = try .init();

        try buffer.partition.submitAndWait(.{
            .op = .read,
            .buffers = &.{.{
                .addr = block.addr,
                .size = buffer.partition.blockSize(),
            }},
            .block = buffer.block + idx,
        });
    }

    return block.addr;
}

