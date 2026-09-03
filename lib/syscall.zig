const std = @import("std");
const helion = @import("helion");
const arch = helion.arch;


pub const Number = enum(usize) {
    print_debug,
    map,
    share_mem,

    new_thread,
    yield,

    send,
    receive,
    call,
    reply,

    _,
};

pub inline fn do(comptime T: type, num: Number, args: anytype) T {
    const num_args = @typeInfo(@TypeOf(args)).@"struct".fields.len;
    const func = @field(arch, std.fmt.comptimePrint("syscall{}", .{num_args}));

    var raw_args: std.meta.ArgsTuple(@TypeOf(func)) = undefined;
    raw_args[0] = @intFromEnum(num);

    inline for (0..num_args) |i| {
        raw_args[i+1] = toWord(args[i]);
    }

    const res: usize = @call(.always_inline, func, raw_args);

    return fromWord(T, res);
}


/// Convert val to syscall arg / message word
pub inline fn toWord(val: anytype) usize {
    var word: usize = 0;
    @memcpy(std.mem.asBytes(&word)[0..@sizeOf(@TypeOf(val))], std.mem.asBytes(&val));
    return word;
}

/// Convert syscall arg / message word to val
pub inline fn fromWord(comptime T: type, word: usize) T {
    var val: T = undefined;
    @memcpy(std.mem.asBytes(&val), std.mem.asBytes(&word)[0..@sizeOf(T)]);
    return val;
}
