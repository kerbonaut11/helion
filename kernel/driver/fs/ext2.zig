pub const FileSystem = @import("ext2/FileSystem.zig");
pub const BlockGroup = @import("ext2/BlockGroup.zig");
pub const Dir = @import("ext2/Dir.zig");
pub const Inode = @import("ext2/Inode.zig");

comptime {
    _ = Dir;
}
