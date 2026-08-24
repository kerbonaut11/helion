const std = @import("std");
const kernel = @import("kernel");
const fs = kernel.fs;
const Proc = kernel.Proc;
const mem = kernel.mem;
const paging = kernel.mem.paging;
const AddrSpace = kernel.mem.AddrSpace;
const Mapping = kernel.mem.AddrSpace.Mapping;
const UserSliceConst = kernel.mem.UserSliceConst;
const usrlib = @import("usrlib");
const FileDesc = usrlib.FileDesc;
const MemProt = usrlib.MemProt;
const MapFlags = usrlib.MapFlags;
const AddressSpaceId = usrlib.AddressSpaceId;

pub const Number = usrlib.SyscallNumber;

pub fn do(num: Number, args: [6]usize) usize {
    return switch (num) {
        .write => call(write, args),
        .map => call(map, args),
        else => @panic("todo")
    };
}

fn write(fd: FileDesc, addr: usize, len: usize) fs.WriteError!usize  {
    std.log.debug("write fd: {} addr: {x} len: {}", .{fd, addr, len});

    const proc = Proc.current();
    const file = try proc.files.get(fd);
    const buf = try UserSliceConst(u8).init(addr, len);

    return try file.write(buf);
}

fn map(addr_space_id: AddressSpaceId, addr: usize, len: usize, flags: MapFlags) !void {
    std.log.debug("mmap asid: {} addr: {x} len: {} flags: {}", .{addr_space_id, addr, len, flags});

    const addr_space = switch (addr_space_id) {
        .self => Proc.current().addr_space,
        else => try AddrSpace.byId(addr_space_id),
    };
    const page_flags = paging.Flags.formMapFlags(flags);

    if (!mem.isAligned(addr, mem.page_size)) return error.InvalidParam;
    if (!mem.isAligned(len, mem.page_size)) return error.InvalidParam;
    try mem.user.verifyInUserMemory(addr, len);

    try addr_space.map(addr, len, page_flags);
}

fn spawn(bootstrap_addr: usize, bootstrap_len: usize, start_addr: usize) void {
    try mem.user.verifyInUserMemory(bootstrap_addr, bootstrap_len);

    const new = try Proc.init(null, null);
    new.regs.pc = start_addr;
}



pub inline fn call(comptime f: anytype, params: [6]usize) usize {
    const Args = std.meta.ArgsTuple(@TypeOf(f));
    var args: Args = undefined;

    inline for (@typeInfo(Args).@"struct".fields, 0..) |field, i| {
        if (field.type == FileDesc or field.type == AddressSpaceId) {
            const low = @as(u32, @truncate(params[i]));
            args[i] = @enumFromInt(@as(i32, @bitCast(low)));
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
        AddressSpaceId => @intFromEnum(res),
        void => 0,
        else => res,
    };
}
