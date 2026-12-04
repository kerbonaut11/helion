const std = @import("std");

export fn _start() noreturn {
    const msg = "Hello\n";
    std.os.helion.syscall.do(void, .print_debug, .{msg, msg.len});
    while (true) {}
}

