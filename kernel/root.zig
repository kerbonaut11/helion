const std = @import("std");

pub const panic = std.debug.no_panic;

pub const arch: enum{riscv} = switch (@import("builtin").cpu.arch) {
    .riscv64 => .riscv,
    else => unreachable,
};
pub const riscv = @import("riscv/root.zig");
pub const mem = @import("mem/root.zig");


comptime {
    _ = @import("entry.zig");
}
