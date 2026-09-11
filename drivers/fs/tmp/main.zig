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

const File = struct {};

fn write(file: *File, buf: []const u8) !usize {
    _ = file;
    return buf.len;
}

export fn main() void {
    const Server = fs.Server(File, .{
        .write = write,
    });

    var server = Server.init(.failing, @ptrFromInt(0x100000), 0x10000);
    server.run();
}
