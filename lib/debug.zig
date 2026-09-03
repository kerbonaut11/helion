const std = @import("std");
const helion = @import("root.zig");

pub var log_writer: std.Io.Writer = .{
    .vtable = &.{
        .drain = logWriterDrain,
    },
    .buffer = &out_buf,
};
var out_buf: [32]u8 = undefined;

pub const logStr = helion.printDebug;

fn logWriterDrain(w: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
    logStr(w.buffered());
    w.end = 0;

    var bytes_written: usize = 0;
    for (data[0..data.len-1]) |str| {
        logStr(str);
        bytes_written += str.len;
    }

    const splat_str = data[data.len-1];
    for (0..splat) |_| logStr(splat_str);
    bytes_written += splat*splat_str.len;
    
    return bytes_written;
}

pub fn logFn(
    comptime message_level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    log_writer.print("{s}", .{message_level.asText()}) catch {};
    if (scope != .default) log_writer.print("@{s}", .{@tagName(scope)}) catch {};
    log_writer.print(": "++format++"\n", args) catch {};
    log_writer.flush() catch {};
}

pub fn panicFn(msg: []const u8, return_addr: ?usize) noreturn {
    if (return_addr) |addr| {
        log_writer.print("panic: {s} at 0x{x}\n", .{msg, addr}) catch {};
    } else {
        log_writer.print("panic: {s}\n", .{msg}) catch {};
    }
    log_writer.flush() catch {};

    while (true) {}
}

pub const default_panic = std.debug.FullPanic(panicFn);
