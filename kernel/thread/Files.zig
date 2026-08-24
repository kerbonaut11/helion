const std = @import("std");
const kernel = @import("kernel");
const usrlib = @import("usrlib");
const FileDesc = usrlib.FileDesc;
const RefCount = kernel.RefCount;
const gpa = kernel.gpa;
const Mutex = kernel.sync.Mutex;
const File = kernel.fs.File;
const Files = @This();

ref_count: RefCount = .{},
lock: Mutex = .{},
list: std.ArrayList(?*File) = .empty,

pub const addRef = RefCount.addRefFn(Files);
pub const releaseRef = RefCount.releaseRefFn(Files);

/// Initialize with not open files
pub fn init() !*Files {
    const alloc = try gpa.create(Files);
    alloc.* = .{.list = .empty};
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

/// Make fd refer to owned file
pub fn set(files: *Files, fd: FileDesc, file: *File) !void {
    files.lock.aquire();
    defer files.lock.release();

    const raw_fd = @intFromEnum(fd);
    if (raw_fd < 0) return error.BadFD;
    const idx: usize = @intCast(raw_fd);

    try files.list.appendNTimes(gpa, null, (idx+1) -| files.list.items.len);

    if (files.list.items[idx]) |prev| prev.releaseRef();
    files.list.items[idx] = file;
}
