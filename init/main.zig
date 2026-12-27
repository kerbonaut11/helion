const std = @import("std");
const helion = std.os.helion;

pub export fn _start() noreturn {
    _ = helion.write(.stdout, "hello\n") catch {};

    var spawn_args: helion.SpawnOptions = .{};
    spawn_args.setPath("/system/test");

    const t = helion.spawn(spawn_args) catch unreachable;
    _ = t;

    const chan = helion.channelInit("test") catch unreachable;
    const con = helion.channelListen(chan) catch unreachable;

    var buf: [100]u8 = undefined;

    while (true) {
        const len = helion.read(con, &buf) catch unreachable;
        _ = helion.write(.stdout, buf[0..len]) catch {};
    }
}

