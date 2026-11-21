const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const Thread = kernel.Thread;
const mem = kernel.mem;
const paging = kernel.mem.paging;
const VirtAddr = kernel.mem.VirtAddr;
const AddrSpace = kernel.mem.AddrSpace;
const UserSliceConst = kernel.mem.UserSliceConst;
const UserSlice = kernel.mem.UserSlice;
const helion = @import("helion");
const MapFlags = helion.mem.MapFlags;
const NewThreadArgs = helion.Thread.NewArgs;

pub const Number = helion.syscall.Number;

pub fn do(num: Number, args: [6]usize) usize {
    return switch (num) {
        .print_debug => wrap(printDebug, args),

        .mmap => wrap(mmap, args),

        .self_thread => wrap(selfThread, args),
        .new_thread => wrap(newThread, args),
        .yield => wrap(yield, args),

        _ => @panic("todo")
    };
}

const syscall_log_enabled = false;

// Trace system call paramters
fn logSyscall(comptime fmt: []const u8, args: anytype) void {
    if (syscall_log_enabled) std.log.debug(fmt, args);
}

fn printDebug(addr: VirtAddr, len: usize) !void  {
    const buf = try UserSliceConst(u8).init(addr, len);
    for (0..buf.len()) |i| {
        try debug.log_writer.writeByte(try buf.get(i));
    }
    try debug.log_writer.flush();
}

fn mmap(addr: usize, len: usize, flags: helion.mem.MapFlags) !usize {
    const addr_space = Thread.current().addr_space orelse return error.InvalidParam;

    try mem.user.verifyInUserMemory(addr, len);

    const args = mem.AddrSpace.MmapArgs {
        .flags = flags,
        .addr = addr,
        .size = len,
        .backing = .anonymous,
    };

    return addr_space.mmap(args);
}

fn selfThread() !Thread.Id {
    return Thread.current().id;
}

fn newThread(args_addr: VirtAddr) !void {
    //const usr_args = try UserSlice(NewThreadArgs).init(args_addr, 1);
    //var args = try usr_args.get(0);

    //const addr_space = if (args.new_address_space) null else Thread.current().addr_space;
    //const new = try Thread.init(addr_space);
    //new.regs.pc = args.entry;

    //args.thread_id = new.id;

    //try usr_args.set(0, args);
    _ = args_addr;
    @panic("todo: update");
}

fn yield() !void {
    logSyscall("yield()", .{});
    Thread.schedule.yield();
}


pub inline fn wrap(comptime f: anytype, params: [6]usize) usize {
    const Args = std.meta.ArgsTuple(@TypeOf(f));
    var args: Args = undefined;

    const type_info = @typeInfo(Args).@"struct";
    inline for (type_info.field_types, 0..) |field, i| {
        args[i] = helion.syscall.fromWord(field, params[i]);
    }

    const res = @call(.auto, f, args);

    _ = res catch |err| {
        logSyscall("syscall error: {s}", .{@errorName(err)});
    };

    return helion.syscall.toWord(res); 
}
