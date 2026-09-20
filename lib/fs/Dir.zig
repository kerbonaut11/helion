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
