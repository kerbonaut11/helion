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
pub const driver = @import("driver.zig");

export var stack: [0x20000]u8 align(16) = undefined;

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
    startup() catch unreachable;
    while (true) {}
}

fn startup() !void {
    std.log.debug("init started\n", .{});

    try initrd.init();
    const drv = try driver.spawn(initrd.findFile("tmpfs").?);

    const res = try ipc.call(syscall.Error!usize, drv, helion.fs.Message{
        .opcode = .write,
        .data = .{.write = .{
            .file = @enumFromInt(0),
            .buf_ptr = "Hello, World!".ptr,
            .buf_len = "Hello, World!".len,
        }}
    });

    std.log.debug("{!}", .{res});
}
