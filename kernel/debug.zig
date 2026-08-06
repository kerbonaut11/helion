const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const File = kernel.fs.File;

var null_writer = std.Io.Writer.Discarding.init(&.{});

var file_writer: ?File.Writer = null;

var out_buf: [32]u8 = undefined;

/// Writer that prints to log file/console
pub fn writer() *std.Io.Writer {
    if (file_writer) |*w| {
        return &w.interface;
    } else {
        return &null_writer.writer;
    }
}

pub fn setLogFile(file: *File) void {
    file_writer = file.writer(&out_buf);
}

pub fn logFn(
    comptime message_level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    writer().print("{s}", .{message_level.asText()}) catch {};
    if (scope != .default) writer.print("@{s}", .{@tagName(scope)}) catch {};
    writer().print(": "++format++"\n", args) catch {};
    writer().flush() catch {};
}

pub fn panicFn(msg: []const u8, return_addr: ?usize) noreturn {
    if (return_addr) |addr| {
        writer().print("panic: {s} at 0x{x}", .{msg, addr}) catch {};
    } else {
        writer().print("panic: {s}", .{msg}) catch {};
    }
    writer().flush() catch {};

    while (true) {}
}


const asserts_enabled = true;

pub fn assert(ok: bool) void {
    assertInner(ok, @returnAddress(), "assert failed", .{});
}

pub fn assertEq(a: anytype, b: @TypeOf(a)) void {
    assertInner(a == b, @returnAddress(), "assert equal failed: {any} != {any}", .{a, b});
}

pub fn assertNe(a: anytype, b: @TypeOf(a)) void {
    assertInner(a != b, @returnAddress(), "assert not equal failed: {any} == {any}", .{a, b});
}

pub fn assertAligned(addr: anytype, @"align": usize) void {
    assertInner(
        mem.isAligned(addr, @"align"),
        @returnAddress(),
        "assert align failed: addr {x}, align {x}", .{mem.addrToInt(addr), @"align"}
    );
}

pub fn assertInner(ok: bool, ret_addr: usize, comptime format: []const u8, args: anytype) void {
    if (ok) return;
    if (!asserts_enabled) unreachable;

    std.debug.panicExtra(ret_addr, format, args);
}

pub fn initEarlyWriter() void {
    switch (kernel.arch) {
        .riscv => {
            setLogFile(kernel.riscv.sbi.getConsole());
        }
    }
}
