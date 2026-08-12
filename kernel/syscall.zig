const std = @import("std");
const kernel = @import("kernel");
const fs = kernel.fs;
const Proc = kernel.Proc;
const UserSliceConst = kernel.mem.UserSliceConst;
const usrlib = @import("usrlib");
const FileDesc = usrlib.FileDesc;

pub const Number = usrlib.SyscallNumber;

pub fn do(num: Number, args: [6]usize) usize {
    return switch (num) {
        .write => call(write, args),
        else => @panic("todo")
    };
}

fn write(fd: FileDesc, addr: usize, len: usize) fs.WriteError!usize  {
    const proc = Proc.current();
    const file = try proc.files.get(fd);
    const buf = try UserSliceConst(u8).init(addr, len);

    return try file.write(buf);
}


pub inline fn call(comptime f: anytype, params: [6]usize) usize {
    const Args = std.meta.ArgsTuple(@TypeOf(f));
    var args: Args = undefined;

    inline for (@typeInfo(Args).@"struct".fields, 0..) |field, i| {
        if (field.type == FileDesc) {
            args[i] = @enumFromInt(@as(c_uint, @truncate(params[i])));
        } else {
            args[i] = @bitCast(params[i]);
        }
    }

    const res = @call(.auto, f, args) catch |err| {
        std.log.debug("syscall error: {s}", .{@errorName(err)});
        return std.math.maxInt(usize);
    };

    return switch (@TypeOf(res)) {
        FileDesc => @intFromEnum(res),
        void => 0,
        else => res,
    };
}
