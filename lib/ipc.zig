const helion = @import("helion");
const Thread = helion.Thread;
const arch = helion.arch;
const syscall = helion.syscall;

pub fn send(receiver: Thread, message: anytype) !void {
    return syscall.fromWord(syscall.Error!void, arch.ipc(
        .send,
        receiver,
        @divExact(@sizeOf(@TypeOf(message)), @sizeOf(usize)), @ptrCast(&message),
        0, undefined
    ));
}

pub fn call(comptime R: type, receiver: Thread, message: anytype) !R {
    var out: R = undefined;
    try syscall.fromWord(syscall.Error!void, arch.ipc(
        .call,
        receiver,
        @divExact(@sizeOf(@TypeOf(message)), @sizeOf(usize)), @ptrCast(&message),
        @divExact(@sizeOf(R), @sizeOf(usize)), @ptrCast(&out),
    ));
    return out;
}

pub fn reply(receiver: Thread, message: anytype) !void {
    return syscall.fromWord(syscall.Error!void, arch.ipc(
        .reply,
        receiver,
        @divExact(@sizeOf(@TypeOf(message)), @sizeOf(usize)), @ptrCast(&message),
        0, undefined
    ));
}

pub fn receive(comptime T: type) !struct{Thread, T} {
    var out: T = undefined;
    const res = try syscall.fromWord(syscall.Error!i32, arch.ipc(
        .receive,
        undefined,
        0, undefined,
        @divExact(@sizeOf(T), @sizeOf(usize)), @ptrCast(&out),
    ));
    return .{Thread{.id = @enumFromInt(res)}, out};
}

pub const NullMsg = extern struct {_: void align(8) = {}};
