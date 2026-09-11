const std = @import("std");
const helion = @import("helion");
const syscall = helion.syscall;
const Thread = helion.Thread;

pub const page_size = 0x1000;

/// Flags for mmap
pub const MapFlags = packed struct(usize) {
    read: bool = true,
    write: bool = false,
    exec: bool = false,

    fixed_phys: bool = false,

    /// only used for memshare syscall
    mem_share_dir: enum(u1) {
        send,
        take
    } = @enumFromInt(0),

    _pad: u59 = 0,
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

/// Maps memory in other addrspace at 'dest_addr' to same memory in current addrspace at 'src_addr'
pub fn sendMem(dest_thread: Thread, dest_addr: usize, src_addr: *const anyopaque, len: usize, flags: MapFlags) !void {
    var fixed_flags = flags;
    fixed_flags.mem_share_dir = .send;
    return syscall.do(syscall.Error!void, .share_mem, .{dest_thread, dest_addr, src_addr, len, fixed_flags});
}

/// Maps memory in current addrspace at 'dest_addr' to same memory in other addrspace at 'src_addr'
pub fn takeMem(src_thread: Thread, dest_addr: *anyopaque, src_addr: usize, len: usize, flags: MapFlags) !void {
    var fixed_flags = flags;
    fixed_flags.mem_share_dir = .take;
    return syscall.do(syscall.Error!void, .share_mem, .{src_thread, dest_addr, src_addr, len, fixed_flags});
}
