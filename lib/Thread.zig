const std = @import("std");
const helion = @import("helion");
const syscall = helion.syscall;
const AddrSpace = helion.mem.AddrSpace;
const Thread = @This();

pub const Id = enum(u32) {
    nil = std.math.maxInt(u32),
    _,

    pub fn format(id: Id, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("t{X}", .{@intFromEnum(id)});
    }
};

id: Id,

pub const nil = Thread{.id = -1};

pub fn format(t: Thread, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    try writer.print("{f}", .{t.id});
}

pub const NewArgs = extern struct {
    /// IN address of _start function
    entry: usize, 

    /// IN Create new address space
    new_address_space: bool,

    /// OUT Id of new thread
    thread_id: Thread.Id = undefined,
};

pub fn initRaw(args: *NewArgs) !Thread {
    try syscall.do(syscall.Error!void, .new_thread, .{args});
    return .{.id = args.thread_id};
}


pub fn yield() void {
    _ = yieldTo(.nil);
}

pub fn yieldTo(thread: Thread) isize {
    return syscall.do(isize, .yield, .{thread});
}

/// Thread handle of caller
pub fn self() Thread {
    return .{.id = syscall.do(Thread.Id, .self_thread, .{})};
}
