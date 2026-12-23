const std = @import("std");
const helion = std.os.helion;

pub export fn _start() noreturn {
    while (true) {
        _ = helion.write(.stdout, "a") catch {};
    }
}
