const std = @import("std");
const helion = std.os.helion;

pub export fn _start() noreturn {
    _ = helion.write(.stdout, "hello\n") catch {};
    var spawn_args: helion.SpawnOptions = undefined;
    const path = "/system/test";
    @memcpy(spawn_args.path[0..path.len], path);
    spawn_args.path_len = path.len;

    const t = helion.spawn(spawn_args) catch unreachable;

    while (true) {
        _ = t;
    }
}

