const helion = @import("helion");

export fn _start() noreturn {
    _ = helion.syscall.do(usize, .print_debug, .{@as(usize, 0x7777777777), @as(usize, 111111111)});
    while (true) {}
}

