const std = @import("std");
const helion = @import("helion");
const debug = helion.debug;
const mem = helion.mem;
const syscall = helion.syscall;
const Thread = helion.Thread;
const ipc = helion.ipc;

pub const std_options: std.Options = .{
    .logFn = debug.logFn,
};

pub const panic = debug.default_panic;

pub const initrd = @import("initrd.zig");

export var stack: [0x20000]u8 align(16) = undefined;
export var stack2: [0x20000]u8 align(16) = undefined;

export fn _start() linksection(".text.start") callconv(.naked) noreturn {
    asm volatile (
        \\ lla t0, initrd_paddr
        \\ sd a0, 0(t0)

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
           [bss_flags] "i" (mem.MapFlags{.write = true}),
           [sys_map] "i" (syscall.Number.map)
    );
}

export fn main() noreturn {
    std.log.debug("init started\n", .{});

    initrd.init();

    var args = Thread.NewArgs{.new_address_space = false, .entry = @intFromPtr(&testRecv)};
    const thread = Thread.initRaw(&args);

    const res = ipc.call(usize, thread, @as(usize, 67)) catch unreachable;
    std.log.debug("call {}\n", .{res});

    std.log.debug("call err {!}\n", .{ipc.call(ipc.NullMsg, Thread{.id = .nil}, ipc.NullMsg{})});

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
    const receiver, const val = ipc.receive(usize) catch unreachable;
    std.log.debug("received {} from {}\n", .{val, receiver});
    _ = ipc.reply(receiver, val+2) catch unreachable;
    std.log.debug("replied\n", .{});
    while (true) {}
}
