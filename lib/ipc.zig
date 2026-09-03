const helion = @import("helion");
const Thread = helion.Thread;
const arch = helion.arch;

pub fn send(receiver: Thread, message: anytype) isize {
    return arch.ipc(
        .send,
        receiver,
        @divExact(@sizeOf(@TypeOf(message)), @sizeOf(usize)), @ptrCast(&message),
        0, undefined
    );
}

pub fn call(comptime R: type, receiver: Thread, message: anytype) R {
    var out: R = undefined;
    _ = arch.ipc(
        .call,
        receiver,
        @divExact(@sizeOf(@TypeOf(message)), @sizeOf(usize)), @ptrCast(&message),
        @divExact(@sizeOf(R), @sizeOf(usize)), @ptrCast(&out),
    );
    return out;
}

pub fn reply(receiver: Thread, message: anytype) isize {
    return arch.ipc(
        .reply,
        receiver,
        @divExact(@sizeOf(@TypeOf(message)), @sizeOf(usize)), @ptrCast(&message),
        0, undefined
    );
}

pub fn receive(comptime T: type) struct{Thread, T} {
    var out: T = undefined;
    const res = arch.ipc(
        .receive,
        undefined,
        0, undefined,
        @divExact(@sizeOf(T), @sizeOf(usize)), @ptrCast(&out),
    );
    return .{Thread{.id = @enumFromInt(res)}, out};
}

