const std = @import("std");
const helion = std.os.helion;

export fn _start() noreturn {
    const handle = helion.open(.nil, "/device/frame_buffer", .{.type = .frame_buffer}) catch unreachable;
    const frame_buffer = helion.frameBufferInit(.{.handle = handle}) catch unreachable;

    for (0..255) |i| {
        @memset(frame_buffer.data[0..frame_buffer.height*frame_buffer.stride], @truncate(i));

        helion.frameBufferPresent(handle) catch {};
    }

    while (true) {}
}

