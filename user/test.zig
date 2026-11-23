const helion = @import("helion");

export fn _start() noreturn {
    const msg = "Hello";
    _ = helion.syscall.do(usize, .print_debug, .{msg, msg.len});
    while (true) {}
}

