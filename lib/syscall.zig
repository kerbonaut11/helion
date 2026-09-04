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
pub fn toWord(val: anytype) usize {
    if (@typeInfo(@TypeOf(val)) == .error_union) {
        if (val) |ok| {
            return toWord(ok);
        } else |err| {
            return ~@as(usize, err_to_code[@intFromError(@as(Error, err))]);
        }
    }

    var word: usize = 0;
    @memcpy(std.mem.asBytes(&word)[0..@sizeOf(@TypeOf(val))], std.mem.asBytes(&val));
    return word;
}

/// Convert syscall arg / message word to val
pub inline fn fromWord(comptime T: type, word: usize) T {
    if (@typeInfo(T) == .error_union and word & (1 << 63) != 0) {
        return code_to_err[~word];
    }

    var val: T = undefined;
    @memcpy(std.mem.asBytes(&val), std.mem.asBytes(&word)[0..@sizeOf(T)]);
    return val;
}

pub const Error = error {
    WriteFailed,
    InvalidUserPtr,
    ThreadNotFound,
    OutOfMemory,
    InvalidParam,
    UnwantedReply,
    BadAddrspaceId,
    NotReady,
};

pub const err_to_code = blk: {
    var lut: [4096]u16 = undefined;
    var max_idx = 0;

    for (@typeInfo(Error).error_set.?, 0..) |err, code| {
        const val = @field(Error, err.name);
        const idx = @intFromError(val);
        max_idx = @max(max_idx, idx);

        lut[idx] = code; 
    }

    break :blk @as([max_idx+1]u16, lut[0..max_idx+1].*);
};

pub const code_to_err = blk: {
    const all_errs = @typeInfo(Error).error_set.?;
    var lut: [all_errs.len]Error = undefined;

    for (&lut, all_errs) |*entry, err| {
        entry.* = @field(Error, err.name); 
    }

    break :blk lut;
};
