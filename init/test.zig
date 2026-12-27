const std = @import("std");
const helion = std.os.helion;

pub export fn _start() noreturn {
    const con = helion.open(.nil, "/test", .{.type = .any}) catch unreachable;
    while (true) {
        _ = helion.write(con, "hello world\n") catch {};
    }
}
