const kernel = @import("kernel");
const std = @import("std");
const Partition = kernel.BlockDevice.Partition;
const FileSystem = kernel.fs.FileSystem;

name: []const u8,
partition: *Partition,
blocks_per_fs_block_log2: std.math.Log2Int(usize),
block_size_log2: std.math.Log2Int(usize),

pub fn init(partition: *Partition, name: []const u8, block_size: usize) !FileSystem {
    if (!std.math.isPowerOfTwo(block_size) or block_size < partition.blockSize()) return error.BadFs;

    return .{
        .name = name,
        .partition = partition,
        .block_size_log2 = std.math.log2_int(usize, block_size),
        .blocks_per_fs_block_log2 = std.math.log2_int(usize, block_size) - partition.block_device.block_size_log2,
    };
}

pub fn fsBlockToBlock(file_system: *FileSystem, block: usize) usize {
    return block << file_system.blocks_per_fs_block_log2;
}


pub fn upcast(base: *FileSystem, comptime T: type) *T {
    return @fieldParentPtr("interface", base);
}
