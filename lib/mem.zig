const std = @import("std");
const helion = @import("helion");
const syscall = helion.syscall;

pub const page_size = 0x1000;

pub const AddrSpace = struct {
    pub const Id = enum(i32) {
        self = -1,
        _,
    };

    id: Id,

    pub const self: AddrSpace = .{.id = std.math.minInt(i32)};
};

/// Flags for mmap
pub const MapFlags = packed struct(usize) {
    read: bool = true,
    write: bool = false,
    exec: bool = false,

    fixed_phys: bool = false,
    _pad: u60 = 0,
};

pub fn map(addr: *const anyopaque, len: usize, flags: MapFlags) !void {
    // TODO assert !flags.fixed_phys
    return syscall.do(syscall.Error!void, .map, .{addr, len, flags});
}

pub fn mapTo(addr: *const anyopaque, phys_addr: usize, len: usize, flags: MapFlags) !void {
    var fixed_flags = flags;
    fixed_flags.fixed_phys = true;
    return syscall.do(syscall.Error!void,  .map, .{addr, len, fixed_flags, phys_addr});
}

pub fn shareMem(dest_addr_space: AddrSpace, dest_addr: usize, src_addr: *const anyopaque, len: usize, flags: MapFlags) !void {
    return syscall.do(syscall.Error!void, .share_mem, .{dest_addr_space, dest_addr, src_addr, len, flags});
}
