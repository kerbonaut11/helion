const std = @import("std");
const helion = std.os.helion;

const panic = std.debug.no_panic;

pub fn _start() noreturn {
    var spawn_args: helion.SpawnOptions = undefined;
    const path = "/system/test";
    @memcpy(spawn_args.path[0..path.len], path);
    spawn_args.path_len = path.len;

    const t = helion.spawn(spawn_args) catch unreachable;

    while (true) {
        _ = t;
        helion.syscall.do(void, .print_debug, .{"b", @as(usize, 1)});
    }
}

