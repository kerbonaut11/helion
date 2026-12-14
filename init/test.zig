const std = @import("std");
const helion = std.os.helion;

export fn _start() noreturn {
    while (true) {
        helion.syscall.do(void, .print_debug, .{"a", @as(usize, 1)});
    }
}
