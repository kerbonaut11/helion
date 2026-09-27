const builtin = @import("builtin");
const std = @import("std");

pub const arch = switch (builtin.cpu.arch) {
    .riscv64 => @import("riscv.zig"),
    else => struct {},
};

pub const zig_std = @import("std");

pub const initrd = @import("initrd.zig");
pub const debug = @import("debug.zig");
pub const syscall = @import("syscall.zig");
pub const Thread = @import("Thread.zig");
pub const mem = @import("mem.zig");
pub const ipc = @import("ipc.zig");
pub const driver = @import("driver.zig");
pub const fs = @import("fs.zig");
pub const heap = @import("heap.zig");
pub const Elf = @import("Elf.zig");
pub const HandleList = @import("HandleList.zig").HandleList;
pub const log = zig_std.log;
pub const Options = zig_std.Options;
pub const fmt = zig_std.fmt;
pub const math = zig_std.math;
pub const meta = zig_std.meta;
pub const ArrayList = zig_std.ArrayList;
pub const HashMap = zig_std.HashMapUnmanaged;
pub const StringHashMap = zig_std.StringHashMapUnmanaged;
pub const bit_set = zig_std.bit_set;

pub const Io = struct {
    pub const Writer = zig_std.Io.Writer;
};

comptime {
    _ = driver;
}
