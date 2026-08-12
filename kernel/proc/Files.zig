const std = @import("std");
const kernel = @import("kernel");
const usrlib = @import("usrlib");
const FileDesc = usrlib.FileDesc;
const gpa = kernel.gpa;
const Mutex = kernel.sync.Mutex;
const File = kernel.fs.File;
const Files = @This();

lock: Mutex = .{},
list: std.ArrayList(?*File) = .empty,

/// Initialize with standard fds
pub fn init(stdin: *File, stdout: *File, stderr: *File) !*Files {
    var list = try std.ArrayList(?*File).initCapacity(gpa, 4);
    try list.appendSlice(gpa, &.{stdin, stdout, stderr});

    const alloc = try gpa.create(Files);
    alloc.* = .{.list = list};
    return alloc;
}

/// Return unowned refrence to file referd to by 'fd'
pub fn get(files: *Files, fd: FileDesc) !*File {
    files.lock.aquire();
    defer files.lock.release();

    const raw_fd = @intFromEnum(fd);
    if (raw_fd < 0 or raw_fd >= files.list.items.len) return error.BadFD;

    return files.list.items[@intCast(raw_fd)] orelse error.BadFD;
}
