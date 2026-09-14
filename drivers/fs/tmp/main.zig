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

    pub fn read(file: *File, buf: []u8) !usize {
        _ = file;
        @memset(buf, '#');
        return buf.len;
    }

    pub fn write(file: *File, buf: []const u8) !usize {
        _ = file;
        return buf.len;
    }
};

const Server = fs.Server(File, Dir);

export fn main() void {
    var dir: Dir = .{};

    var buf: [1024]u8 = undefined;
    var allocator = std.heap.FixedBufferAllocator.init(&buf);

    var server = Server.init(allocator.allocator(), @ptrFromInt(0x100000), 0x10000);
    _ = server.addDir(&dir) catch unreachable;
    server.run();
}
