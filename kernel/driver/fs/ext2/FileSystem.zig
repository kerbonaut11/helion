const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const fs = kernel.fs;
const BlockDevice = kernel.BlockDevice;
const Buffer = kernel.BlockDevice.Buffer;
const Partition = kernel.BlockDevice.Partition;
const BlockGroup = kernel.fs.ext2.BlockGroup;
const Inode = kernel.fs.ext2.Inode;
const FileSystem = @This();

pub const SuperBlock = extern struct {
    /// offset from start of partition
    pub const offset = 1024;
    pub const magic_val = 0xef53;

    total_inodes: u32,
    total_blocks: u32,
    blocks_reserved_for_super: u32,
    free_blocks: u32,
    free_inodes: u32,
    super_block_block: u32,
    extra_block_size: u32,
    extra_fragment_size: u32,
    blocks_per_block_group: u32,
    fragments_per_block_group: u32,
    inodes_per_block_group: u32,
    last_mount_time: i32,
    last_write_time: i32,
    mounts_since_last_check: u16,
    mounts_until_check: u16,
    magic: u16,
    state: enum(u16) {clean = 1, errors, _},
    error_action: enum(u16) {ignore = 1, remount, panic, _},
    minor_version: u16,
    last_check_time: i32,
    check_interval: i32,
    os: u32,
    major_version: u32,
    reserve_user: u16,
    reserve_group: u16,

    first_non_reserved_inode: u32,
    inode_size: u16,
    super_block_block_group: u16,
    optional_features: packed struct(u16) {_pad: u16},
    required_features: packed struct(u16) {
        compression: bool,
        dir_entry_type_field: bool,
        journal_replay_needed: bool,
        journal: bool,
        _pad: u12,
    },


    fn blockGroups(super_block: *const SuperBlock) !usize {
        const by_blocks = std.math.divCeil(u32, super_block.total_blocks, super_block.blocks_per_block_group) catch return error.BadFs;
        const by_inodes = std.math.divCeil(u32, super_block.total_inodes, super_block.inodes_per_block_group) catch return error.BadFs;
        return @max(by_blocks, by_inodes);
    }

    fn blockSize(super_block: *const SuperBlock) usize {
        return @as(usize, 1024) << @truncate(super_block.extra_block_size);
    }

    pub fn inodeSize(super_block: *const SuperBlock) usize {
        return if (super_block.major_version == 0) 128 else super_block.inode_size;
    }
};

comptime {
    std.debug.assert(@offsetOf(SuperBlock, "reserve_group") == 82);
}

interface: fs.FileSystem,

partition: *Partition,

super_block: *SuperBlock,
/// Permanently locked
super_block_buffer: *Buffer,

block_groups: []BlockGroup,
/// Permanently locked
block_group_desc_buffer: *Buffer,

pub fn init(partition: *Partition, first_page: usize) !*fs.FileSystem {
    const super_block = mem.physToPtr(*const SuperBlock, first_page + SuperBlock.offset);

    if (super_block.magic != SuperBlock.magic_val) return error.BadMagic;
    try partition.setBlockSize(super_block.blockSize());

    const super_block_buffer = try Buffer.init(partition, 0, 2);
    super_block_buffer.beginAccess();
    const super_block_buffered = try super_block_buffer.getPtr(*SuperBlock, SuperBlock.offset);

    const block_group_desc_buffer = try Buffer.init(partition, 2, 1);
    block_group_desc_buffer.beginAccess();

    const file_system = try gpa.create(FileSystem);
    file_system.* = .{
        .interface = .{
            .name = "ext2",
        },
        .partition = partition,
        .super_block = super_block_buffered,
        .super_block_buffer = super_block_buffer,
        .block_group_desc_buffer = block_group_desc_buffer,
        .block_groups = &.{},
    };

    file_system.block_groups = try gpa.alloc(BlockGroup, try file_system.super_block.blockGroups());
    for (file_system.block_groups, 0..) |*block_group, i| {
        block_group.* = try .init(file_system, i);
    }

    file_system.printInfo();

    return &file_system.interface;
}


pub fn printInfo(file_system: *FileSystem) void {
    var free_inodes: usize = 0;
    var free_blocks: usize = 0;

    for (file_system.block_groups) |block_group| {
        free_inodes += block_group.desc.free_inodes;
        free_blocks += block_group.desc.free_blocks;
    }

    const total_inodes = file_system.block_groups.len * file_system.super_block.inodes_per_block_group;
    const total_blocks = file_system.block_groups.len * file_system.super_block.blocks_per_block_group;

    std.log.info("{s}: {}/{} files, {}/{} blocks of {Bi}", .{
        file_system.partition.name,
        free_inodes, total_inodes,
        free_blocks, total_blocks,
        file_system.partition.blockSize(),
    });
} 
