const std = @import("std");
const usrlib = @import("usrlib");

export var stack: [0x20000]u8 align(16) = undefined;
export var stack2: [0x20000]u8 align(16) = undefined;

export fn _start() linksection(".text.start") callconv(.naked) noreturn {
    asm volatile (
        \\ li a0, %[sys_map] 
        \\ lla a1, bss_start 
        \\ lla a2, bss_size 
        \\ li a3, %[bss_flags]
        \\ ecall

        \\.clear_bss_loop:
        \\ sd zero, 0(a1)
        \\ addi a1, a1, 8
        \\ addi a2, a2, -8
        \\ bnez a2, .clear_bss_loop

        \\ lla sp, stack+%[stack_size]
        \\ jal main
        :: [stack_size] "i" (stack.len),
           [bss_flags] "i" (usrlib.MapFlags{.write = true}),
           [sys_map] "i" (usrlib.SyscallNumber.map)
    );
}

export fn main() noreturn {
    _ = usrlib.printDebug("Hello, World!\n");

    var args = usrlib.NewThreadArgs{.new_address_space = false, .entry = @intFromPtr(&testRecv)};
    _ = usrlib.newThread(&args);

    const res =  usrlib.call(usize, args.thread_id, @as(usize, 67));
    debug("call {}\n", .{res});

    while (true) {}
}

fn testRecv() callconv(.naked) void {
    asm volatile (
        \\ lla sp, stack2+%[stack_size]
        \\ jal testRecvInner
        :: [stack_size] "i" (stack2.len)
    );
}

export fn testRecvInner() noreturn {
    const receiver, const val = usrlib.receive(usize);
    debug("received {} from {}\n", .{val, receiver});
    _ = usrlib.reply(@enumFromInt(0), val+2);
    debug("replied\n", .{});
   while (true) {}
}

fn debug(comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    const msg = std.fmt.bufPrint(&buf, fmt, args) catch return;
    _ = usrlib.printDebug(msg);
}
