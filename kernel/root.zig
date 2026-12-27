const std = @import("std");

pub const panic = std.debug.FullPanic(debug.panicFn);
pub const std_options: std.Options = .{
    .logFn = debug.logFn,
};

pub const arch: enum{riscv} = switch (@import("builtin").cpu.arch) {
    .riscv64 => .riscv,
    else => unreachable,
};
pub const riscv = @import("riscv.zig");
pub const io = @import("io.zig");
pub const fs = @import("fs.zig");
pub const mem = @import("mem.zig");
pub const debug = @import("debug.zig");
pub const sync = @import("sync.zig");
pub const video = @import("video.zig");
pub const device_tree = @import("device_tree.zig");
pub const trap = @import("trap.zig");
pub const Thread = @import("Thread.zig");
pub const Stream = @import("Stream.zig");
pub const Channel = @import("Channel.zig");
pub const BlockDevice = @import("BlockDevice.zig");
pub const syscall = @import("syscall.zig");
pub const Cpu = @import("Cpu.zig");
pub const Elf = @import("util/Elf.zig");
pub const RefCount = @import("util/RefCount.zig");
pub const AVLTree = @import("util/avl_tree.zig").AVLTree;
pub const Node = @import("Node.zig");
pub const Handle = @import("handle.zig").Handle;
pub fn Queue(comptime T: type) type {
    return std.PriorityQueue(T, void, struct{
        fn f(_: void, _: T, _: T) std.math.Order {return std.math.Order.eq;}
    }.f);
}

pub const gpa = mem.gpa;

comptime {
    _ = @import("entry.zig");
}
