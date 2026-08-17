const std = @import("std");
const kernel = @import("kernel");
const fs = kernel.fs;
const Proc = kernel.Proc;
const mem = kernel.mem;
const paging = kernel.mem.paging;
const UserSliceConst = kernel.mem.UserSliceConst;
const usrlib = @import("usrlib");
const FileDesc = usrlib.FileDesc;
const MemProt = usrlib.MemProt;
const MapFlags = usrlib.MapFlags;

pub const Number = usrlib.SyscallNumber;

pub fn do(num: Number, args: [6]usize) usize {
    return switch (num) {
        .write => call(write, args),
        .mmap => call(mmap, args),
        else => @panic("todo")
    };
}

fn write(fd: FileDesc, addr: usize, len: usize) fs.WriteError!usize  {
    const proc = Proc.current();
    const file = try proc.files.get(fd);
    const buf = try UserSliceConst(u8).init(addr, len);

    return try file.write(buf);
}

fn mmap(addr: usize, unaligned_len: usize, prot: MemProt, flags: MapFlags, _: FileDesc, offset: usize) !usize  {
    const proc = Proc.current();
    const page_flags = paging.Flags.formMemProt(prot);

    _ = offset;

    const len = mem.alignUp(unaligned_len, mem.page_size);
    try mem.user.verifyInUserMemory(addr, len);
    if (!mem.isAligned(addr, mem.page_size)) return error.InvalidArg;

    if (flags.anonymous) {
        if (flags.fixed) {
            try proc.addr_space.mmapFixed(addr, len, .alloc, page_flags);
            return addr;
        } else {
            return proc.addr_space.mmap(len, .alloc, page_flags);
        }
    }

    @panic("todo");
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
