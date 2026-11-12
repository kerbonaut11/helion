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
    const block = try buffer.getBlock(write, buffer.partition.bytesToBlockRoundDown(offset));
    const block_bytes = mem.physToPtr([*]u8, block)[0..buffer.partition.blockSize()];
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

/// Array of bits backed by buffer
pub const BitSet = struct {
    bit_size: usize,
    /// Number of set bits per block
    pop_counts: []?usize,
    buffer: *Buffer,

    const SetElement = std.bit_set.IntegerBitSet(@bitSizeOf(usize));

    pub fn init(partition: *Partition, block: u64, bit_size: u64) !BitSet {
        const block_size = mem.divCeil(bit_size, partition.blockSize()*8);
        const pop_counts = try gpa.alloc(?usize, block_size);
        @memset(pop_counts, null);
        return .{
            .bit_size = bit_size,
            .pop_counts = pop_counts,
            .buffer = try Buffer.init(partition, block, block_size),
        };
    }

    /// Toggle first bit with val
    pub fn toggleFirst(bit_set: *BitSet, val: bool) !?usize {
        bit_set.buffer.beginAccess();
        defer bit_set.buffer.endAcces();

        const block_size = bit_set.buffer.partition.blockSize();

        for (0..bit_set.buffer.blocks.len) |block| {
            const pop_count = try bit_set.getPopCount(block);

            if ((val and pop_count == 0) or (!val and pop_count == block_size*8)) continue;

            for (try bit_set.getBlock(block), 0..) |*elem, elem_idx| {
                if (!val) elem.toggleAll();
                defer if (!val) elem.toggleAll();

                if (elem.toggleFirstSet()) |idx| return elem_idx*@bitSizeOf(SetElement) + idx;
            }
        } 

        return null;
    }

    fn getPopCount(bit_set: *BitSet, block: usize) !usize {
            if (bit_set.pop_counts[block]) |x| return x;

            const data = try bit_set.getBlock(block);

            var sum: usize = 0;
            for (data) |elem| sum += elem.count();

            bit_set.pop_counts[block] = sum;
            return sum;
    }

    fn getBlock(bit_set: *BitSet, block: usize) ![]SetElement {
        const block_size = bit_set.buffer.partition.blockSize();
        return bit_set.buffer.getSlice([]SetElement, block * block_size, block_size / @sizeOf(SetElement));
    }
};
