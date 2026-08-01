const std = @import("std");
const Writer = std.Io.Writer;
const kernel = @import("kernel");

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


const ConsoleWriter = struct {
    var instance = Writer{
        .buffer = &.{},
        .vtable = &.{
            .drain = drain,
        },
    };

    fn drain(w: *Writer, data: []const []const u8, splat: usize) Writer.Error!usize {
        var bytes_written = w.end;
        printStr(w.buffer[0..w.end]);
        w.end = 0;

        for (data[0..data.len-1]) |str| {
            printStr(str);
            bytes_written += str.len;
        }

        const splat_str = data[data.len-1];
        for (0..splat) |_| printStr(splat_str);
        bytes_written += splat*splat_str.len;
        
        return bytes_written;
    }

};

// Get Writer that prints to SBI console if supported
pub fn getConsoleWriter() ?*Writer {
    if (!extensionSupported(.console)) return null;

    return &ConsoleWriter.instance;
}
