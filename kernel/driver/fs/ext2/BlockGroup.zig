const std = @import("std");
const kernel = @import("kernel");
const FileSystem = kernel.fs.ext2.FileSystem;
const Buffer = kernel.BlockDevice.Buffer;
const BlockGroup = @This();

pub const Desc = extern struct {
    block_bitmap_block: u32,
    inode_bitmap_block: u32,
    inode_table_block: u32,
    free_blocks: u16,
    free_inodes: u16,
    directories: u16,
    pad: [32-18]u8,
};

idx: usize,
desc: *Desc,

pub fn init(file_system: *FileSystem, idx: usize) !BlockGroup {
    const desc = try file_system.block_group_desc_buffer.getPtr(*Desc, @sizeOf(Desc)*idx);

    return .{.idx = idx, .desc = desc};
}
