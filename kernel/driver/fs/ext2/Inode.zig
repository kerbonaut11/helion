const kernel = @import("kernel");
const debug = kernel.debug;
const BlockGroup = kernel.fs.ext2.BlockGroup;
const FileSystem = kernel.fs.ext2.FileSystem;
const Inode = @This();

pub const Desc = extern struct {
    const Permissions = packed struct(u16) {
        other: u3,
        group: u3,
        user: u3,
        stick_bit: bool,
        set_group_id: bool,
        set_user_id: bool,

        type: enum(u4) {
            dir = 0x4,
            file = 0x8,
            _,
        }
    };

    permissions: Permissions,
    user_id: u16,
    size_low: u32,
    last_access_time: i32,
    creation_time: i32,
    last_modification_time: i32,
    deletion_time: i32,
    group_id: u16,
    ref_count: u16,
    disk_usage: u32,
    flags: u32,
    scratch0: u32,
    direct_ptrs: [12]u32,
    singly_indirect_ptr: u32,
    doubly_indirect_ptr: u32,
    triply_indirect_ptr: u32,
    generation_num: u32,
    reserved0: u32,
    size_high: u32,
    frag_addr: u32,
    pad: [12]u8,
};

pub const null_id = 0;
pub const root_id = 2;

id: u32,

pub fn init(id: u32) Inode {
    debug.assert(id != 0);
    return .{.id = id};
}

pub fn blockGroup(inode: *const Inode, file_system: *FileSystem) *BlockGroup {
    const idx = (inode.id - 1) / file_system.super_block.inodes_per_block_group;
    return &file_system.block_groups[idx];
}

pub fn getDesc(inode: *const Inode, file_system: *FileSystem) !*Desc {
    const group_idx = (inode.id - 1) % file_system.super_block.inodes_per_block_group;
    const buffer = inode.blockGroup(file_system).inode_buffer;
    buffer.beginAccess();
    return buffer.getPtr(*Desc, file_system.super_block.inodeSize() * group_idx);
}

pub fn releaseDesc(inode: *const Inode, file_system: *FileSystem) void {
    const buffer = inode.blockGroup(file_system).inode_buffer;
    buffer.endAcces();
}
