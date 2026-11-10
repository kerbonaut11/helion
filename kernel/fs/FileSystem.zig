const kernel = @import("kernel");
const std = @import("std");
const Partition = kernel.BlockDevice.Partition;
const FileSystem = kernel.fs.FileSystem;

name: []const u8,

pub fn upcast(base: *FileSystem, comptime T: type) *T {
    return @fieldParentPtr("interface", base);
}
