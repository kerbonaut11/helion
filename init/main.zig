const std = @import("std");
const helion = std.os.helion;

pub export fn _start() noreturn {
    const fb = helion.frameBufferOpen(.nil, "/device/frame_buffer") catch unreachable;

    @memset(fb.data[0..1000], 0xff);
    helion.frameBufferPresent(fb.handle) catch unreachable;


    var spawn_args: helion.SpawnOptions = .{};
    spawn_args.setPath("/system/test");

    const t = helion.spawn(spawn_args) catch unreachable;
    _ = t;

    const chan = helion.open(.nil, "/test", .{.type = .channel, .create = true}) catch unreachable;
    const con = helion.channelListen(chan) catch unreachable;

    var buf: [100]u8 = undefined;

    while (true) {
        const len = helion.read(con, &buf) catch unreachable;
        _ = helion.write(.stdout, buf[0..len]) catch {};
    }
}

