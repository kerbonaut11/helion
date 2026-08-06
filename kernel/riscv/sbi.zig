const std = @import("std");
const Writer = std.Io.Writer;
const kernel = @import("kernel");
const fs = kernel.fs;
const File = kernel.fs.File;

const Result = extern struct {
    err: usize,
    res: usize,
};

const EID = enum(usize) {
    console = 0x4442434E,
    base = 0x10,
};

fn call(eid: EID, fid: usize, args: anytype) Result {
    var arg_vals = std.mem.zeroes([6]usize);
    inline for (args, 0..) |arg, i| {
        arg_vals[i] = arg;
    }

    var res: Result = undefined;

    asm volatile (
        \\ ecall
        \\ sd a0, 0(t0)
        \\ sd a1, 8(t0)
        ::
        [a0] "{a0}" (arg_vals[0]),
        [a1] "{a1}" (arg_vals[1]),
        [a2] "{a2}" (arg_vals[2]),
        [a3] "{a3}" (arg_vals[3]),
        [a4] "{a4}" (arg_vals[4]),
        [a5] "{a5}" (arg_vals[5]),
        [fid] "{a6}" (fid),
        [eid] "{a7}" (eid),
        [out] "r" (&res):
        .{.memory = true}
    );

    return res;
}

fn extensionSupported(eid: EID) bool {
    return kernel.riscv.sbi.call(.base, 3, .{@intFromEnum(eid)}).res == 1;
}

pub fn printCh(byte: u8) void {
    _ = kernel.riscv.sbi.call(.console, 2, .{byte});
}

pub fn printStr(str: []const u8) void {
    for (str) |ch| printCh(ch);
}


/// Get file that prints to console
pub fn getConsole() *File {
    return console.addRef();
}


var console = File {
    .kind = .file,
    .vtable = &.{
        .write = consoleFileWrite,
    },
    .mode_write = true,
    .mode_read = false,
};

fn consoleFileWrite(_: *File, buf: []const u8) fs.WriteError!usize {
    printStr(buf);
    return buf.len;
}
