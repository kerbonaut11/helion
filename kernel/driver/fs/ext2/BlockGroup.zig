const std = @import("std");
const kernel = @import("kernel");
const FileSystem = kernel.fs.ext2.FileSystem;
const Inode = kernel.fs.ext2.Inode;
const Buffer = kernel.BlockDevice.Buffer;
const BlockGroup = @This();

pub const Desc = extern struct {
    block_bit_set_block: u32,
    inode_bit_set_block: u32,
    inode_table_block: u32,
    free_blocks: u16,
    free_inodes: u16,
    directories: u16,
    pad: [32-18]u8,
};

idx: usize,
desc: *Desc,
inode_bit_set: Buffer.BitSet,
block_bit_set: Buffer.BitSet,
inode_buffer: *Buffer,

pub fn init(file_system: *FileSystem, idx: usize) !BlockGroup {
    const desc = try file_system.block_group_desc_buffer.getPtr(*Desc, @sizeOf(Desc)*idx);

    return .{
        .idx = idx,
        .desc = desc,
        .inode_bit_set = try Buffer.BitSet.init(file_system.partition, desc.inode_bit_set_block, file_system.super_block.inodes_per_block_group),
        .block_bit_set = try Buffer.BitSet.init(file_system.partition, desc.block_bit_set_block, file_system.super_block.blocks_per_block_group),
        .inode_buffer = try Buffer.init(
            file_system.partition, desc.inode_table_block,
            file_system.partition.bytesToBlockRoundUp(file_system.super_block.inodes_per_block_group * file_system.super_block.inodeSize()),
        ),
    };
}
