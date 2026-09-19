const std = @import("helion");
const arch = std.arch;


pub const Number = enum(usize) {
    print_debug,
    map,
    share_mem,

    self_thread,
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
            return ~errToCode(err);
        }
    }

    var word: usize = 0;
    @memcpy(std.mem.asBytes(&word)[0..@sizeOf(@TypeOf(val))], std.mem.asBytes(&val));
    return word;
}

/// Convert syscall arg / message word to val
pub inline fn fromWord(comptime T: type, word: usize) T {
    if (@typeInfo(T) == .error_union) {
        if (word & (1 << 63) != 0) {
            return @errorCast(code_to_err_lut[~word]);
        } else {
            return fromWord(@typeInfo(T).error_union.payload, word);
        }
    }

    var val: T = undefined;
    @memcpy(std.mem.asBytes(&val), std.mem.asBytes(&word)[0..@sizeOf(T)]);
    return val;
}

fn errToCode(err: Error) usize {
    return switch (err) {
        error.WriteFailed => 0,
        error.InvalidUserPtr => 1,
        error.ThreadNotFound => 2,
        error.OutOfMemory => 3,
        error.InvalidParam => 4,
        error.UnwantedReply => 5,
        error.BadAddrspaceId => 6,
        error.NotReady => 7,
        error.BadFile => 8,
        error.IsDir => 9,
        error.IsNotDir => 10,
        error.FileNotFound => 11,
    };
}

const code_to_err_lut = blk: {
    const errors = std.meta.fieldNames(Error);
    var lut: [errors.len]Error = undefined;

    for (errors) |name| {
        const val = @field(Error, name);
        lut[errToCode(val)] = val;
    }

    break :blk lut;
};

pub const Error = error {
    WriteFailed,
    InvalidUserPtr,
    ThreadNotFound,
    OutOfMemory,
    InvalidParam,
    UnwantedReply,
    BadAddrspaceId,
    NotReady,
    BadFile,
    IsDir,
    IsNotDir,
    FileNotFound,
};
