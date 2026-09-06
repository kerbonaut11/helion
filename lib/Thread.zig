const helion = @import("helion");
const syscall = helion.syscall;
const AddrSpace = helion.mem.AddrSpace;
const Thread = @This();

pub const Id = enum(i32) {
    nil = -1,
    _,
};

id: Id,

pub const nil = Thread{.id = -1};

pub const NewArgs = extern struct {
    /// IN address of _start function
    entry: usize, 

    /// IN Create new address space
    new_address_space: bool,

    /// OUT Id of new thread
    thread_id: Thread.Id = undefined,

    /// OUT Id of address space of child thread
    new_address_space_id: AddrSpace.Id = undefined,
};

pub fn initRaw(args: *NewArgs) !struct{Thread, AddrSpace} {
    try syscall.do(syscall.Error!void, .new_thread, .{args});
    return .{.{.id = args.thread_id}, .{.id = args.new_address_space_id}};
}


pub fn yield() void {
    _ = yieldTo(.nil);
}

pub fn yieldTo(thread: Thread) isize {
    return syscall.do(isize, .yield, .{thread});
}
