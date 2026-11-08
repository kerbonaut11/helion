const std = @import("std");
const kernel = @import("kernel");
const gpa = kernel.gpa;
const mem = kernel.mem;
const fs = kernel.fs;
const BlockDevice = kernel.BlockDevice;
const Partition = kernel.BlockDevice.Partition;
const FileSystem = @This();

const SuperBlock = extern struct {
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
    pad: [1024-83]u8,

    fn blockGroups(super_block: *const SuperBlock) !usize {
        const by_blocks = std.math.divCeil(u32, super_block.total_blocks, super_block.blocks_per_block_group) catch return error.BadFs;
        const by_inodes = std.math.divCeil(u32, super_block.total_inodes, super_block.inodes_per_block_group) catch return error.BadFs;
        return @max(by_blocks, by_inodes);
    }
};

comptime {
    std.debug.assert(@offsetOf(SuperBlock, "reserve_group") == 82);
}

interface: fs.FileSystem,
super_block: *SuperBlock,
super_block_buffer: *BlockDevice.Buffer,

pub fn init(partition: *Partition, first_page: *BlockDevice.Buffer) !*fs.FileSystem {
    const super_block = try first_page.getPtr(*SuperBlock, SuperBlock.offset);

    if (super_block.magic != SuperBlock.magic_val) return error.BadMagic;

    const file_system = try gpa.create(FileSystem);
    file_system.* = .{
        .interface = try .init(partition, "ext2", @as(usize, 1024) << @truncate(super_block.extra_block_size)),
        .super_block = super_block,
        .super_block_buffer = first_page,
    };

    std.log.debug("{}", .{super_block});

    return &file_system.interface;
}
