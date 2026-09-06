const std = @import("std");
const helion = @import("helion");

pub const std_options: std.Options = .{
    .logFn = helion.debug.logFn,
};

pub const panic = helion.debug.default_panic;

export fn _start() callconv(.naked) void {
    helion.driver.entry();
}

export fn main() void {
    std.log.debug("started tmpfs driver", .{});
    while (true) {}
}
