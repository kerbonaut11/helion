const std = @import("std");
const kernel = @import("kernel");
const mem = kernel.mem;
const File = kernel.fs.File;

/// Writer used for logging
pub var log_writer: std.Io.Writer = .{
    .vtable = &.{
        .drain = logWriterDrain,
    },
    .buffer = &out_buf,
};
var out_buf: [32]u8 = undefined;

fn logWriterDrain(w: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
    print_func(w.buffered());
    w.end = 0;

    var bytes_written: usize = 0;
    for (data[0..data.len-1]) |str| {
        print_func(str);
        bytes_written += str.len;
    }

    const splat_str = data[data.len-1];
    for (0..splat) |_| print_func(splat_str);
    bytes_written += splat*splat_str.len;
    
    return bytes_written;
}

/// Function used by log_writer to print to console
var print_func = &nullPrint;

fn nullPrint(_: []const u8) void {}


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
        log_writer.print("panic: {s} at 0x{x}", .{msg, addr}) catch {};
    } else {
        log_writer.print("panic: {s}", .{msg}) catch {};
    }
    log_writer.flush() catch {};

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
            const sbi = kernel.riscv.sbi;
            if (sbi.extensionSupported(.console)) print_func = sbi.printStr;
        }
    }
}

pub const testing = struct {
    pub const expectEqual = std.testing.expectEqual;
    pub const expect = std.testing.expect;

    pub fn runTests() void {
        @import("AVLTree.zig").tests() catch unreachable;
    }
};
