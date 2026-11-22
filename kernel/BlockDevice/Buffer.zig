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
    const block_bytes = try buffer.getBlockData(write, buffer.partition.bytesToBlockRoundDown(offset));
    return block_bytes[(offset % buffer.partition.blockSize())..][0..len];
}

pub fn getBlockData(buffer: *Buffer, write: bool, idx: usize) ![]u8 {
    const block = try buffer.getBlock(write, idx);
    return mem.physToPtr([*]u8, block)[0..buffer.partition.blockSize()];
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

const DataIterator = struct {
    buffer: *Buffer,
    data_left: []u8,
    current_offset: usize,
    write: bool,

    fn next(iter: *DataIterator) !?struct{data: []u8, bufferd: []u8} {
        if (iter.data_left.len == 0) return null;

        var block_data = try iter.buffer.getBlockData(iter.write, iter.buffer.partition.bytesToBlockRoundDown(iter.current_offset));
        block_data = block_data[iter.current_offset % iter.buffer.partition.blockSize()..];
        block_data = block_data[0..@min(iter.data_left.len, block_data.len)];

        const old_data = iter.data_left;
        iter.current_offset += block_data.len;
        iter.data_left = iter.data_left[block_data.len..];

        return .{.data = old_data, .bufferd = block_data};
    }
};

fn dataIter(buffer: *Buffer, data: anytype, offset: usize, write: bool) DataIterator {
    return .{
        .buffer = buffer,
        .data_left = switch (@TypeOf(data)) {
            []u8 => data,
            []const u8 => @constCast(data),
            usize => @as([*]u8, undefined)[0..data], // fake slice
            else => @compileError("data must be slice or length"),
        },
        .current_offset = offset,
        .write = write
    };
}


pub fn eql(buffer: *Buffer, offset: usize, len: usize, expected: []const u8) !bool {
    if (expected.len != len) return false;

    var iter = buffer.dataIter(expected, offset, false);

    while (try iter.next()) |part| {
        if (!std.mem.eql(u8, part.data, part.bufferd)) return false;
    }

    return true;
}

pub fn hash(buffer: *Buffer, comptime Hasher: type, offset: usize, len: usize) !@TypeOf(Hasher.final(undefined)) {
    var iter = buffer.dataIter(len, offset, false);
    var hasher = Hasher.init();

    while (try iter.next()) |part| {
        hasher.hash(part.bufferd);
    }

    return hasher.final();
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
