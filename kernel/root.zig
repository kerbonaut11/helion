const std = @import("std");

pub const panic = std.debug.FullPanic(debug.panicFn);
pub const std_options: std.Options = .{
    .logFn = debug.logFn,
};

pub const arch: enum{riscv} = switch (@import("builtin").cpu.arch) {
    .riscv64 => .riscv,
    else => unreachable,
};
pub const riscv = @import("riscv/root.zig");
pub const mem = @import("mem/root.zig");
pub const debug = @import("debug.zig");
pub const sync = @import("sync.zig");
pub const dtb = @import("dtb.zig");
pub const fs = @import("fs/root.zig");
pub const Thread = @import("thread/Thread.zig");
pub const RefCount = @import("RefCount.zig");
pub const syscall = @import("syscall.zig");
pub const Cpu = @import("Cpu.zig");
pub const AVLTree = @import("AVLTree.zig").AVLTree;
pub const HandleList = @import("HandleList.zig").HandleList;

pub const gpa = mem.gpa;

comptime {
    _ = @import("entry.zig");
}
