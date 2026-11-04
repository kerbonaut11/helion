const kernel = @import("kernel");
const Partition = kernel.BlockDevice.Partition;
const FileSystem = kernel.fs.FileSystem;

name: []const u8,
partition: *Partition,

pub fn upcast(base: *FileSystem, comptime T: type) *T {
    return @fieldParentPtr("interface", base);
}
