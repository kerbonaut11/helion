const std = @import("std");
const helion = @import("helion");
const fs = helion.fs;

pub const std_options: std.Options = .{
    .logFn = helion.debug.logFn,
};
pub const panic = helion.debug.default_panic;
pub const driver_name = "tmpfs";
const elf = @import("load_elf.zig");

pub fn main() !void {
    while (true) {}
}
