const std = @import("std");
const helion = std.os.helion;

pub export fn _start() noreturn {
    _ = helion.write(.stdout, "hello\n") catch {};

    var spawn_args: helion.SpawnOptions = .{};
    spawn_args.setPath("/system/test");

    const t = helion.spawn(spawn_args) catch unreachable;

    while (true) {
        _ = t;
    }
}

