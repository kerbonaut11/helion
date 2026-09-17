const builtin = @import("builtin");
const std = @import("std");

pub const arch = switch (builtin.cpu.arch) {
    .riscv64 => @import("riscv.zig"),
    else => struct {},
};

pub const initrd = @import("initrd.zig");
pub const debug = @import("debug.zig");
pub const syscall = @import("syscall.zig");
pub const Thread = @import("Thread.zig");
pub const mem = @import("mem.zig");
pub const ipc = @import("ipc.zig");
pub const driver = @import("driver.zig");
pub const fs = @import("fs.zig");
pub const heap = @import("heap.zig");
pub const HandleList = @import("HandleList.zig").HandleList;
