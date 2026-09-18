const std = @import("std");
const helion = @import("helion");
const fs = helion.fs;

pub const std_options: std.Options = .{
    .logFn = helion.debug.logFn,
};

pub const panic = helion.debug.default_panic;

export fn _start() callconv(.naked) void {
    helion.driver.entry();
}

const Dir = struct {
    x: usize = 0,

    pub fn open(dir: *Dir, path: []const u8, options: fs.OpenOptions) !Server.OpenResult {
        _ = path;
        _ = options;
        return .{.local_dir = dir};
    }
};
const File = struct {
    x: usize = 0,

    pub fn read(file: *File, _: u64, buf: []u8) !usize {
        _ = file;
        @memset(buf, '#');
        return buf.len;
    }

    pub fn write(file: *File, _: u64, buf: []const u8) !usize {
        _ = file;
        return buf.len;
    }
};

const Server = fs.Server(File, Dir);

export fn main() void {
    var dir: Dir = .{};

    var server = Server.init(helion.heap.gpa) catch unreachable;
    _ = server.addDir(&dir) catch unreachable;
    server.run();
}
