const std = @import("helion");
const fs = std.fs;
const Handle = std.fs.Handle;
const File = std.fs.File;
const Dir = @This();

handle: Handle,

pub fn openFile(dir: Dir, path: []const u8, options: fs.OpenOptions) !File {
    var fixed_options = options;
    fixed_options.type = .file;

    const handle = try dir.handle.open(path, fixed_options);
    return .{.handle = handle};
}

pub fn createFile(dir: Dir, path: []const u8, options: fs.OpenOptions) !File {
    var fixed_options = options;
    fixed_options.type = .file;
    fixed_options.create = true;

    const handle = try dir.handle.open(path, fixed_options);
    return .{.handle = handle};
}

/// root file of fs per driver always id 0
pub fn driverRoot(thread: std.Thread) Dir {
    return .{.handle = .{
        .driver_thread = thread,
        .id = @enumFromInt(0)
    }};
}

pub var cwd: Dir = undefined;
