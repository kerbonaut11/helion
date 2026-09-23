const std = @import("helion");
const helion = @import("helion");
const fs = helion.fs;

pub const std_options: std.Options = .{
    .logFn = helion.debug.logFn,
};
pub const panic = helion.debug.default_panic;
pub const driver_name = "tmpfs";

const File = @import("File.zig");
const Dir = @import("Dir.zig");

pub const Server = fs.Server(File, Dir);

comptime {_ = std.driver;}

pub fn main() !void {
    var server = try Server.init(helion.heap.gpa);
    const root = try Dir.init(null);
    _ = try server.addDir(root);
    server.run();
}
