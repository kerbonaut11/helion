const std = @import("std");
const kernel = @import("kernel");
const debug = kernel.debug;
const Thread = kernel.Thread;
const mem = kernel.mem;
const ipc = kernel.ipc;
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

        .send => wrap(send, args),
        .receive => wrap(receive, args),
        .reply => wrap(reply, args),
        .call => wrap(call, args),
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

fn map(addr: VirtAddr, len: usize, flags: MapFlags, phys_addr: usize) !void {
    logSyscall("map(addr: {x} len: 0x{x} flags: {})", .{addr, len, flags});

    const addr_space = Thread.current().addr_space;
    const page_flags = paging.Flags.formMapFlags(flags);

    if (!mem.isPageAligned(addr)) return error.InvalidParam;
    if (!mem.isPageAligned(len)) return error.InvalidParam;
    try mem.user.verifyInUserMemory(addr, len);

    if (flags.fixed_phys) {
        try addr_space.mapTo(addr, phys_addr, len, page_flags);
    } else {
        try addr_space.map(addr, len, page_flags);
    }
}

fn shareMem(other_thread: Thread.Id, dest_addr: VirtAddr, src_addr: VirtAddr, len: usize, flags: MapFlags) !void {
    logSyscall("mem_share(other_thread: {f}, dest_addr: {x} src_addr: {x} len: 0x{x} flags: {})", .{other_thread, dest_addr, src_addr, len, flags});

    const addr_space = Thread.current().addr_space;
    const other_addr_space = (try Thread.byId(other_thread)).addr_space;
    const page_flags = paging.Flags.formMapFlags(flags);

    if (!mem.isPageAligned(dest_addr)) return error.InvalidParam;
    if (!mem.isPageAligned(src_addr)) return error.InvalidParam;
    if (!mem.isPageAligned(len)) return error.InvalidParam;
    try mem.user.verifyInUserMemory(dest_addr, len);
    try mem.user.verifyInUserMemory(src_addr, len);

    const dest_addr_space, const src_addr_space = switch (flags.mem_share_dir) {
        .send => .{other_addr_space, addr_space},
        .take => .{addr_space, other_addr_space},
    };

    try dest_addr_space.shareMap(src_addr_space, dest_addr, src_addr, len, page_flags);
}

fn mmap(addr: usize, len: usize, flags: helion.mem.MapFlags) !usize {
    const addr_space = Thread.current().addr_space;
    const page_flags = paging.Flags.formMapFlags(flags);

    if (addr != 0) {
        try mem.user.verifyInUserMemory(addr, len);
        try addr_space.mapFixed(addr, addr+len, .anonymous, page_flags);
        return addr;
    } else {
        return addr_space.map2(addr+len, .anonymous, page_flags);
    }

    @panic("todo: unfixed map");
}

fn virtToPhys(thread: Thread.Id, addr: usize) !usize {
    if (mem.isKernelAddr(addr)) return error.InvalidUserPtr;

    const addr_space = (try Thread.byId(thread)).addr_space;
    return addr_space.virtToPhys(addr);
}

fn selfThread() !Thread.Id {
    return Thread.current().id;
}

fn newThread(args_addr: VirtAddr) !void {
    const usr_args = try UserSlice(NewThreadArgs).init(args_addr, 1);
    var args = try usr_args.get(0);

    const addr_space = if (args.new_address_space) null else Thread.current().addr_space;
    const new = try Thread.init(addr_space);
    new.regs.pc = args.entry;

    args.thread_id = new.id;

    try usr_args.set(0, args);
}

fn send(receiver_id: Thread.Id) !void {
    logSyscall("send(receiver: {})", .{receiver_id});

    const receiver = try Thread.byId(receiver_id);

    try ipc.send(receiver);
}

fn receive() !void {
    logSyscall("receive()", .{});

    try ipc.receive();
}

fn call(receiver_id: Thread.Id) !void {
    logSyscall("call(receiver: {})", .{receiver_id});

    const receiver = try Thread.byId(receiver_id);

    try ipc.call(receiver);
}

fn reply(caller_id: Thread.Id) !void {
    logSyscall("reply(caller: {})", .{caller_id});

    const caller = try Thread.byId(caller_id);

    try ipc.reply(caller);
}

fn yield(to: Thread.Id) !void {
    logSyscall("yield(to: {})", .{to});

    const thread = switch (to) {
        .nil => @panic("todo"),
        else => try Thread.byId(to),
    };

    if (!thread.pinForSwitch(.ready)) return error.NotReady;
    thread.switchTo(.ready);

    // TODO return 0
}


pub inline fn wrap(comptime f: anytype, params: [6]usize) usize {
    const Args = std.meta.ArgsTuple(@TypeOf(f));
    var args: Args = undefined;

    inline for (@typeInfo(Args).@"struct".fields, 0..) |field, i| {
        args[i] = helion.syscall.fromWord(field.type, params[i]);
    }

    const res = @call(.auto, f, args);

    _ = res catch |err| {
        logSyscall("syscall error: {s}", .{@errorName(err)});
    };

    return helion.syscall.toWord(res); 
}
